import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import test from "node:test";
import { asked, failures, key } from "./needed.mjs";

const root = mkdtempSync(join(tmpdir(), "drift-checks-"));
const git = (...args) => execFileSync("git", ["-C", root, "-c", "user.name=t", "-c", "user.email=t@example.com", ...args]);
function commit(files) {
  for (const [path, text] of Object.entries(files)) { mkdirSync(dirname(join(root, path)), { recursive: true }); writeFileSync(join(root, path), text); }
  git("add", "-A"); git("commit", "-qm", "x");
  return Object.fromEntries(["tests", "phones", "duo"].map((check) => [check, key(check, "runner 1", root)]));
}
const project = (version, kit) => `settings:\n    MARKETING_VERSION: "${version}"\n    CURRENT_PROJECT_VERSION: "1"\n    exactVersion: ${kit}\n`;
git("init", "-q");
const first = commit({ "project.yml": project("1.0", "1.18.0"), "DriftRemote/UI/A.swift": "a", "DriftRemote/Model/M.swift": "m", "DriftRemoteTests/RemoteLayoutTests.swift": "l", "README.md": "r" });

test("words, workflows elsewhere and a version bump don't ask for the same app to be tested again", () => {
  assert.deepEqual(commit({ "README.md": "r2", ".github/workflows/release.yml": "x", "project.yml": project("1.1", "1.18.0") }), first);
});
test("a change to a screen, to what is behind it, or to the library is a new app for every check", () => {
  let before = first;
  for (const change of [{ "DriftRemote/UI/A.swift": "a2" }, { "DriftRemote/Model/M.swift": "m2" }, { "project.yml": project("1.1", "1.19.0") }]) {
    const after = commit(change);
    for (const check of Object.keys(first)) assert.notEqual(after[check], before[check], `${check} after ${Object.keys(change)}`);
    before = after;
  }
  assert.notEqual(key("tests", "runner 2", root), before.tests);
});
test("a check's own test changes that check", () => {
  const before = commit({ "README.md": "r3" });
  const after = commit({ "DriftRemoteTests/RemoteLayoutTests.swift": "l2" });
  assert.notEqual(after.duo, before.duo); assert.notEqual(after.tests, before.tests); assert.equal(after.phones, before.phones);
});
test("a layout change asks for the phones, the Duo and the pictures; a workflow or words ask for none", () => {
  for (const check of ["phones", "duo", "scenes"]) {
    assert.ok(asked(check, ["DriftRemote/UI/RemoteLayout.swift"]), check);
    assert.ok(!asked(check, ["README.md", ".github/workflows/ci.yml", "DriftRemote/UIElsewhere.swift"]), check);
  }
});
test("only a pass, or a check nobody asked for, counts", () => {
  const all = { phones: "true", duo: "true", scenes: "false" };
  assert.deepEqual(failures(all, { phones: "success", duo: "success", scenes: "skipped" }), []);
  assert.deepEqual(failures(all, { phones: "failure", duo: "skipped", scenes: "skipped" }), ["phones", "duo"]);
  assert.deepEqual(failures(all, { phones: "cancelled", duo: "success", scenes: "skipped" }), ["phones"]);
  assert.deepEqual(failures({ phones: "", duo: "", scenes: "" }, { phones: "skipped", duo: "skipped", scenes: "skipped" }), ["phones", "duo", "scenes"]);
});
