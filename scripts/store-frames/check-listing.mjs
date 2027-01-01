#!/usr/bin/env node
// Checks distribution/app-store/listing.json and the captions in frames/spec.json before anything is staged:
// App Store Connect's field limits, the words this listing must never use, the URLs it points at, and (with
// --frames DIR) that every screenshot folder and creative asset the listing names was rendered at an allowed size.
// The stager (spoonjoy/spoonjoy-apple scripts/stage-app-store-listing.rb) checks the same limits again; this runs
// in CI on Linux without Ruby or App Store Connect access.
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { decode } from "./png.mjs";
import { loadSpec } from "./render.mjs";

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
export const LISTING = join(ROOT, "distribution/app-store/listing.json");
export const SPEC = join(ROOT, "distribution/app-store/frames/spec.json");

export const LIMITS = { name: 30, subtitle: 30, promotionalText: 170, description: 4000, keywords: 100, whatsNew: 4000 };
export const CREATIVE_SIZES = { PRODUCT_PAGE_HEADER_ASSET: [[3840, 1646], [5244, 2950]], APP_STORE_SEARCH_RESULTS_ASSET: [[3840, 2560], [2400, 1600]] };
// App-level sections Ari decided on 2026-11-12 (docs/distribution-feasibility.md): free in every territory, the
// lowest honest age rating, and categories. The stager writes them; this keeps them present and as decided.
export const APP_SECTIONS = ["price", "availability", "ageRating", "categories", "contentRightsDeclaration"];

// Copy the listing must never carry. Prices, rankings and awards are not ours to claim; other platforms' names
// break Guideline 2.3.10; Drift is not partnered with Apple TV and makes no qualification or universality claim; the
// last patterns repeat scripts/test-release-contract.sh, which scans this folder too.
export const BANNED = [
  [/\$\s?\d|\bfree\b|\bprice\b/i, "a price"],
  [/#\s?1\b|\bnumber one\b|\bbest\b|\baward/i, "a ranking or award"],
  [/\b(android|google|windows|samsung|roku|fire tv|chromecast|xbox|playstation)\b/i, "another platform's name"],
  [/apple tv/i, "Apple TV"],
  [/\bqualified\b|\bqualification\b|\bcertified\b|\bbluetooth sig\b/i, "a Bluetooth qualification claim"],
  [/\b(every|any|all) (tv|device|app)s?\b|\buniversal\b/i, "a promise that it works with everything"],
  [/command-h/i, "Command-H"],
  [/\b(never|doesn['’]t|does not|won['’]t|can['’]t) (connects?|go(es)? online|sends?|collects?|uses? the (internet|network))\b|\boffline\b|\b(no|without( the| an)?) (internet|network)\b|\bcollects? nothing\b|\bdata not collected\b/i, "a promise that Drift never goes online: \"Got an idea?\" does"],
  [/background (remote|control)|controls? works? in the background/i, "background control"],
  [/apple account/i, "an Apple Account claim"],
  [/(home|drag|scroll).*(worked on hardware|physically passed|confirmed working)/i, "a hardware pass claim"],
];

export function copyOf(listing, spec) {
  const out = [];
  for (const [locale, fields] of Object.entries(listing.localizations ?? {})) {
    for (const [field, text] of Object.entries(fields)) if (typeof text === "string" && !/Url$/.test(field)) out.push([`${locale}.${field}`, text]);
  }
  if (listing.review?.notes) out.push(["review.notes", listing.review.notes]);
  for (const [name, set] of Object.entries(spec.sets ?? {})) {
    for (const shot of set.shots ?? []) for (const key of ["kicker", "headline", "subline"]) if (shot[key]) out.push([`${name}/${shot.id}.${key}`, shot[key]]);
  }
  for (const poster of spec.creative?.posters ?? []) for (const key of ["kicker", "headline", "subline"]) if (poster[key]) out.push([`creative/${poster.id}.${key}`, poster[key]]);
  return out;
}

export function checkListing(listing, spec) {
  const errors = [];
  if (listing.schemaVersion !== 1) errors.push("schemaVersion is 1");
  if (listing.platform !== "IOS") errors.push("platform is IOS");
  for (const section of APP_SECTIONS) if (!(section in listing)) errors.push(`${section} is required`);
  if ("price" in listing && listing.price?.customerPrice !== "0.0") errors.push("price.customerPrice is 0.0, as Ari decided");
  if ("availability" in listing && listing.availability?.allTerritories !== true) errors.push("availability.allTerritories is true, as Ari decided");
  for (const [key, value] of Object.entries(listing.ageRating ?? {})) {
    // "Got an idea?" in Help shows other people's ideas (#67). Apple rates that 4+ too.
    if (key === "userGeneratedContent") { if (value !== true) errors.push("ageRating.userGeneratedContent is true: Help shows other people's ideas"); continue; }
    if (value !== "NONE" && value !== false) errors.push(`ageRating.${key} is ${JSON.stringify(value)}; Drift has no such content, so it is NONE or false`);
  }
  if (listing.ageRating && !("userGeneratedContent" in listing.ageRating)) errors.push("ageRating.userGeneratedContent is true: Help shows other people's ideas");
  const en = listing.localizations?.["en-US"];
  if (!en) return [...errors, "localizations has en-US"];
  for (const field of ["name", "description", "keywords", "supportUrl", "privacyPolicyUrl"]) if (!en[field]) errors.push(`en-US.${field} is required`);
  // 1.0 was the first version, which App Store Connect gives no What's New. Every later version says what changed.
  if (!/^\d+(\.\d+)+$/.test(listing.version?.versionString ?? "")) errors.push("version.versionString looks like 1.1");
  else if (listing.version.versionString === "1.0" && "whatsNew" in en) errors.push("en-US.whatsNew is not allowed on a first version");
  else if (listing.version.versionString !== "1.0" && !en.whatsNew?.trim()) errors.push(`en-US.whatsNew is required: say what is new in ${listing.version.versionString}`);
  for (const [field, limit] of Object.entries(LIMITS)) {
    const text = en[field] ?? "";
    const size = field === "keywords" ? Buffer.byteLength(text) : [...text].length;
    if (size > limit) errors.push(`en-US.${field} is ${size} ${field === "keywords" ? "bytes" : "characters"}; the limit is ${limit}`);
  }
  if (en.keywords && en.keywords.split(",").some((k) => k !== k.trim() || !k)) errors.push("en-US.keywords are comma-separated with no spaces around commas");
  for (const field of ["supportUrl", "privacyPolicyUrl", "marketingUrl"]) if (en[field] && !/^https:\/\//.test(en[field])) errors.push(`en-US.${field} is an https URL`);
  for (const [where, text] of copyOf(listing, spec)) {
    for (const [pattern, what] of BANNED) if (pattern.test(text)) errors.push(`${where} names ${what}: ${JSON.stringify(text.match(pattern)[0])}`);
  }
  if (!/got an idea\?[^\n]*(internet|online|server)/i.test(listing.review?.notes ?? "")) errors.push('review.notes must tell App Review that "Got an idea?" goes online');
  for (const [name, set] of Object.entries(spec.sets ?? {})) {
    const sizes = listing.screenshots?.[name]?.sizes ?? [];
    if (!sizes.some(([w, h]) => w === set.size[0] && h === set.size[1])) errors.push(`${name} frames are ${set.size.join("x")}, not a size listing.json allows`);
  }
  return errors;
}

export function checkFrames(listing, framesDir) {
  const errors = [];
  for (const [name, { sizes }] of Object.entries(listing.screenshots ?? {})) {
    const dir = join(framesDir, name);
    const pngs = existsSync(dir) ? readdirSync(dir).filter((f) => f.endsWith(".png")).sort() : [];
    if (pngs.length === 0) { errors.push(`${name}: no frames`); continue; }
    if (pngs.length > 10) errors.push(`${name}: ${pngs.length} frames; the App Store takes 10`);
    for (const file of pngs) {
      const { width, height, channels } = decode(readFileSync(join(dir, file)));
      if (!sizes.some(([w, h]) => w === width && h === height)) errors.push(`${name}/${file} is ${width}x${height}`);
      if (channels !== 3) errors.push(`${name}/${file} has an alpha channel`);
    }
  }
  for (const [type, path] of Object.entries(listing.creativeAssets ?? {})) {
    const allowed = CREATIVE_SIZES[type];
    if (!allowed) { errors.push(`unknown creative asset ${type}`); continue; }
    const file = join(framesDir, path);
    if (!existsSync(file)) { errors.push(`${type}: ${path} was not rendered`); continue; }
    const { width, height, channels } = decode(readFileSync(file));
    if (!allowed.some(([w, h]) => w === width && h === height)) errors.push(`${type} ${path} is ${width}x${height}`);
    if (channels !== 3) errors.push(`${type} ${path} has an alpha channel`);
  }
  return errors;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const args = process.argv.slice(2);
  const flag = (name) => { const i = args.indexOf(name); return i >= 0 ? args[i + 1] : undefined; };
  const listing = JSON.parse(readFileSync(flag("--listing") ?? LISTING, "utf8"));
  const spec = loadSpec(flag("--spec") ?? SPEC);
  const errors = checkListing(listing, spec);
  const frames = flag("--frames");
  if (frames) errors.push(...checkFrames(listing, frames));
  if (errors.length) {
    for (const error of errors) console.error(`::error::${error}`);
    process.exit(1);
  }
  console.log(`listing.json is ready to stage${frames ? `, with frames from ${frames}` : ""}`);
}
