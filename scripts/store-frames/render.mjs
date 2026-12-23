#!/usr/bin/env node
// Frames the App Store scenes: each raw scene from Store scenes goes into a device frame on a Drift palette with
// its caption from distribution/app-store/frames/spec.json, at the App Store's exact pixel size, with no alpha.
// Deterministic: the font is checked in (scripts/store-frames/fonts, Nunito under the OFL), nothing loads from the
// network, the browser is the one pinned in package-lock.json, and --check renders everything twice and fails on
// any byte that differs. Adapted from spoonjoy/spoonjoy-apple scripts/store-frames/render.mjs.
//
//   node scripts/store-frames/render.mjs --scenes DIR --out DIR [--spec PATH] [--sets iphone-69,ipad-13] [--check]
//                                        [--keep-from DIR]
//
// DIR/<set>/<scene>.png in, OUT/<set>/<id>.png out, plus OUT/manifest.json with every frame's SHA-256. A set's
// "keep" files (art no scene can make yet) are copied as they are from --keep-from, by default
// distribution/app-store/screenshots beside the spec. A set with "scenes_from" reads its scenes from that checked-in
// folder instead: the iPhone Duo's, which the Duo tour photographs in each pose (scripts/duo/photograph.sh).
import { createHash } from "node:crypto";
import { copyFileSync, existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { parseArgs } from "node:util";
import { decode, encodeOpaque } from "./png.mjs";

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const FONTS = join(ROOT, "scripts/store-frames/fonts");

/**
 * The iPhone Duo's poses: the screen the Duo tour photographs for each, and its size. Closed is the cover screen;
 * the rest are the inner screen, held wide like a book, held tall, or half open and standing on a table.
 * After spoonjoy/spoonjoy-apple's DUO_POSES.
 */
export const DUO_POSES = {
  closed: { size: [1398, 2034] },
  "open-wide": { size: [2853, 2007] },
  "open-tall": { size: [2007, 2853] },
  "half-open": { size: [2007, 2853] },
};

/** The spec with each set's shots resolved ("shots": "iphone-69" borrows that set's list). */
export function loadSpec(path) {
  const spec = JSON.parse(typeof path === "string" ? readFileSync(path, "utf8") : path.text);
  for (const [name, set] of Object.entries(spec.sets)) {
    if (typeof set.shots === "string") {
      const from = spec.sets[set.shots];
      if (!from || typeof from.shots === "string") throw new Error(`${name} borrows shots from ${set.shots}, which has none of its own`);
      set.shots = from.shots;
    }
  }
  return spec;
}

/** Every problem with the spec, as sentences. */
export function validateSpec(spec) {
  const errors = [];
  for (const [name, set] of Object.entries(spec.sets)) {
    if (!Array.isArray(set.size) || set.size.length !== 2) errors.push(`${name}: size is [width, height]`);
    if (!["iphone", "ipad", "duo"].includes(set.device)) errors.push(`${name}: device is iphone, ipad or duo`);
    if (set.scenes_from !== undefined && !/^distribution\/app-store\/[a-z0-9/-]+$/.test(set.scenes_from)) errors.push(`${name}: scenes_from is a folder under distribution/app-store`);
    if (set.device === "duo" && !set.scenes_from) errors.push(`${name}: a duo set names scenes_from, the folder of scenes the Duo tour photographed`);
    // Every Duo shot shows something different: a set that repeats a picture wastes a place in the store.
    const shown = new Set();
    if (!set.shots.length) errors.push(`${name}: a set has at least one shot`);
    const ids = new Set();
    for (const file of set.keep ?? []) {
      if (!/^\d\d-[a-z0-9-]+\.png$/.test(file)) errors.push(`${name}: keep ${file} looks like 05-duo.png`);
      ids.add(file.replace(/\.png$/, ""));
    }
    if ((set.keep ?? []).length + set.shots.length > 10) errors.push(`${name}: the App Store takes at most 10 screenshots`);
    for (const shot of set.shots) {
      if (!/^\d\d-[a-z0-9-]+$/.test(shot.id)) errors.push(`${name}: shot id ${shot.id} looks like 01-cook`);
      if (ids.has(shot.id) || [...ids].some((id) => id.slice(0, 2) === shot.id.slice(0, 2))) errors.push(`${name}: shot id ${shot.id} is used twice, or shares its number`);
      ids.add(shot.id);
      if (!spec.palettes[shot.palette]) errors.push(`${name}/${shot.id}: no palette ${shot.palette}`);
      if (!shot.headline) errors.push(`${name}/${shot.id}: no headline`);
      if (!/^[a-z-]+$/.test(shot.scene ?? "")) errors.push(`${name}/${shot.id}: scene names a Store scene`);
      if (set.device === "duo") {
        if (!DUO_POSES[shot.pose]) errors.push(`${name}/${shot.id}: pose is one of ${Object.keys(DUO_POSES).join(", ")}`);
        if (shown.has(shot.scene)) errors.push(`${name}/${shot.id}: shows scene ${shot.scene} twice`);
        shown.add(shot.scene);
      }
      if (shot.orientation !== undefined && shot.orientation !== "landscape") errors.push(`${name}/${shot.id}: orientation is landscape or left out`);
      if (shot.orientation === "landscape" && set.device !== "ipad") errors.push(`${name}/${shot.id}: only iPad shots turn landscape`);
      if (shot.touch !== undefined && !(Array.isArray(shot.touch) && shot.touch.length >= 2 && shot.touch.every((p) => Array.isArray(p) && p.length === 2 && p.every((v) => v >= 0 && v <= 1)))) {
        errors.push(`${name}/${shot.id}: touch is two or more [x, y] points, as fractions of the scene`);
      }
    }
  }
  if (spec.creative) {
    const source = spec.sets[spec.creative.source_set];
    if (!source) errors.push(`creative: source_set ${spec.creative.source_set} is not a set`);
    for (const poster of spec.creative.posters ?? []) {
      const sizes = POSTER_SIZES[poster.id];
      if (!sizes) errors.push(`creative: poster ${poster.id} is header or search`);
      else if (!sizes.some(([sw, sh]) => sw === poster.size?.[0] && sh === poster.size?.[1])) errors.push(`creative/${poster.id}: size is one of ${sizes.map((s) => s.join("x")).join(", ")}`);
      if (!spec.palettes[poster.palette]) errors.push(`creative/${poster.id}: no palette ${poster.palette}`);
      if (poster.id === "header" && poster.headline) errors.push("creative/header: no caption; the App Store sets the app's name over the header");
      if (!poster.scenes?.length || poster.scenes.length > 5) errors.push(`creative/${poster.id}: 1 to 5 scenes`);
      const known = source ? scenesFor(source) : [];
      for (const scene of poster.scenes ?? []) if (!known.includes(scene)) errors.push(`creative/${poster.id}: ${spec.creative.source_set} takes no scene ${scene}`);
    }
  }
  return errors;
}

/** The scenes a set needs, in shot order, each once. */
export function scenesFor(set) {
  return [...new Set(set.shots.map((shot) => shot.scene))];
}

const escape = (text) => String(text).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]);

function fontFaces() {
  return `@font-face{font-family:'Nunito';src:url('${pathToFileURL(join(FONTS, "Nunito[wght].ttf")).href}');font-weight:200 1000}`;
}

/** A palette is [top, bottom, ink, soft] and an optional glow colour that lights the canvas behind the device. */
function glowLayer(palette, at = "50% 62%") {
  const glow = palette[4];
  return glow ? `<div class="glow" style="position:absolute;inset:0;background:radial-gradient(60% 42% at ${at},${glow} 0%,transparent 100%);opacity:.55"></div>` : "";
}

/** A shot's frame and scene sizes: a landscape shot turns the set's sizes sideways, and a Duo's scene is its pose's screen. */
export function shotSizes(set, shot) {
  if (set.device === "duo") return { frame: set.size, scene: DUO_POSES[shot.pose]?.size ?? set.size };
  const turn = ([a, b]) => (shot.orientation === "landscape" ? [b, a] : [a, b]);
  return { frame: turn(set.size), scene: turn(set.scene_size ?? set.size) };
}

/**
 * Where everything sits in a frame. The whole device always fits inside the frame, with its button row, so nothing a
 * caption promises is cut off. The caption sits above the device: stacked on iPhone, and on iPad in two columns
 * (headline left, subline right) so the device gets the height. Every length scales with the frame's short side, so
 * each export size keeps one composition.
 */
// iPad captions: the subline's share of the caption width, and the type sizes (in units of the short side / 1320).
const SUBLINE_SHARE = 0.36;
const SUBLINE = { iphone: 46, ipad: 40, duo: 46 };
// A Duo stood half open: the lower half lies on the table, tilted this far back from upright and seen from this far
// away (in device widths). STAND says how much of its flat height and width the drawing then takes.
const STAND_TILT = 52;
const STAND_DISTANCE = 2.2;
function stand(contentW, contentH) {
  const half = contentH / 2;
  const tilt = (STAND_TILT * Math.PI) / 180;
  const grow = (STAND_DISTANCE * contentW) / (STAND_DISTANCE * contentW - half * Math.sin(tilt));
  return { half, grow, flat: half * Math.cos(tilt) * grow };
}

export function frameLayout(set, shot) {
  const { frame: [w, h], scene: [sw, sh] } = shotSizes(set, shot);
  const ipad = set.device === "ipad";
  const u = Math.min(w, h) / 1320;
  const head = (ipad ? 92 : 140) * u;
  const sub = SUBLINE[set.device] * u;
  const bezel = 26 * u;
  const margin = 92 * u;
  const lines = String(shot.headline ?? "").split("\n").length;
  const copy = { left: margin, top: (ipad ? 120 : 150) * u, width: w - 2 * margin };
  // Heights as styled below. The subline's lines are estimated from its length (Nunito averages about half an em a
  // character, rounded up generously); shoot() measures the real page and fails if the caption still runs long.
  const sublineWidth = ipad ? copy.width * SUBLINE_SHARE : Math.min(1050 * u, copy.width);
  const sublineLines = shot.subline ? Math.ceil((shot.subline.length * 0.5 * sub) / sublineWidth) : 0;
  const title = (shot.kicker ? 62 * u : 0) + lines * head;
  const copyH = ipad
    ? Math.max(title, (shot.kicker ? 70 * u : 0) + sublineLines * 1.3 * sub)
    : title + (shot.subline ? 30 * u + sublineLines * 1.3 * sub : 0);
  const deviceTop = copy.top + copyH + 70 * u;
  const duo = set.device === "duo";
  const boxW = w * (ipad ? 0.86 : duo ? 0.92 : 0.8);
  const boxH = h - deviceTop - 90 * u;
  let contentW = Math.min(boxW - 2 * bezel, ((boxH - 2 * bezel) * sw) / sh);
  let device = { width: contentW + 2 * bezel, height: (contentW * sh) / sw + 2 * bezel };
  if (duo && shot.pose === "half-open") {
    // Stood up, the lower half takes less height than it does flat and spreads wider toward the viewer: shrink the
    // Duo until the spread fits across and the two halves fit top to bottom.
    for (let i = 0; i < 40; i += 1) {
      const s = stand(contentW, (contentW * sh) / sw);
      const spread = (contentW + 2 * bezel) * s.grow;
      const tall = s.half + s.flat + 2 * bezel * s.grow;
      if (spread <= boxW && tall <= boxH) break;
      contentW *= 0.97;
    }
    const s = stand(contentW, (contentW * sh) / sw);
    device = { width: contentW + 2 * bezel, height: s.half + s.flat + 2 * bezel * s.grow, spread: (contentW + 2 * bezel) * s.grow, half: s.half };
  }
  // A Duo is squatter than the space under its caption, so it sits in the middle of that space, not at its top.
  const top = duo ? deviceTop + Math.max(0, (boxH - device.height) / 2) : deviceTop;
  return { w, h, u, head, sub, bezel, ipad, duo, copy, device: { ...device, left: (w - device.width) / 2, top } };
}

/** A finger's path over the scene ("touch": [[x, y], ...] as fractions of the scene), drawn as a fading trail. */
function touchLayer(points, width, height, u, palette) {
  if (!points?.length) return "";
  const xy = points.map(([x, y]) => [x * width, y * height]);
  const d = xy.map(([x, y], i) => `${i ? "L" : "M"}${x.toFixed(1)} ${y.toFixed(1)}`).join(" ");
  const [ax, ay] = xy[0];
  const [bx, by] = xy[xy.length - 1];
  const tint = palette[4] ?? palette[3];
  return `<svg class="touch" width="${width}" height="${height}" viewBox="0 0 ${width} ${height}">
<defs><linearGradient id="trail" gradientUnits="userSpaceOnUse" x1="${ax}" y1="${ay}" x2="${bx}" y2="${by}"><stop offset="0" stop-color="${tint}" stop-opacity="0"/><stop offset="1" stop-color="${tint}" stop-opacity=".9"/></linearGradient>
<radialGradient id="tip"><stop offset="0" stop-color="#fff" stop-opacity=".5"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></radialGradient></defs>
<path d="${d}" fill="none" stroke="url(#trail)" stroke-width="${18 * u}" stroke-linecap="round" stroke-linejoin="round"/>
<circle cx="${bx}" cy="${by}" r="${110 * u}" fill="url(#tip)"/>
<circle cx="${bx}" cy="${by}" r="${44 * u}" fill="rgba(255,255,255,.16)" stroke="rgba(255,255,255,.7)" stroke-width="${4 * u}"/>
</svg>`;
}

/** The frame's HTML, laid out by frameLayout. */
export function frameHtml(set, shot, palettes, scenePath) {
  const L = frameLayout(set, shot);
  const { w, h, u, head, sub, bezel, ipad, duo, copy, device } = L;
  const palette = palettes[shot.palette];
  const [top, bottom, ink, soft] = palette;
  const radius = (ipad ? 60 : duo ? 84 : 120) * u;
  const src = pathToFileURL(scenePath).href;
  const contentW = device.width - 2 * bezel;
  // What sits in the frame: an iPhone with its island, an iPad, or the Duo in its pose. Open, the Duo shows its
  // hinge as a soft crease; stood half open, its upper half stands and its lower half lies back in perspective.
  let body;
  let poseCss = "";
  if (duo && shot.pose === "half-open") {
    const inner = radius - bezel;
    poseCss = `.stand{position:absolute;left:${device.left}px;top:${device.top}px;width:${device.width}px;z-index:2}
.half{box-sizing:border-box;width:${device.width}px;height:${device.half + bezel}px;background:#0d0c0b}
.upright{padding:${bezel}px ${bezel}px 0;border-radius:${radius}px ${radius}px 0 0;position:relative;z-index:2;box-shadow:0 0 0 ${3 * u}px rgba(255,255,255,.16) inset}
.flat{padding:0 ${bezel}px ${bezel}px;border-radius:0 0 ${radius}px ${radius}px;transform-origin:top center;transform:perspective(${STAND_DISTANCE * contentW}px) rotateX(${STAND_TILT}deg);box-shadow:0 ${40 * u}px ${120 * u}px rgba(0,0,0,.55),0 0 0 ${3 * u}px rgba(255,255,255,.16) inset}
.screen{width:100%;height:100%;background-image:url("${src}");background-size:100% 200%}
.upright .screen{background-position:top;border-radius:${inner}px ${inner}px 0 0}
.flat .screen{background-position:bottom;border-radius:0 0 ${inner}px ${inner}px}
.device{position:absolute;left:${(w - device.spread) / 2}px;top:${device.top}px;width:${device.spread}px;height:${device.height}px;padding:0;border-radius:0;background:none;box-shadow:none;z-index:0}`;
    body = `<div class="device"></div><div class="stand"><div class="half upright"><div class="screen"></div></div><div class="half flat"><div class="screen"></div></div></div>`;
  } else {
    const wide = shot.pose === "open-wide";
    const hinge = !duo || shot.pose === "closed" ? "" : `<div class="hinge"></div>`;
    if (hinge) {
      poseCss = wide
        ? `.hinge{position:absolute;top:${bezel}px;bottom:${bezel}px;left:50%;width:${18 * u}px;transform:translateX(-50%);background:linear-gradient(90deg,rgba(0,0,0,0),rgba(0,0,0,.34) 45%,rgba(255,255,255,.1) 55%,rgba(0,0,0,0))}`
        : `.hinge{position:absolute;left:${bezel}px;right:${bezel}px;top:50%;height:${18 * u}px;transform:translateY(-50%);background:linear-gradient(180deg,rgba(0,0,0,0),rgba(0,0,0,.34) 45%,rgba(255,255,255,.1) 55%,rgba(0,0,0,0))}`;
    }
    body = `<div class="device"><img src="${src}">${touchLayer(shot.touch, contentW, device.height - 2 * bezel, u, palette)}${hinge}${ipad || duo ? "" : '<div class="island"></div>'}</div>`;
  }
  const headline = escape(shot.headline).replace(/\n/g, "<br>");
  const landscape = shot.orientation === "landscape";
  return `<!doctype html><html><head><meta charset="utf-8"><style>
${fontFaces()}
*{-webkit-font-smoothing:antialiased}
html,body{margin:0;width:${w}px;height:${h}px;overflow:hidden;background:${top}}
.canvas{position:relative;width:${w}px;height:${h}px;background:linear-gradient(165deg,${top} 0%,${bottom} 100%);overflow:hidden}
.grain{position:absolute;inset:0;opacity:.05;background-image:radial-gradient(rgba(255,255,255,.5) 1px,transparent 1px);background-size:${6 * u}px ${6 * u}px}
.copy{position:absolute;left:${copy.left}px;top:${copy.top}px;width:${copy.width}px;color:${ink};z-index:3${ipad ? `;display:flex;justify-content:space-between;align-items:flex-start;gap:${60 * u}px` : ""}}
.copy p{${ipad ? `margin:${(shot.kicker ? 62 : 0) * u + 8 * u}px 0 0;flex:0 0 ${copy.width * SUBLINE_SHARE}px` : ""}}
.kicker{font:800 ${34 * u}px/1 'Nunito',sans-serif;letter-spacing:.16em;text-transform:uppercase;color:${soft};margin-bottom:${28 * u}px}
h1{margin:0;font-family:'Nunito',sans-serif;font-weight:900;font-size:${head}px;line-height:1;letter-spacing:-.025em;white-space:nowrap}
p{margin:${30 * u}px 0 0;font:600 ${sub}px/1.3 'Nunito',sans-serif;color:${soft};max-width:${1050 * u}px}
.device{position:absolute;box-sizing:border-box;left:${device.left}px;top:${device.top}px;width:${device.width}px;height:${device.height}px;border-radius:${radius}px;background:#0d0c0b;padding:${bezel}px;
  box-shadow:0 ${40 * u}px ${120 * u}px rgba(0,0,0,.55),0 0 0 ${3 * u}px rgba(255,255,255,.16) inset;z-index:2}
.device img{display:block;width:100%;height:100%;border-radius:${radius - bezel}px}
.touch{position:absolute;left:${bezel}px;top:${bezel}px}
.island{position:absolute;left:50%;transform:translateX(-50%);top:${bezel + 30 * u}px;width:${300 * u}px;height:${88 * u}px;border-radius:${44 * u}px;background:#000}
${poseCss}
</style></head><body><div class="canvas">${glowLayer(palette, landscape ? "68% 50%" : "50% 62%")}<div class="grain"></div>
<div class="copy"><div class="title">${shot.kicker ? `<div class="kicker">${escape(shot.kicker)}</div>` : ""}<h1>${headline}</h1></div>${shot.subline ? `<p>${escape(shot.subline)}</p>` : ""}</div>
${body}
</div></body></html>`;
}

// Apple's sizes for the iOS 27 product page header and search results art (GET /v1/appAssetLibraryRefData).
export const POSTER_SIZES = {
  header: [[5244, 2950], [3840, 1646]],
  search: [[5244, 2950], [3840, 2560], [3000, 2000], [1920, 1280]],
};

/**
 * A wide poster: the palette, an optional caption on the left, and the scenes as phones fanned across the right.
 * The header carries no caption, because the App Store sets the app's name and icon over it.
 */
export function posterHtml(poster, palettes, scenePaths) {
  const [w, h] = poster.size;
  const [top, bottom, ink, soft] = palettes[poster.palette];
  const u = h / 1646;
  const caption = Boolean(poster.headline);
  // The phones share the space the caption leaves: the right 56% beside a caption, the middle 70% without one.
  const [from, to] = caption ? [0.42 * w, 0.98 * w] : [0.15 * w, 0.85 * w];
  const n = scenePaths.length;
  const phoneW = Math.min(560 * u, (to - from) / (n * 0.92 + 0.3), (h * 0.8) / 2.2);
  const radius = phoneW * 0.15;
  const bezel = phoneW * 0.032;
  const phoneH = phoneW * 2.17 + 2 * bezel;
  const phones = scenePaths.map((path, i) => {
    const offset = i - (n - 1) / 2;
    const x = (from + to) / 2 + offset * phoneW * 0.92 - phoneW / 2;
    const y = (h - phoneH) / 2 + Math.abs(offset) * phoneW * 0.16;
    const tilt = offset * 4;
    return `<div class="phone" style="left:${x}px;top:${y}px;transform:rotate(${tilt}deg);z-index:${10 - Math.abs(offset) * 2}"><img src="${pathToFileURL(path).href}"><div class="island"></div></div>`;
  });
  const headline = caption ? escape(poster.headline).replace(/\n/g, "<br>") : "";
  return `<!doctype html><html><head><meta charset="utf-8"><style>
${fontFaces()}
*{-webkit-font-smoothing:antialiased}
html,body{margin:0;width:${w}px;height:${h}px;overflow:hidden;background:${top}}
.canvas{position:relative;width:${w}px;height:${h}px;background:radial-gradient(120% 140% at 70% 30%,${top} 0%,${bottom} 100%);overflow:hidden}
.grain{position:absolute;inset:0;opacity:.05;background-image:radial-gradient(rgba(255,255,255,.5) 1px,transparent 1px);background-size:${6 * u}px ${6 * u}px}
.copy{position:absolute;left:${180 * u}px;top:50%;transform:translateY(-50%);width:${w * 0.36}px;color:${ink};z-index:20}
.kicker{font:800 ${44 * u}px/1 'Nunito',sans-serif;letter-spacing:.16em;text-transform:uppercase;color:${soft};margin-bottom:${36 * u}px}
h1{margin:0;font-family:'Nunito',sans-serif;font-weight:900;font-size:${150 * u}px;line-height:1;letter-spacing:-.025em}
p{margin:${40 * u}px 0 0;font:600 ${58 * u}px/1.3 'Nunito',sans-serif;color:${soft}}
.phone{position:absolute;width:${phoneW}px;border-radius:${radius}px;background:#0d0c0b;padding:${bezel}px;box-shadow:0 ${50 * u}px ${140 * u}px rgba(0,0,0,.6),0 0 0 ${3 * u}px rgba(255,255,255,.16) inset}
.phone img{display:block;width:100%;border-radius:${radius - bezel}px}
.island{position:absolute;left:50%;transform:translateX(-50%);top:${bezel + phoneW * 0.04}px;width:${phoneW * 0.23}px;height:${phoneW * 0.068}px;border-radius:${phoneW * 0.034}px;background:#000}
</style></head><body><div class="canvas">${glowLayer(palettes[poster.palette], caption ? "70% 50%" : "50% 55%")}<div class="grain"></div>
${caption ? `<div class="copy">${poster.kicker ? `<div class="kicker">${escape(poster.kicker)}</div>` : ""}<h1>${headline}</h1>${poster.subline ? `<p>${escape(poster.subline)}</p>` : ""}</div>` : ""}
${phones.join("\n")}
</div></body></html>`;
}

export const sha256 = (buffer) => createHash("sha256").update(buffer).digest("hex");

/** Where a set's raw scene is: in its checked-in folder ("scenes_from"), or among the scenes Store scenes photographed. */
export function sceneFile(scenesDir, setName, set, scene) {
  return set.scenes_from ? join(ROOT, set.scenes_from, `${scene}.png`) : join(scenesDir, setName, `${scene}.png`);
}

/** Checks a raw scene is there and was taken on the set's device (or in the shot's Duo pose); returns its path. */
export function scenePath(scenesDir, setName, set, scene, shot = {}) {
  const path = sceneFile(scenesDir, setName, set, scene);
  if (!existsSync(path)) throw new Error(`${setName} has no scene ${scene} (${path}); run ${set.scenes_from ? "the Duo tour and check its scenes in" : "Store scenes"}`);
  const { width, height } = decode(readFileSync(path));
  const [sw, sh] = shotSizes(set, shot).scene;
  if (width !== sw || height !== sh) throw new Error(`${path} is ${width}x${height}; ${setName} scenes are ${sw}x${sh}`);
  return path;
}

/** Loads the page, waits for its fonts and images, and writes it as an opaque PNG; returns the PNG's SHA-256. */
async function shoot(page, html, png) {
  await page.goto(pathToFileURL(html).href, { waitUntil: "load" });
  await page.evaluate(async () => {
    // Load every face even where a page sets no text in it, so a missing font file fails here, not as a fallback.
    await Promise.all(["Nunito"].map((f) => document.fonts.load(`600 20px '${f}'`)));
    await document.fonts.ready;
    await Promise.all([...document.images].map((img) => img.decode()));
  });
  const missing = await page.evaluate(() => ["Nunito"].filter((f) => !document.fonts.check(`600 20px '${f}'`)));
  if (missing.length) throw new Error(`fonts did not load: ${missing.join(", ")}`);
  // The caption must end before the device starts, and the whole device must sit inside the frame.
  const clash = await page.evaluate(() => {
    const box = (q) => document.querySelector(q)?.getBoundingClientRect();
    const copy = box(".copy");
    const device = box(".device");
    if (!device) return null;
    const { innerWidth: W, innerHeight: H } = window;
    if (device.left < 0 || device.top < 0 || device.right > W + 0.5 || device.bottom > H + 0.5) return "the device runs off the frame";
    if (copy && copy.bottom > device.top && copy.right > device.left) return "the caption runs into the device";
    const title = document.querySelector(".title");
    const sub = document.querySelector(".copy p");
    const beside = title && sub && sub.getBoundingClientRect().top < title.getBoundingClientRect().bottom;
    if (beside && sub.getBoundingClientRect().left < title.getBoundingClientRect().left + document.querySelector("h1").scrollWidth) return "the headline runs into the subline";
    if (document.querySelector("h1").scrollWidth > window.innerWidth - title.getBoundingClientRect().left) return "the headline runs off the frame";
    return null;
  });
  if (clash) throw new Error(`${html}: ${clash}`);
  const bytes = encodeOpaque(decode(await page.screenshot({ type: "png", animations: "disabled" })));
  writeFileSync(png, bytes);
  return sha256(bytes);
}

async function renderAll({ spec, scenes, out, sets, keepFrom }) {
  const { chromium } = await import("playwright");
  // Fixed rendering: no GPU, no LCD text or hinting differences, sRGB.
  const browser = await chromium.launch({
    args: ["--disable-gpu", "--font-render-hinting=none", "--disable-lcd-text", "--force-color-profile=srgb", "--allow-file-access-from-files"],
  });
  const manifest = {};
  try {
    for (const setName of sets) {
      const set = spec.sets[setName];
      const [w, h] = set.size;
      const page = await browser.newPage({ viewport: { width: w, height: h }, deviceScaleFactor: 1 });
      mkdirSync(join(out, setName), { recursive: true });
      for (const shot of set.shots) {
        const [fw, fh] = shotSizes(set, shot).frame;
        await page.setViewportSize({ width: fw, height: fh });
        const html = join(out, setName, `${shot.id}.html`);
        writeFileSync(html, frameHtml(set, shot, spec.palettes, scenePath(scenes, setName, set, shot.scene, shot)));
        manifest[`${setName}/${shot.id}.png`] = await shoot(page, html, join(out, setName, `${shot.id}.png`));
      }
      await page.close();
      for (const file of set.keep ?? []) {
        const from = join(keepFrom, setName, file);
        if (!existsSync(from)) throw new Error(`${setName} keeps ${file}, but ${from} is missing`);
        copyFileSync(from, join(out, setName, file));
        manifest[`${setName}/${file}`] = sha256(readFileSync(from));
      }
    }
    const creative = spec.creative;
    if (creative && sets.includes(creative.source_set)) {
      const source = spec.sets[creative.source_set];
      mkdirSync(join(out, "creative"), { recursive: true });
      for (const poster of creative.posters) {
        const [w, h] = poster.size;
        const page = await browser.newPage({ viewport: { width: w, height: h }, deviceScaleFactor: 1 });
        const html = join(out, "creative", `${poster.id}.html`);
        const paths = poster.scenes.map((scene) => scenePath(scenes, creative.source_set, source, scene));
        writeFileSync(html, posterHtml(poster, spec.palettes, paths));
        manifest[`creative/${poster.id}.png`] = await shoot(page, html, join(out, "creative", `${poster.id}.png`));
        await page.close();
      }
    }
  } finally {
    await browser.close();
  }
  return manifest;
}

async function main() {
  const { values } = parseArgs({
    options: {
      spec: { type: "string", default: join(ROOT, "distribution/app-store/frames/spec.json") },
      scenes: { type: "string" },
      out: { type: "string" },
      sets: { type: "string" },
      check: { type: "boolean", default: false },
      "validate-only": { type: "boolean", default: false },
      "keep-from": { type: "string" },
    },
  });
  const spec = loadSpec(values.spec);
  const errors = validateSpec(spec);
  if (errors.length) throw new Error(errors.join("\n"));
  if (values["validate-only"]) return console.log(`spec: ${Object.keys(spec.sets).length} sets, fine`);
  if (!values.scenes || !values.out) throw new Error("--scenes DIR and --out DIR are required");
  const sets = values.sets ? values.sets.split(",") : Object.keys(spec.sets);
  const unknown = sets.filter((s) => !spec.sets[s]);
  if (unknown.length) throw new Error(`no set ${unknown.join(", ")} in the spec`);
  const keepFrom = values["keep-from"] ?? join(dirname(values.spec), "../screenshots");
  const manifest = await renderAll({ spec, scenes: values.scenes, out: values.out, sets, keepFrom });
  if (values.check) {
    const again = await renderAll({ spec, scenes: values.scenes, out: join(values.out, ".again"), sets, keepFrom });
    const differ = Object.keys(manifest).filter((k) => manifest[k] !== again[k]);
    if (differ.length) throw new Error(`the same scenes rendered different pixels: ${differ.join(", ")}`);
    console.log(`check: ${Object.keys(manifest).length} frames rendered twice, byte for byte the same`);
  }
  const scenes = {};
  for (const setName of sets) {
    for (const scene of scenesFor(spec.sets[setName])) scenes[`${setName}/${scene}.png`] = sha256(readFileSync(sceneFile(values.scenes, setName, spec.sets[setName], scene)));
  }
  writeFileSync(join(values.out, "manifest.json"), `${JSON.stringify({ scenes, frames: manifest }, null, 2)}\n`);
  for (const [path, hash] of Object.entries(manifest)) console.log(`${hash}  ${path}`);
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch((error) => {
    for (const line of String(error.message).split("\n")) console.error(`::error::${line}`);
    process.exit(1);
  });
}
