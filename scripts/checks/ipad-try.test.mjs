import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import test from "node:test";
import { letThrough, stillAsks } from "./ipad-try.mjs";

const project = (version, kit, extra = "") => `# ${version}\nMARKETING_VERSION: "${version}"\nexactVersion: ${kit}\n${extra}`;
const FIRST = {
  "project.yml": project("1.2", "1.21.1"), "DriftRemote/Bluetooth/Link.swift": "a", "DriftRemote/UI/TypeBar.swift": "a", "DriftRemote/Resources/Info.plist": "a",
  "DriftRemote/UI/HelpView.swift": 'Text("Help")\n  Button { coordinator.perform(.key(.showKeyboard)) }\n',
};

/** A repository whose build 1 was tried, and what each change after it makes of the builds that follow. */
function app(...changes) {
  const root = mkdtempSync(join(tmpdir(), "drift-try-"));
  const git = (...args) => execFileSync("git", ["-C", root, "-c", "user.name=t", "-c", "user.email=t@example.com", ...args], { encoding: "utf8" }).trim();
  git("init", "-q", "-b", "main");
  [FIRST, ...changes].forEach((files, index) => {
    for (const [path, text] of Object.entries(files)) { mkdirSync(dirname(join(root, path)), { recursive: true }); writeFileSync(join(root, path), text); }
    git("add", "-A"); git("commit", "-qm", "x"); git("tag", `testflight/${index + 1}`);
    if (index === 0) git("tag", "app-store/1");
  });
  return { root, git, sent: () => git("tag", "--list", "app-store/*").split("\n") };
}

test("a new Ouro UI, a version bump, words, pictures and the look go by themselves", () => {
  const { root, sent } = app(
    { "project.yml": project("1.3", "1.25.0") },
    { "DriftRemote/UI/HelpView.swift": 'Text("More help")\n    Button { coordinator.perform(.key(.showKeyboard)) }\n', "DriftRemote/UI/RemoteLayout.swift": "b", "DriftRemote/Resources/Assets.xcassets/A.json": "a", "README.md": "r" },
  );
  assert.equal(letThrough("main", root), undefined);
  assert.deepEqual(sent(), ["app-store/1", "app-store/2", "app-store/3"]);
});

test("anything that can change the connection or what is sent needs a try, and so does a file nobody has sorted", () => {
  for (const change of [
    { "DriftRemote/Bluetooth/Link.swift": "b" }, { "DriftRemote/UI/TypeBar.swift": "b" }, { "DriftRemote/Resources/Info.plist": "b" }, { "DriftRemote/UI/New.swift": "b" }, { "DriftRemote/UI/RemoteControls.swift": "b" },
    { "DriftRemote/UI/HelpView.swift": 'Text("Help")\n  Button { coordinator.perform(.key(.home)) }\n' }, { "project.yml": project("1.2", "1.21.1", "SWIFT_VERSION: 7\n") },
  ]) {
    const { root, sent } = app(change);
    const waits = letThrough("main", root);
    assert.deepEqual([waits?.build, waits?.files], [2, Object.keys(change)]);
    assert.deepEqual(sent(), ["app-store/1"]);
  }
});

test("a build is held to the last one tried, not to one that was let through or is waiting", () => {
  const { root, git, sent } = app({ "project.yml": project("1.2", "1.22.0") }, { "DriftRemote/Bluetooth/Link.swift": "b" }, { "project.yml": project("1.2", "1.23.0") });
  const { build, files, last } = letThrough("main", root);
  assert.deepEqual([build, files, last], [4, ["DriftRemote/Bluetooth/Link.swift"], 1]);
  assert.deepEqual(sent(), ["app-store/1", "app-store/2"]);
  const title = (number) => `Try build ${number} on a real iPad`;
  assert.deepEqual([stillAsks(title(3), 4, root), stillAsks(title(2), 4, root)], [true, false]);
  git("tag", "-d", "app-store/2"); git("tag", "app-store/3", "testflight/3");
  assert.equal(letThrough("main", root), undefined);
  assert.deepEqual(sent(), ["app-store/1", "app-store/3", "app-store/4"]);
});
