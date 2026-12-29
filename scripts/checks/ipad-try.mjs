#!/usr/bin/env node
// Which TestFlight builds may go to the App Store without a try on a real iPad (drift-remote#71). Simulators have no
// Bluetooth, so a build needs a try when something that can change the connection, or what Drift sends over it, differs
// from the last build tried. A pushed tag app-store/<build> says that build was tried. For every newer build that needs no
// try, this adds the same tag in this checkout only, which is where the App Store action looks. When the newest build does
// need one, an issue labelled ipad-try says so, and it closes by itself.
//
// It runs in app-store.yml only: anywhere else, its tags could be pushed as if somebody had tried those builds.
import { execFileSync } from "node:child_process";
import { appendFileSync } from "node:fs";
import { pathToFileURL } from "node:url";

const LABEL = "ipad-try";
const APP = ["DriftRemote", "project.yml", "scripts/bootstrap.sh"];
// Only what is listed here is let through, so a new file needs a try until someone lists it.
const HARMLESS = /^DriftRemote\/(Resources\/(Assets\.xcassets\/|PrivacyInfo\.xcprivacy$)|Model\/SupportDetails\.swift$|UI\/(DriftStyle|RemoteLayout)\.swift$)/;
// These reach Bluetooth only through the coordinator, so only their lines that name it count. The other views turn touches
// and typing into what is sent, so any change to those counts.
const VIEW = /^DriftRemote\/UI\/(HelpView|RemoteView|SetupPage)\.swift$/;
// exactVersion is Ouro UI's: its buttons, sheets and the Duo's fold, which Ouro Feel checks before each TestFlight build.
const HARMLESS_SETTING = /^\s*(#.*|(MARKETING_VERSION|CURRENT_PROJECT_VERSION|exactVersion): .*)?$/;

const run = (command, ...args) => execFileSync(command, args, { encoding: "utf8", maxBuffer: 1e8, stdio: ["ignore", "pipe", "pipe"] }).trim();

/** The files that make `build` need a try, when `tried` is the last commit that had one. */
export function reasons(tried, build, root = ".") {
  const git = (...args) => run("git", "-C", root, ...args);
  const lines = (rev, file, keep) => git("ls-tree", rev, "--", file) ? git("show", `${rev}:${file}`).split("\n").filter(keep).map((line) => line.trim()).join("\n") : "";
  const differs = (file, keep) => lines(tried, file, keep) !== lines(build, file, keep);
  return git("-c", "core.quotePath=false", "diff", "--name-only", "--no-renames", tried, build, "--", ...APP).split("\n").filter(Boolean).filter((file) => {
    if (HARMLESS.test(file)) return false;
    if (VIEW.test(file)) return differs(file, (line) => /coordinator/i.test(line));
    if (file === "project.yml") return differs(file, (line) => !HARMLESS_SETTING.test(line));
    return true;
  });
}

/** Tags in this checkout every build that needs no try. Says what the newest build waits for, or nothing. */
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

/** Whether the open issue's build is still the one to try: a newer build only takes its place with a change of its own. */
export function stillAsks(title, build, root = ".") {
  const asked = title.match(/^Try build (\d+) /)?.[1];
  return Boolean(asked) && !reasons(`testflight/${asked}`, `testflight/${build}`, root).length;
}

export function issueFor({ build, files, last, sha }) {
  return {
    title: `Try build ${build} on a real iPad, so it can go to the App Store`,
    body: `Build ${build} is on TestFlight. It won't go to the App Store until someone has tried it with a real iPad, because simulators have no Bluetooth and these can change the connection or what Drift sends:

${files.map((file) => `- \`${file}\``).join("\n")}

The last build tried was ${last}: [what changed since](https://github.com/${process.env.GITHUB_REPOSITORY}/compare/app-store/${last}...${sha}).

Only a person holding both devices can do the try. If you're an agent, get it ready: read what changed, pick the checks in [docs/testing.md](https://github.com/${process.env.GITHUB_REPOSITORY}/blob/main/docs/testing.md) that it touches, then ask Ari, through the agent who talks with him. Once he's been asked, label this \`waiting\`.

1. On the phone that runs Drift, install build ${build} from TestFlight.
2. With an iPad beside it, do the "Two minutes" list in docs/testing.md, and the checks that the change touches. Write here what happened.
3. If it all worked, let the build go. Tag only the build that was tried, even if this issue names a newer one by then:
   \`git fetch origin && git tag app-store/${build} ${sha} && git push origin app-store/${build}\`
   It goes to App Review within the hour, or once the version already there is live.
4. If something failed, take \`waiting\` off and fix it. This issue then asks for the build with the fix.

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
    return "The newest build needs no try on a real iPad.";
  }
  const { title, body } = issueFor(waits);
  if (!open) {
    run("gh", "label", "create", LABEL, "--force", "--color", "fbca04", "--description", "A build waits for a try on a real iPad");
    return `Build ${waits.build} needs a try on a real iPad first: ${run("gh", "issue", "create", "--label", LABEL, "--title", title, "--body", body)}`;
  }
  // Ari may have been asked about the build before, so the new one is ready for an agent again.
  if (!stillAsks(open.title, waits.build)) run("gh", "issue", "edit", String(open.number), "--title", title, "--body", body, "--remove-label", "waiting");
  return `Build ${waits.build} waits for a try on a real iPad: #${open.number}`;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  if (!process.env.GITHUB_ACTIONS) { console.error("This runs in app-store.yml only."); process.exit(2); }
  const main = "origin/main";
  addRefusedTags(main);
  const said = tell(letThrough(main));
  console.log(said);
  if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, `${said}\n\n`);
}
