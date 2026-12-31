#!/usr/bin/env node
// Stops a change to what Drift sends, or when, until someone has read it. A merge goes to App Review by itself, and Help,
// the privacy manifest, the listing and the privacy page all say what an idea sends (#67). Reads Drift's own code for "Got an
// idea?" and Ouro UI's, at the version project.yml pins. Words and layout change freely.
//
//   node scripts/checks/goes-online.mjs            fails when it isn't what distribution/goes-online.json holds
//   node scripts/checks/goes-online.mjs approve    after reading it: writes that file
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { code } from "./ipad-try.mjs";

const RECORD = "distribution/goes-online.json";
const KIT = "https://github.com/ourostack/ouro-ui-apple";
const sha = (lines) => createHash("sha256").update(lines.join("\n")).digest("hex").slice(0, 16);
/** What's said on screen changes nothing that is sent. Where it goes and who reads it do. */
const unworded = (line) => /board|service|http|readBy/i.test(line) ? line : line.replace(/"(?:[^"\\]|\\.)*"/g, '""');

/** Drift's lines that decide it: all of DriftIdeas.swift, and each line elsewhere that names the board. files: {path: text}. */
export function drifts(files) {
  return Object.keys(files).sort().flatMap((path) => code(`${files[path]}\n`).map(unworded)
    .filter((line) => path.endsWith("/DriftIdeas.swift") || /ideas|\.drift\b/i.test(line)).map((line) => `${path}: ${line}`));
}

const LAYOUT = new RegExp(`^\\.(${["padding", "font", "frame", "foregroundStyle", "background", "overlay", "opacity", "lineLimit", "multilineTextAlignment", "fixedSize",
  "minimumScaleFactor", "clipShape", "contentShape", "cornerRadius", "shadow", "tint", "textCase", "layoutPriority", "listRowInsets", "listRowSeparator", "listRowBackground",
  "scrollContentBackground", "transition", "animation", "ignoresSafeArea", "accessibilityLabel", "accessibilityHint", "accessibilityHidden", "accessibilityIdentifier", "accessibilityAddTraits"].join("|")})\\(|^(Spacer|Divider)\\(`);

/** The kit's: all that talks to the service, and the screens without their words and layout. A line nobody has listed as
 * layout counts, so a new way to send something can't slip by. */
export function kits(files) {
  return Object.keys(files).sort().flatMap((path) => code(`${files[path]}\n`)
    .map((line) => path.includes("OuroIdeasService/") ? line : unworded(line).trim())
    .filter((line) => path.includes("OuroIdeasService/") || !(LAYOUT.test(line) && !/[{}]/.test(line))).map((line) => `${path}: ${line}`));
}

export function pinned(project) {
  const version = /url: https:\/\/github\.com\/ourostack\/ouro-ui-apple\n(?: *#.*\n)* *exactVersion: "?([\d.]+)"?\n/.exec(project)?.[1];
  if (!version) throw new Error("project.yml doesn't pin Ouro UI for Apple to one version");
  return version;
}

const swift = (root, ...folders) => Object.fromEntries(folders.flatMap((folder) => readdirSync(join(root, folder), { recursive: true })
  .filter((name) => name.endsWith(".swift")).map((name) => [`${folder}/${name}`, readFileSync(join(root, folder, name), "utf8")])));

function kitAt(version) {
  const root = mkdtempSync(join(tmpdir(), "drift-kit-"));
  try {
    const git = (...args) => execFileSync("git", args, { stdio: ["ignore", "ignore", "inherit"] });
    git("-c", "advice.detachedHead=false", "clone", "-q", "--depth", "1", "--filter=blob:none", "--sparse", "--branch", `v${version}`, KIT, root);
    git("-C", root, "sparse-checkout", "set", "Sources/OuroIdeas", "Sources/OuroIdeasService");
    return swift(root, "Sources/OuroIdeas", "Sources/OuroIdeasService");
  } finally { rmSync(root, { recursive: true, force: true }); }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const version = pinned(readFileSync("project.yml", "utf8"));
  const now = { drift: sha(drifts(swift(".", "DriftRemote"))), kit: sha(kits(kitAt(version))) };
  if (process.argv[2] === "approve") {
    writeFileSync(RECORD, `${JSON.stringify(now, null, 2)}\n`);
  } else {
    const read = JSON.parse(readFileSync(RECORD, "utf8"));
    const changed = [read.drift !== now.drift && "Drift's code for \"Got an idea?\"", read.kit !== now.kit && `Ouro UI v${version}'s code for it`].filter(Boolean);
    if (changed.length) {
      console.log(`::error::${changed.join(" and ")} changed, so Drift may send something new, or send it sooner. Read the change against Help, PrivacyInfo.xcprivacy, distribution/app-store/listing.json and https://mendelow.me/drift/privacy/. Correct what isn't true any more, then run: node scripts/checks/goes-online.mjs approve`);
      process.exitCode = 1;
    }
  }
}
