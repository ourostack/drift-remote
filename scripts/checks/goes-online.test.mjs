import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { drifts, kits, pinned } from "./goes-online.mjs";

const IDEAS = "DriftRemote/Model/DriftIdeas.swift", HELP = "DriftRemote/UI/HelpView.swift";
const files = { [IDEAS]: readFileSync(IDEAS, "utf8"), [HELP]: readFileSync(HELP, "utf8"), "DriftRemote/App.swift": "@main struct A {}\n" };
const same = (path, from, to) => {
  const text = files[path].replace(from, to);
  assert.notEqual(text, files[path], `${from} is in ${path}`);
  return JSON.stringify(drifts(files)) === JSON.stringify(drifts({ ...files, [path]: text }));
};

test("sending more, or sooner, needs a read", () => {
  assert.equal(same(IDEAS, "        store.find = nil\n", ""), false);
  assert.equal(same(IDEAS, 'board = "drift"', 'board = "other"'), false);
  assert.equal(same(HELP, ", Ideas.driftMayHaveNews", ""), false);
  assert.equal(same(HELP, "ideasShown = false", "ideasShown = true"), false, "the page open from the start");
  assert.equal(same(HELP, "        .task(id: scenePhase)", "        .onAppear { ideasShown = true }\n        .task(id: scenePhase)"), false, "the page opening itself");
  assert.equal(same("DriftRemote/App.swift", "{}", "{\ninit() { Task { await Ideas.drift.refresh() } }\n}"), false);
});

test("a question, a comment, the pretend board and the rest of Drift don't", () => {
  assert.equal(same(IDEAS, "which button do you keep reaching for?", "what's missing?"), true);
  assert.equal(same(IDEAS, "// For made-up ideas", "// For ideas"), true);
  assert.equal(same(IDEAS, "PretendIdeas {\n    private var page", "PretendIdeas {\n    private var pages"), true);
  assert.equal(same(HELP, "import SwiftUI", "import SwiftUI\nimport UIKit"), true);
});

test("a kit that sends something new needs a read, and one with a new look doesn't", () => {
  const kit = { "Sources/OuroIdeasService/IdeasService.swift": "let a = 1\n", "Sources/OuroIdeas/IdeasRow.swift": "Text(words)\n    .padding(4)\n" };
  const changed = (path, text) => JSON.stringify(kits(kit)) !== JSON.stringify(kits({ ...kit, [path]: text }));
  assert.equal(changed("Sources/OuroIdeasService/IdeasService.swift", "let a = 2\n"), true);
  assert.equal(changed("Sources/OuroIdeas/IdeasRow.swift", "Text(words)\n    .padding(4)\n    .task { await ideas.refresh() }\n"), true);
  assert.equal(changed("Sources/OuroIdeas/IdeasRow.swift", "Text(words)\n    .padding(8)\n"), false);

  const writer = "Sources/OuroIdeas/IdeasWriter.swift", lines = 'ideas.photo = data.flatMap { IdeasPictures.plain($0) }\ntry? await Task.sleep(for: .milliseconds(400))\nLabel("Add a picture", systemImage: "photo")\n';
  kit[writer] = lines;
  assert.equal(changed(writer, lines.replace("IdeasPictures.plain($0)", "$0")), true, "a picture that keeps where it was taken");
  assert.equal(changed(writer, lines.replace("400", "0")), true, "sooner");
  assert.equal(changed(writer, lines.replace("Add a picture", "Add a photo")), false);
});

test("it reads the version project.yml pins", () => assert.match(pinned(readFileSync("project.yml", "utf8")), /^\d+\.\d+\.\d+$/));
