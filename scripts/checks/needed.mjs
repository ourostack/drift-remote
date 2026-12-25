#!/usr/bin/env node
// Which Mac checks a commit still needs. A check that passed on an app is not run again on the same app: its key is a
// hash of what can change its answer, and a pass leaves an artifact named for that key. No artifact, an
// expired one (two weeks) or GitHub not answering all mean the check runs. CI's key also holds the runner's image, so a
// new Xcode or iOS tests the app again. The phones' and the Duo's don't: this runs on Linux and can't see that Mac, nor
// a change to Ouro UI's shared workflows, so there an old pass can count for up to those two weeks.
//
//   node scripts/checks/needed.mjs plan           what a pull request needs of phones, duo and scenes (HEAD is its merge)
//   node scripts/checks/needed.mjs tests          whether CI must run the app's tests on HEAD
//   node scripts/checks/needed.mjs verdict        fails unless every check the plan asked for passed
import { createHash } from "node:crypto";
import { execFileSync } from "node:child_process";
import { appendFileSync } from "node:fs";
import { pathToFileURL } from "node:url";

const APP = ["DriftRemote", "scripts/bootstrap.sh", "scripts/checks/needed.mjs"];
const TIP = "DriftRemoteUITests/KeyboardTip.swift";
/** inputs: everything that can change the answer. asked: the changes in a pull request that ask for the check. */
export const CHECKS = {
  tests: { inputs: [...APP, "DriftRemoteTests", "DriftRemoteUITests", ".github/workflows/ci.yml", ".github/scripts/create-store-simulator.py"] },
  phones: {
    inputs: [...APP, TIP, "DriftRemoteUITests/FeelUITests.swift", ".github/workflows/feel-phones.yml", ".github/workflows/screens.yml"],
    asked: ["DriftRemote/UI", "DriftRemote/Resources", "DriftRemoteUITests/FeelUITests.swift", "project.yml", ".github/workflows/feel-phones.yml", ".github/workflows/screens.yml"],
  },
  duo: {
    inputs: [...APP, TIP, "DriftRemoteUITests/DuoTourUITests.swift", "DriftRemoteTests/RemoteLayoutTests.swift", "scripts/duo", ".github/workflows/duo-tour.yml"],
    asked: ["DriftRemote/UI", "DriftRemoteUITests/DuoTourUITests.swift", "DriftRemoteTests/RemoteLayoutTests.swift", "scripts/duo", "project.yml", ".github/workflows/duo-tour.yml"],
  },
  // store-scenes.yml has a key of its own (scripts/store-frames/scene-key.mjs), so it is only asked for here.
  scenes: {
    asked: ["DriftRemote/UI", "DriftRemoteUITests/StoreScenesUITests.swift", "distribution/app-store", "scripts/store-frames", ".github/workflows/store-scenes.yml",
      ".github/scripts/export-store-scenes.py", ".github/scripts/create-store-simulator.py"],
  },
};
// A release bumps these, and they change nothing a check looks at.
const VERSION_LINE = /^\s*(MARKETING_VERSION|CURRENT_PROJECT_VERSION): .*\n/gm;

const git = (root, ...args) => execFileSync("git", ["-C", root, ...args], { encoding: "utf8", maxBuffer: 64 * 1024 * 1024, stdio: ["ignore", "pipe", "ignore"] });

export function key(check, kit, root = ".", rev = "HEAD") {
  const tree = git(root, "ls-tree", "-r", rev, "--", ...CHECKS[check].inputs);
  const project = git(root, "show", `${rev}:project.yml`).replace(VERSION_LINE, "");
  return createHash("sha256").update(JSON.stringify([check, tree, project, kit])).digest("hex").slice(0, 20);
}

export function asked(check, changed) {
  return changed.some((file) => CHECKS[check].asked.some((path) => file === path || file.startsWith(`${path}/`)));
}

/** wanted and results are {phones, duo, scenes}: "true" or "false", and GitHub's word for how each job ended. */
export function failures(wanted, results) {
  return Object.keys(wanted).filter((check) => !(results[check] === "success" || (wanted[check] === "false" && results[check] === "skipped")));
}

// project.yml takes the newest Ouro UI for Apple from a version up, so a new release of it is a new app to test.
function newestKit() {
  const url = "https://github.com/ourostack/ouro-ui-apple";
  try {
    return execFileSync("git", ["ls-remote", "--tags", "--refs", "--sort=-v:refname", url, "v*"], { encoding: "utf8", timeout: 60000 }).split("\n")[0].split("\t")[0] || `unknown ${Date.now()}`;
  } catch {
    return `unknown ${Date.now()}`;
  }
}

async function passed(name) {
  try {
    const answer = await fetch(`https://api.github.com/repos/${process.env.GITHUB_REPOSITORY}/actions/artifacts?name=${name}&per_page=10`, { headers: { Authorization: `Bearer ${process.env.GH_TOKEN}` } });
    return answer.ok && (await answer.json()).artifacts.some((artifact) => !artifact.expired);
  } catch {
    return false;
  }
}

function say(outputs, line) {
  console.log(line, outputs);
  if (process.env.GITHUB_OUTPUT) appendFileSync(process.env.GITHUB_OUTPUT, Object.entries(outputs).map(([name, value]) => `${name}=${value}\n`).join(""));
  if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, `${line}\n\n`);
}

async function main(command) {
  if (command === "tests") {
    // Main counts only its own passes, so every app a release takes from main has passed on main.
    const hash = key("tests", `${newestKit()} ${process.env.ImageVersion ?? ""}`);
    const names = [`passed-tests-main-${hash}`, `passed-tests-${hash}`];
    const onMain = process.env.GITHUB_REF === "refs/heads/main";
    const before = (await passed(names[0])) || (!onMain && (await passed(names[1])));
    say({ run: !before, marker: onMain ? names[0] : names[1] }, before ? "These tests already passed on this same app, so they don't run again." : "The app's tests run.");
  } else if (command === "plan") {
    const changed = git(".", "diff", "--name-only", "--no-renames", "HEAD^1", "HEAD").split("\n").filter(Boolean);
    const kit = newestKit();
    const outputs = { scenes: asked("scenes", changed) };
    for (const check of ["phones", "duo"]) {
      outputs[`${check}-marker`] = `passed-${check}-${key(check, kit)}`;
      outputs[check] = asked(check, changed) && !(await passed(outputs[`${check}-marker`]));
    }
    const words = { phones: "six iPhones", duo: "the Duo tour", scenes: "Store scenes" };
    const runs = Object.keys(words).filter((check) => outputs[check]).map((check) => words[check]);
    say(outputs, runs.length ? `Runs: ${runs.join(", ")}. The rest already passed on this same app, or this change doesn't ask for it.` : "Nothing to run: each check passed on this same app, or this change doesn't ask for it.");
  } else if (command === "verdict") {
    const failed = failures(JSON.parse(process.env.WANTED), JSON.parse(process.env.RESULTS));
    if (failed.length) { console.error(`::error::Not passed: ${failed.join(", ")}`); process.exit(1); }
    console.log("Every check this change needs has passed.");
  } else {
    console.error("Say plan, tests or verdict."); process.exit(2);
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) await main(process.argv[2]);
