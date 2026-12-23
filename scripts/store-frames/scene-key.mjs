#!/usr/bin/env node
// The Store scenes key of a commit: a hash of everything that can change what the scenes show (the app's screens,
// the scene test, how the scenes are taken) and of each set's simulator and size. Two commits with the same key show
// the same screens, so Store scenes photographs a key once and later runs reuse it. The scene test always takes
// every scene, so choosing shots, captions or palettes in spec.json re-frames the same scenes without a Mac.
// Adapted from spoonjoy/spoonjoy-apple scripts/store-frames/scene-key.mjs.
//
//   node scripts/store-frames/scene-key.mjs [REV] [--root DIR]   prints store-scenes-<key> for REV (default HEAD)
import { createHash } from "node:crypto";
import { execFileSync } from "node:child_process";
import { dirname, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { loadSpec } from "./render.mjs";

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
export const SCREEN_PATHS = [
  "DriftRemote",
  "DriftRemoteUITests/StoreScenesUITests.swift",
  "scripts/bootstrap.sh",
  ".github/workflows/store-scenes.yml",
  ".github/scripts/export-store-scenes.py",
  ".github/scripts/create-store-simulator.py",
];
// project.yml without its version and build numbers: every release bumps them, and they never show on screen.
const VERSION_LINE = /^\s*(MARKETING_VERSION|CURRENT_PROJECT_VERSION): .*\n/gm;

/** The sets a Mac photographs: every set but those whose scenes are checked in ("scenes_from", the iPhone Duo's). */
export function photographedSets(spec) {
  return Object.fromEntries(Object.entries(spec.sets).filter(([, set]) => !set.scenes_from));
}

export function sceneKey(rev = "HEAD", root = ROOT) {
  const git = (...args) => execFileSync("git", ["-C", root, ...args], { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 });
  const tree = git("ls-tree", "-r", rev, "--", ...SCREEN_PATHS);
  const project = git("show", `${rev}:project.yml`).replace(VERSION_LINE, "");
  const spec = loadSpec({ text: git("show", `${rev}:distribution/app-store/frames/spec.json`) });
  const sets = Object.fromEntries(Object.entries(photographedSets(spec)).map(([name, set]) => [name, { simulator: set.simulator, scene_size: set.scene_size }]));
  return `store-scenes-${createHash("sha256").update(tree).update(project).update(JSON.stringify(sets)).digest("hex").slice(0, 20)}`;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const args = process.argv.slice(2);
  const at = args.indexOf("--root");
  const root = at >= 0 ? resolve(args.splice(at, 2)[1]) : ROOT;
  console.log(sceneKey(args[0] ?? "HEAD", root));
}
