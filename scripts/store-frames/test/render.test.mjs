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
import { DUO_POSES, frameHtml, frameLayout, loadSpec, posterHtml, scenePath, sha256, shotSizes, validateSpec } from "../render.mjs";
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
  assert.deepEqual(Object.keys(spec.sets), ["iphone-69", "ipad-13", "iphone-duo"]);
  for (const [name, set] of Object.entries(spec.sets)) {
    const sizes = listing().screenshots[name]?.sizes ?? [];
    assert.ok(sizes.some(([w, h]) => w === set.size[0] && h === set.size[1]), `${name} ${set.size} is an App Store size`);
    assert.match(set.shots[0].scene, /^remote(-|$)/, `${name} leads with the remote`);
  }
});

test("the spec refuses bad shots", () => {
  const spec = { palettes: { a: ["#000", "#000", "#fff", "#eee", "#123"] },
    sets: { x: { size: [1, 2], device: "watch", shots: [{ id: "remote", scene: "Remote", palette: "b" }, { id: "remote", scene: "x", palette: "a", headline: "h" }] } } };
  const errors = validateSpec(spec).join("\n");
  for (const what of ["device is iphone, ipad or duo", "looks like 01-cook", "used twice", "no palette b", "no headline", "names a Store scene"]) {
    assert.match(errors, new RegExp(what));
  }
});

test("captions are escaped and set in the bundled font, with nothing from the network", () => {
  const spec = loadSpec(SPEC);
  const html = frameHtml(spec.sets["iphone-69"], { headline: "A <b>\nB", subline: "x & y", palette: "dusk" }, spec.palettes, "/tmp/s.png");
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
  assert.match(captioned, /<h1>Stay in bed.<\/h1>/);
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
  delete en.whatsNew;
  bad.price = { customerPrice: "0.99" };
  delete bad.categories;
  bad.ageRating.violenceRealistic = "INFREQUENT_OR_MILD";
  bad.ageRating.userGeneratedContent = false;
  const spec = loadSpec(SPEC);
  spec.sets["iphone-69"].shots[0].subline = "Controls work in the background";
  const errors = checkListing(bad, spec).join("\n");
  for (const what of ["promotionalText is 171 characters", "no spaces around commas", "a price", "a ranking", "Apple TV", "another platform", "works with everything",
    "qualification", "whatsNew is required", "price.customerPrice is 0.0", "categories is required", "ageRating.violenceRealistic", "ageRating.userGeneratedContent is true", "iphone-69/01-remote.subline names background control"]) {
    assert.match(errors, new RegExp(what.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")));
  }
});

test("nothing people read before installing says Drift stays offline", () => {
  for (const line of ["Drift never connects to the internet.", "It works offline.", "Drift collects nothing.", "Drift doesn't connect to the internet.", "It works without the internet.", "There is no network service.", "Data not collected."]) {
    const said = listing(), spec = loadSpec(SPEC);
    said.localizations["en-US"].description += `\n${line}`;
    spec.sets["iphone-69"].shots[2].subline = line;
    said.review.notes += ` ${line}`;
    assert.equal(checkListing(said, spec).filter((error) => /never goes online/.test(error)).length, 3, line);
  }
  const untold = listing();
  untold.review.notes = untold.review.notes.replace(/got an idea\?/gi, "a page");
  assert.match(checkListing(untold, loadSpec(SPEC)).join("\n"), /must tell App Review/);
});

test("the listing says Drift shows other people's ideas", () => {
  const silent = listing();
  delete silent.ageRating.userGeneratedContent;
  assert.match(checkListing(silent, loadSpec(SPEC)).join("\n"), /ageRating\.userGeneratedContent is true/);
});

test("only the first version goes without What's New", () => {
  const first = listing();
  first.version.versionString = "1.0";
  assert.match(checkListing(first, loadSpec(SPEC)).join("\n"), /whatsNew is not allowed on a first version/);
  delete first.localizations["en-US"].whatsNew;
  assert.deepEqual(checkListing(first, loadSpec(SPEC)), []);
  const long = listing();
  long.localizations["en-US"].whatsNew = "x".repeat(4001);
  assert.match(checkListing(long, loadSpec(SPEC)).join("\n"), /whatsNew is 4001 characters/);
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
      // A Duo shut or stood up is a narrower thing than the frame; everything else fills most of the width.
      const least = set.device === "duo" ? (shot.pose === "open-wide" ? 0.85 : 0.5) : set.device === "ipad" ? 0.6 : 0.7;
      assert.ok(device.width / w >= least, `${name}/${shot.id} device is ${Math.round((100 * device.width) / w)}% of the width`);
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

test("the iPhone Duo set shows every way the Duo is held, from scenes the Duo tour photographed", () => {
  const spec = loadSpec(SPEC);
  const duo = spec.sets["iphone-duo"];
  assert.equal(duo.device, "duo");
  assert.deepEqual(duo.size, [2007, 2853]);
  assert.equal(listing().screenshots["iphone-duo"].displayType, "APP_IPHONE_DUO");
  assert.deepEqual(new Set(duo.shots.map((shot) => shot.pose)), new Set(["open-wide", "half-open", "closed"]), "open, standing and shut");
  assert.equal(new Set(duo.shots.map((shot) => shot.scene)).size, duo.shots.length, "no picture is shown twice");
  // Every scene is checked in, at its pose's size.
  for (const shot of duo.shots) {
    const path = scenePath("/nowhere", "iphone-duo", duo, shot.scene, shot);
    assert.match(path, /distribution\/app-store\/frames\/scenes\/iphone-duo\//);
    const { width, height } = decode(readFileSync(path));
    assert.deepEqual([width, height], DUO_POSES[shot.pose].size, `${shot.id} is the ${shot.pose} screen`);
  }
});

test("a Duo frame draws the pose: a hinge when open, two halves when stood up, neither when shut", () => {
  const spec = loadSpec(SPEC);
  const duo = { size: [2007, 2853], device: "duo", scenes_from: "distribution/app-store/frames/scenes/iphone-duo" };
  const shot = (pose) => ({ id: "01-a", scene: "a", pose, palette: "dusk", headline: "H" });
  assert.deepEqual(shotSizes(duo, shot("open-wide")), { frame: [2007, 2853], scene: [2853, 2007] });
  assert.deepEqual(shotSizes(duo, shot("closed")), { frame: [2007, 2853], scene: [1398, 2034] });
  const wide = frameHtml(duo, shot("open-wide"), spec.palettes, "/tmp/s.png");
  assert.match(wide, /class="hinge"/);
  assert.doesNotMatch(wide, /class="island"/, "the Duo has no island");
  const stood = frameHtml(duo, shot("half-open"), spec.palettes, "/tmp/s.png");
  assert.match(stood, /class="half upright"/);
  assert.match(stood, /class="half flat"/);
  const shut = frameHtml(duo, shot("closed"), spec.palettes, "/tmp/s.png");
  assert.doesNotMatch(shut, /class="hinge"|class="half/);
  for (const pose of Object.keys(DUO_POSES)) {
    const { w, h, copy, device } = frameLayout(duo, shot(pose));
    assert.ok(device.left >= 0 && device.left + device.width <= w, `${pose} fits across`);
    assert.ok(device.top > copy.top && device.top + device.height <= h, `${pose} fits top to bottom`);
  }
});

test("the spec refuses a Duo shot without a pose, and scenes kept outside the listing's folder", () => {
  const spec = { palettes: { a: ["#000", "#000", "#fff", "#eee"] },
    sets: { x: { size: [2007, 2853], device: "duo", scenes_from: "../elsewhere", shots: [{ id: "01-a", scene: "a", palette: "a", headline: "h", pose: "flying" }, { id: "02-b", scene: "a", palette: "a", headline: "h", pose: "closed" }] } } };
  const errors = validateSpec(spec).join("\n");
  assert.match(errors, /pose is one of closed, open-wide, open-tall, half-open/);
  assert.match(errors, /scenes_from is a folder under distribution\/app-store/);
  assert.match(errors, /shows scene a twice/);
});

test("the scene key and the Mac's scene list leave out sets whose scenes are checked in", async () => {
  const { photographedSets } = await import("../scene-key.mjs");
  assert.deepEqual(Object.keys(photographedSets(loadSpec(SPEC))), ["iphone-69", "ipad-13"]);
});
