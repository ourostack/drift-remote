#!/usr/bin/env node
// Which TestFlight builds may go to the App Store by themselves (drift-remote#71, #78). Simulators have no Bluetooth, so a
// build waits for proof when something that can change the connection, or what Drift sends over it, differs from the last
// build proven. A pushed tag app-store/<build> says that build was proven. For every newer build that needs no proof, this
// adds the same tag in this checkout only, which is where the App Store action looks. When the newest build does need it,
// an issue labelled ipad-try says so, and it closes by itself.
//
// It runs in app-store.yml only: anywhere else, its tags could be pushed as if those builds had been proven.
import { execFileSync } from "node:child_process";
import { appendFileSync } from "node:fs";
import { pathToFileURL } from "node:url";

const LABEL = "ipad-try";
const APP = ["DriftRemote", "project.yml", "scripts/bootstrap.sh"];
// Only what is listed here is let through, so a new file needs proof until someone lists it.
const HARMLESS = /^DriftRemote\/(Resources\/(Assets\.xcassets\/|PrivacyInfo\.xcprivacy$)|Model\/SupportDetails\.swift$|UI\/(DriftStyle|RemoteLayout)\.swift$)/;
// These reach Bluetooth only through the coordinator, so only their lines that name it count. The other views turn touches
// and typing into what is sent, so any change to those counts.
// "Got an idea?" knows nothing about the remote, so it counts only once it names it.
const IDEAS_FILE = "DriftRemote/Model/DriftIdeas.swift";
const REMOTE = /coordinator|\b(Remote|HID|Bluetooth|CB)[A-Z]\w*|\bperform\b/;
const VIEW = /^DriftRemote\/UI\/(HelpView|RemoteView|SetupPage)\.swift$/;
// The room the keyboard takes, and the keyboard's own move in the two places whose buttons go at once. Exact, because the
// same read in an `if` or a `.disabled` decides what can be pressed, and the same move elsewhere can leave a button fading.
const ROOM = /^let covered = coordinator\.typing == nil \? 0 : /;
const KEYBOARD_MOVE = ".animation(TypeBar.motion, value: coordinator.typing == nil)";
const AFTER_MOVE = ["case let .tabletop(split):", ".frame(maxWidth: .infinity)"];
// A view with it goes at once. Without it, it can fade, and a button stays there, and pressed, for longer.
const AT_ONCE = ".transition(.identity)";
// What Drift says about the connection. It is only shown and read aloud; which of these it says still counts.
const SAYS = /^    func (?:title|detail)\(for target: TargetKind\) -> String \{\n[^]*?^    \}$/gm;
const WORDS = /: "(?:[^"\\]|\\\(target\.label\))*"$/gm;
// An animation that is given a name. How long it takes still counts: some of what is sent waits for one to end.
const NAMED = /^[ \t]*static let (\w+) = Animation(\.\w+(?:\([\w.:, ]*\))?)[ \t]*\n/gm;
// They run on GitHub's simulators and never reach the app.
const TEST_TARGET = /^  DriftRemote(UI)?Tests:\n(?:(?:   .*|[ \t]*)\n)*/gm;
// "Got an idea?" in Help, which DriftIdeas.swift holds.
const IDEAS = /^ *- package: OuroUIApple\n *product: OuroIdeas(Service)?\n/gm;
// exactVersion is Ouro UI's: its buttons, sheets and the Duo's fold, which Ouro Feel checks before each TestFlight build.
const HARMLESS_SETTING = /^\s*(#.*|(MARKETING_VERSION|CURRENT_PROJECT_VERSION|exactVersion): .*)?$/;

const run = (command, ...args) => execFileSync(command, args, { encoding: "utf8", maxBuffer: 1e8, stdio: ["ignore", "pipe", "pipe"] }).trim();

/** Swift as the App Store gets it: archived as Release, so without what stands in `#if DEBUG`. */
function released(text) {
  return text.replace(/^[ \t]*#if DEBUG[ \t]*\n((?:(?![ \t]*#(?:if|elseif|else|endif)\b).*\n)*)(?:[ \t]*#else[ \t]*\n((?:(?![ \t]*#(?:if|elseif|else|endif)\b).*\n)*))?[ \t]*#endif[ \t]*\n/gm, (_, debug, release = "") => release);
}

/** The lines of Swift that do something in the app as the App Store gets it, whatever an animation is called. */
export function code(text) {
  // Comments can't be told from words, or from code, by the line in a file with these.
  if (/"""|\/\*/.test(text)) return [text];
  text = released(text);
  const whole = text, named = [...whole.matchAll(NAMED)];
  for (const { 0: line, 1: name, 2: timing, index } of named) {
    const type = [...whole.slice(0, index).matchAll(/\b(?:struct|class|enum|actor|extension) (\w+)/g)].at(-1)?.[1];
    if (!type || named.filter((other) => other[1] === name).length > 1) continue;
    const used = new RegExp(`\\b(?:Self|${type})\\.${name}\\b`, "g");
    if (used.test(text)) text = text.replace(line, "").replace(used, () => timing);
  }
  return text.split("\n").map((line) => line.trim()).filter((line) => line && !line.startsWith("//"));
}

/** The lines of a view that name the coordinator, without the ones that only place it. */
const reaches = (text) => code(text).filter((line, index, all) => line !== KEYBOARD_MOVE || !AFTER_MOVE.includes(all[index + 1]))
  .map((line) => line.replace(ROOM, "let covered = ")).filter((line) => /coordinator/i.test(line));

/** Whether a file changed from `before` to `after` in a way that can change the connection or what is sent. */
export function matters(file, before, after) {
  const differs = (lines) => {
    const [was, is] = [before, after].map((text) => lines(`${text}\n`));
    return was.length !== is.length || is.some((line, index) => line !== was[index] && line !== was[index] + AT_ONCE);
  };
  if (HARMLESS.test(file)) return false;
  if (file === IDEAS_FILE && ![before, after].some((text) => code(`${text}\n`).some((line) => REMOTE.test(line)))) return false;
  if (VIEW.test(file)) return differs(reaches);
  if (file === "project.yml") return differs((text) => text.replace(TEST_TARGET, "").replace(IDEAS, "").split("\n").filter((line) => !HARMLESS_SETTING.test(line)));
  if (file === "DriftRemote/Model/RemoteSession.swift") return differs((text) => code(text.replace(SAYS, (says) => says.replace(WORDS, ': ""'))));
  return !file.endsWith(".swift") || !before || !after || differs(code);
}

/** The files that make `build` need proof, when `tried` is the last commit that had it. */
export function reasons(tried, build, root = ".") {
  const git = (...args) => run("git", "-C", root, ...args);
  const text = (rev, file) => git("ls-tree", rev, "--", file) ? git("show", `${rev}:${file}`) : "";
  return git("-c", "core.quotePath=false", "diff", "--name-only", "--no-renames", tried, build, "--", ...APP).split("\n").filter(Boolean)
    .filter((file) => matters(file, text(tried, file), text(build, file)));
}

/** Tags in this checkout every build that needs no proof. Says what the newest build waits for, or nothing. */
export function letThrough(main, root = ".") {
  const git = (...args) => run("git", "-C", root, ...args);
  const builds = (prefix) => git("tag", "--merged", main, "--list", `${prefix}*`).split("\n").map((tag) => tag.slice(prefix.length)).filter((build) => /^\d+$/.test(build)).map(Number).sort((a, b) => a - b);
  const tried = builds("app-store/");
  let waits;
  for (const build of builds("testflight/").filter((number) => number > tried.at(-1))) {
    const files = reasons(`app-store/${tried.at(-1)}`, `testflight/${build}`, root);
    waits = files.length ? { build, files, last: tried.at(-1), sha: git("rev-parse", `testflight/${build}^{commit}`) } : undefined;
    if (!waits) git("tag", `app-store/${build}`, `testflight/${build}^{commit}`);
  }
  return waits;
}

/** Whether the open issue's build is still the one to prove: a newer build only takes its place with a change of its own. */
export function stillAsks(title, build, root = ".") {
  const asked = title.match(/^(?:Try b|B)uild (\d+) /)?.[1];
  return Boolean(asked) && !reasons(`testflight/${asked}`, `testflight/${build}`, root).length;
}

export function issueFor({ build, files, last, sha }) {
  return {
    title: `Build ${build} needs proof that it still works with a real iPad`,
    body: `Build ${build} is on TestFlight. It waits before the App Store, because these can change the Bluetooth connection or what Drift sends over it:

${files.map((file) => `- \`${file}\``).join("\n")}

The last build proven was ${last}: [what changed since](https://github.com/${process.env.GITHUB_REPOSITORY}/compare/app-store/${last}...${sha}).

This is an agent's to finish. Don't end it by asking a person to try the build, and don't label it \`waiting\` for that.

1. Read what changed. If it can't alter the connection or what's sent, teach \`scripts/checks/ipad-try.mjs\` that kind of change, with a test. The build then goes by itself.
2. If it can, look for proof that needs nobody's hands. The tests in \`DriftRemoteTests\` check, without Bluetooth, the bytes of each key and each step of connecting. They can't show what a real iPad does with them: [docs/testing.md](https://github.com/${process.env.GITHUB_REPOSITORY}/blob/main/docs/testing.md) lists what only two devices can show, and what they have shown.
3. Once there is proof, write it here and let this build go:
   \`git fetch origin && git tag app-store/${build} ${sha} && git push origin app-store/${build}\`
   It goes to App Review within the hour, or once the version already there is live.
4. If there is none, write here exactly what's missing, and take the change out or make it one that can be proven, so later builds don't wait behind it.

It closes by itself once the newest build may go.`,
  };
}

/** The kit's TestFlight workflow marks the commit too, because GitHub can refuse the tag. */
function addRefusedTags(main) {
  const [owner, name] = process.env.GITHUB_REPOSITORY.split("/");
  const query = `{ repository(owner: "${owner}", name: "${name}") { object(oid: "${run("git", "rev-parse", main)}") { ... on Commit { history(first: 100) { nodes { oid status { context(name: "TestFlight") { state description } } } } } } } }`;
  for (const { oid, status } of JSON.parse(run("gh", "api", "graphql", "-f", `query=${query}`)).data.repository.object.history.nodes) {
    const build = status?.context?.state === "SUCCESS" && status.context.description?.match(/^Build (\d+) is on TestFlight/)?.[1];
    if (build && !run("git", "tag", "--list", `testflight/${build}`)) run("git", "tag", `testflight/${build}`, oid);
  }
}

function tell(waits) {
  const open = JSON.parse(run("gh", "issue", "list", "--label", LABEL, "--state", "open", "--json", "number,title"))[0];
  if (!waits) {
    if (open) run("gh", "issue", "close", String(open.number), "--comment", "The newest build may go to the App Store now.");
    return "Nothing since the last build proven can change the connection or what Drift sends.";
  }
  const { title, body } = issueFor(waits);
  if (!open) {
    run("gh", "label", "create", LABEL, "--force", "--color", "fbca04", "--description", "A build waits for proof that it works with a real iPad");
    return `Build ${waits.build} needs proof that it works with a real iPad first: ${run("gh", "issue", "create", "--label", LABEL, "--title", title, "--body", body)}`;
  }
  // Whatever the build before waited for, the new one is ready for an agent again.
  if (!stillAsks(open.title, waits.build)) run("gh", "issue", "edit", String(open.number), "--title", title, "--body", body, "--remove-label", "waiting");
  return `Build ${waits.build} waits for proof that it works with a real iPad: #${open.number}`;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  if (!process.env.GITHUB_ACTIONS) { console.error("This runs in app-store.yml only."); process.exit(2); }
  const main = "origin/main";
  addRefusedTags(main);
  const said = tell(letThrough(main));
  console.log(said);
  if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, `${said}\n\n`);
}
