// Adapted from spoonjoy/spoonjoy-apple scripts/store-frames/test/render.test.mjs.
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { test } from "node:test";
import * as zlib from "node:zlib";
import { fileURLToPath } from "node:url";
import { decode, encodeOpaque } from "../png.mjs";
import { frameHtml, frameLayout, loadSpec, posterHtml, sha256, shotSizes, validateSpec } from "../render.mjs";
import { checkFrames, checkListing } from "../check-listing.mjs";

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(HERE, "../../..");
const SPEC = join(ROOT, "distribution/app-store/frames/spec.json");
const LISTING = join(ROOT, "distribution/app-store/listing.json");
const listing = () => JSON.parse(readFileSync(LISTING, "utf8"));

function solid(width, height, rgba) {
  const pixels = Buffer.alloc(width * height * 4);
  for (let i = 0; i < width * height; i += 1) pixels.set(rgba, i * 4);
  return { width, height, channels: 4, pixels };
}

test("an opaque RGBA image comes back as RGB with the same pixels", () => {
  const png = encodeOpaque(solid(5, 3, [20, 26, 51, 255]));
  const back = decode(png);
  assert.deepEqual([back.width, back.height, back.channels], [5, 3, 3]);
  assert.deepEqual([...back.pixels.subarray(0, 3)], [20, 26, 51]);
  assert.equal(png[25], 2, "colour type 2 is RGB, no alpha");
  assert.equal(sha256(png), sha256(encodeOpaque(decode(png))), "re-encoding is stable");
});

test("a pixel that is not opaque fails instead of being flattened", () => {
  assert.throws(() => encodeOpaque(solid(2, 2, [0, 0, 0, 128])), /not opaque/);
});

test("the checked-in spec is valid and its sets are App Store sizes in listing.json", () => {
  const spec = loadSpec(SPEC);
  assert.deepEqual(validateSpec(spec), []);
  assert.deepEqual(Object.keys(spec.sets), ["iphone-69", "ipad-13"]);
  for (const [name, set] of Object.entries(spec.sets)) {
    const sizes = listing().screenshots[name]?.sizes ?? [];
    assert.ok(sizes.some(([w, h]) => w === set.size[0] && h === set.size[1]), `${name} ${set.size} is an App Store size`);
    assert.equal(set.shots[0].scene, "remote", `${name} leads with the remote`);
  }
});

test("the spec refuses bad shots", () => {
  const spec = { palettes: { a: ["#000", "#000", "#fff", "#eee", "#123"] },
    sets: { x: { size: [1, 2], device: "watch", shots: [{ id: "remote", scene: "Remote", palette: "b" }, { id: "remote", scene: "x", palette: "a", headline: "h" }] } } };
  const errors = validateSpec(spec).join("\n");
  for (const what of ["device is iphone or ipad", "looks like 01-cook", "used twice", "no palette b", "no headline", "names a Store scene"]) {
    assert.match(errors, new RegExp(what));
  }
});

test("captions are escaped and set in the bundled font, with nothing from the network", () => {
  const spec = loadSpec(SPEC);
  const html = frameHtml(spec.sets["iphone-69"], { headline: "A <b>\nB", subline: "x & y", palette: "indigo" }, spec.palettes, "/tmp/s.png");
  assert.match(html, /A &lt;b&gt;<br>B/);
  assert.match(html, /x &amp; y/);
  assert.match(html, /scripts\/store-frames\/fonts\/Nunito/);
  assert.doesNotMatch(html, /https?:\/\//, "nothing loads from the network");
});

test("rendering the same scenes twice gives the same bytes, at the exact size, without alpha", { timeout: 120000 }, () => {
  const dir = mkdtempSync(join(tmpdir(), "store-frames-"));
  const spec = {
    palettes: { indigo: ["#141A33", "#07080B", "#F5F6F2", "#B9C1FF", "#7D8DFF"] },
    sets: { tiny: { size: [264, 574], scene_size: [60, 130], device: "iphone",
      shots: [{ id: "01-remote", scene: "remote", palette: "indigo", kicker: "Drift", headline: "Your phone is\nthe remote", subline: "Drag." }] } },
  };
  writeFileSync(join(dir, "spec.json"), JSON.stringify(spec));
  mkdirSync(join(dir, "scenes/tiny"), { recursive: true });
  writeFileSync(join(dir, "scenes/tiny/remote.png"), encodeOpaque(solid(60, 130, [7, 8, 11, 255])));
  const out = execFileSync(process.execPath, [join(HERE, "../render.mjs"), "--spec", join(dir, "spec.json"), "--scenes", join(dir, "scenes"), "--out", join(dir, "out"), "--check"], { encoding: "utf8" });
  assert.match(out, /rendered twice, byte for byte the same/);
  const frame = decode(readFileSync(join(dir, "out/tiny/01-remote.png")));
  assert.deepEqual([frame.width, frame.height, frame.channels], [264, 574, 3]);
  const manifest = JSON.parse(readFileSync(join(dir, "out/manifest.json"), "utf8"));
  assert.equal(manifest.frames["tiny/01-remote.png"], sha256(readFileSync(join(dir, "out/tiny/01-remote.png"))));
});

test("a scene taken on the wrong device is refused", { timeout: 60000 }, () => {
  const dir = mkdtempSync(join(tmpdir(), "store-frames-"));
  mkdirSync(join(dir, "scenes/iphone-69"), { recursive: true });
  writeFileSync(join(dir, "scenes/iphone-69/remote.png"), encodeOpaque(solid(10, 10, [0, 0, 0, 255])));
  assert.throws(() => execFileSync(process.execPath, [join(HERE, "../render.mjs"), "--scenes", join(dir, "scenes"), "--out", join(dir, "out"), "--sets", "iphone-69"], { encoding: "utf8", stdio: "pipe" }),
    (error) => /is 10x10; iphone-69 scenes are 1320x2868/.test(error.stderr));
});

test("the header and search art use Apple's sizes, and the header has no caption", () => {
  const spec = loadSpec(SPEC);
  assert.deepEqual(spec.creative.posters.map((p) => p.id), ["header", "search"]);
  const broken = structuredClone(spec);
  broken.creative.posters[0].size = [4000, 2000];
  broken.creative.posters[0].headline = "Hi";
  broken.creative.posters[1].scenes = ["remote", "settings"];
  const errors = validateSpec(broken).join("\n");
  assert.match(errors, /creative\/header: size is one of 5244x2950, 3840x1646/);
  assert.match(errors, /creative\/header: no caption/);
  assert.match(errors, /iphone-69 takes no scene settings/);
});

test("a poster without a caption puts the phones in the middle; with one, beside it", () => {
  const spec = loadSpec(SPEC);
  const [header, search] = spec.creative.posters;
  const bare = posterHtml(header, spec.palettes, ["/a.png", "/b.png", "/c.png"]);
  assert.doesNotMatch(bare, /<h1>/);
  assert.equal((bare.match(/class="phone"/g) ?? []).length, 3);
  const captioned = posterHtml(search, spec.palettes, ["/a.png"]);
  assert.match(captioned, /<h1>Your phone,<br>the remote<\/h1>/);
  const left = Number(captioned.match(/class="phone" style="left:([\d.]+)px/)[1]);
  assert.ok(left > search.size[0] * 0.42, "the phone stays right of the caption");
});

test("the checked-in listing passes, with Ari's app-level decisions", () => {
  assert.deepEqual(checkListing(listing(), loadSpec(SPEC)), []);
});

test("the listing refuses prices, other platforms, partnerships, overlong copy and undecided app sections", () => {
  const bad = listing();
  const en = bad.localizations["en-US"];
  en.promotionalText = "x".repeat(171);
  en.keywords = "a, b";
  en.description = "The #1 remote, now $0.99. Works with Apple TV, Roku and every TV. Bluetooth qualified.";
  en.whatsNew = "New";
  bad.price = { customerPrice: "0.99" };
  delete bad.categories;
  bad.ageRating.violenceRealistic = "INFREQUENT_OR_MILD";
  const spec = loadSpec(SPEC);
  spec.sets["iphone-69"].shots[0].subline = "Controls work in the background";
  const errors = checkListing(bad, spec).join("\n");
  for (const what of ["promotionalText is 171 characters", "no spaces around commas", "a price", "a ranking", "Apple TV", "another platform", "works with everything",
    "qualification", "whatsNew is not allowed", "price.customerPrice is 0.0", "categories is required", "ageRating.violenceRealistic", "iphone-69/01-remote.subline names background control"]) {
    assert.match(errors, new RegExp(what.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")));
  }
});

test("rendered frames must be listing sizes, opaque, and include the creative art", () => {
  const dir = mkdtempSync(join(tmpdir(), "listing-frames-"));
  mkdirSync(join(dir, "iphone-69"), { recursive: true });
  mkdirSync(join(dir, "ipad-13"), { recursive: true });
  writeFileSync(join(dir, "iphone-69/01-remote.png"), encodeOpaque(solid(4, 4, [0, 0, 0, 255])));
  const errors = checkFrames(listing(), dir).join("\n");
  assert.match(errors, /iphone-69\/01-remote.png is 4x4/);
  assert.match(errors, /ipad-13: no frames/);
  assert.match(errors, /PRODUCT_PAGE_HEADER_ASSET: creative\/header.png was not rendered/);
});

test("the scene key changes with the screens, not with captions or version numbers", async () => {
  const { sceneKey } = await import("../scene-key.mjs");
  const repo = mkdtempSync(join(tmpdir(), "scene-key-"));
  const git = (...args) => execFileSync("git", ["-C", repo, ...args], { encoding: "utf8" });
  const write = (path, text) => {
    mkdirSync(dirname(join(repo, path)), { recursive: true });
    writeFileSync(join(repo, path), text);
  };
  const commit = () => {
    git("add", "-A");
    git("-c", "user.name=t", "-c", "user.email=t@example.com", "commit", "-qm", "c", "--allow-empty");
    return sceneKey("HEAD", repo);
  };
  git("init", "-q");
  write("distribution/app-store/frames/spec.json", readFileSync(SPEC, "utf8"));
  write("project.yml", "settings:\n  MARKETING_VERSION: 1.0\n  CURRENT_PROJECT_VERSION: 3\n  SWIFT_VERSION: 6.0\n");
  write("DriftRemote/UI/RemoteView.swift", "struct A {}\n");
  const first = commit();
  assert.match(first, /^store-scenes-[0-9a-f]{20}$/);
  write("distribution/app-store/frames/spec.json", readFileSync(SPEC, "utf8").replace("Nothing to", "Nothing at all to"));
  write("project.yml", "settings:\n  MARKETING_VERSION: 1.1\n  CURRENT_PROJECT_VERSION: 4\n  SWIFT_VERSION: 6.0\n");
  assert.equal(commit(), first, "captions and version bumps keep the key");
  write("DriftRemote/UI/RemoteView.swift", "struct B {}\n");
  const screens = commit();
  assert.notEqual(screens, first, "a screen change makes a new key");
  write("project.yml", "settings:\n  MARKETING_VERSION: 1.1\n  CURRENT_PROJECT_VERSION: 4\n  SWIFT_VERSION: 6.1\n");
  assert.notEqual(commit(), screens, "a build setting change makes a new key");
});

test("a truncated PNG fails instead of decoding as black", () => {
  const png = encodeOpaque(solid(40, 40, [10, 20, 30, 255]));
  const idat = png.indexOf("IDAT");
  const length = png.readUInt32BE(idat - 4);
  const short = zlib.deflateSync(zlib.inflateSync(png.subarray(idat + 4, idat + 4 + length)).subarray(0, 100));
  const head = Buffer.from(png.subarray(0, idat - 4));
  const chunk = Buffer.alloc(12 + short.length);
  chunk.writeUInt32BE(short.length, 0);
  chunk.write("IDAT", 4, "ascii");
  short.copy(chunk, 8);
  assert.throws(() => decode(Buffer.concat([head, chunk])), /PNG data is 100 bytes/);
});

test("every checked-in shot frames its whole device, button row included, below the caption", () => {
  const spec = loadSpec(SPEC);
  for (const [name, set] of Object.entries(spec.sets)) {
    for (const shot of set.shots) {
      const { w, h, copy, device } = frameLayout(set, shot);
      assert.ok(device.left >= 0 && device.left + device.width <= w, `${name}/${shot.id} fits across`);
      assert.ok(device.top > copy.top && device.top + device.height <= h, `${name}/${shot.id} fits top to bottom`);
      assert.ok(device.width / w >= (set.device === "ipad" ? 0.6 : 0.7), `${name}/${shot.id} device is ${Math.round((100 * device.width) / w)}% of the width`);
    }
  }
});

test("a landscape iPad shot turns its frame and scene sideways, and leads with a touch on the trackpad", () => {
  const spec = loadSpec(SPEC);
  const ipad = spec.sets["ipad-13"];
  const sideways = ipad.shots.find((shot) => shot.orientation === "landscape");
  assert.ok(sideways, "iPad shows the remote in landscape");
  assert.deepEqual(shotSizes(ipad, sideways), { frame: [2752, 2064], scene: [2752, 2064] });
  assert.ok(listing().screenshots["ipad-13"].sizes.some(([w, h]) => w === 2752 && h === 2064), "landscape is an App Store size");
  for (const set of Object.values(spec.sets)) assert.ok(set.shots[0].touch, "the hero shot shows a finger on the trackpad");
  assert.match(frameHtml(ipad, ipad.shots[0], spec.palettes, "/tmp/s.png"), /<svg class="touch"/);
});

test("the spec refuses a bad touch path and a landscape iPhone", () => {
  const spec = { palettes: { a: ["#000", "#000", "#fff", "#eee"] },
    sets: { x: { size: [1, 2], device: "iphone", shots: [{ id: "01-a", scene: "a", palette: "a", headline: "h", orientation: "landscape", touch: [[2, 0]] }] } } };
  const errors = validateSpec(spec).join("\n");
  assert.match(errors, /only iPad shots turn landscape/);
  assert.match(errors, /touch is two or more/);
});
