import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import test from "node:test";
import { issueFor, letThrough, matters, stillAsks } from "./ipad-try.mjs";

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

const TYPE = `struct TypeBar {
  let coordinator: RemoteCoordinator
  Button("Done", action: coordinator.endTyping)
  view.type = { [weak coordinator] in coordinator?.type($0) }
  view.moved = { value in withAnimation(.easeOut(duration: 0.25)) { top = value } }
}
`;
const REMOTE = `let covered = keyboardTop
.background(TouchWatcher { coordinator.touched() })
if coordinator.isDark { NightCover(coordinator: coordinator) }
if coordinator.typing != nil {
TypeBar(coordinator: coordinator)
}
Trackpad(coordinator: coordinator).transition(.identity)
`;
const PROJECT = `packages:
  OuroUIApple:
    exactVersion: 1.21.1
targets:
  DriftRemote:
    dependencies:
      - product: OuroHX
  DriftRemoteUITests:
    dependencies:
      - product: OuroFeel
schemes:
  archive: Release
`;
const LINK = `func start() {
  #if DEBUG
  radio = .fixture
  #else
  radio = .bluetooth
  #endif
  radio.open()
}
`;
const SESSION = `    func detail(for target: TargetKind) -> String {
        switch kind {
        case .looking: "Wake it up."
        case .connected: "Slide to move."
        }
    }

    static func key(_ name: String) -> String {
        switch name {
        case "home": "consumer"
        }
    }
`;
const LAID_OUT = { "DriftRemote/App/Link.swift": LINK, "DriftRemote/Model/RemoteSession.swift": SESSION, "DriftRemote/UI/TypeBar.swift": TYPE, "DriftRemote/UI/RemoteView.swift": REMOTE, "project.yml": PROJECT };

/** Whether one change to an app with a real Type bar, remote and project holds the build. */
function holds(file, from, to) {
  assert.ok(LAID_OUT[file].includes(from), from);
  return matters(file, LAID_OUT[file], LAID_OUT[file].replace(from, () => to));
}

test("making room for the keyboard, naming an animation, what Drift says and what only tests use go by themselves", () => {
  const [link, session, type, remote, project] = Object.keys(LAID_OUT);
  assert.equal(matters(type, TYPE, TYPE.replace("  Button", "  // How it makes room.\n\n  static let motion = Animation.easeOut(duration: 0.25)\n  Button").replace(".easeOut(duration: 0.25)) {", "TypeBar.motion) {")), false);
  for (const change of [
    [remote, "= keyboardTop", "= coordinator.typing == nil ? 0 : keyboardTop"],
    [remote, "TypeBar(coordinator: coordinator)", "TypeBar(coordinator: coordinator).transition(.identity)\n.animation(TypeBar.motion, value: coordinator.typing == nil)\n.frame(maxWidth: .infinity)"],
    [link, "radio = .fixture", "radio = .fixture\n  listen()"],
    [link, "func start", "#if DEBUG\nimport notify\n#endif\nfunc start"],
    [session, '"Wake it up."', '"It connects when your \\(target.label) is awake."'],
    [project, "      - product: OuroFeel", "      # Films a movement.\n      - product: OuroFeel\n      - product: OuroFeelRecorderInjectable"],
    [project, "      - product: OuroHX\n", "      - product: OuroHX\n      - package: OuroUIApple\n        product: OuroIdeas\n      - package: OuroUIApple\n        product: OuroIdeasService\n"],
  ]) assert.equal(holds(...change), false, change[2]);
  const ideas = 'extension Ideas {\n  static let words = ["what does your iPad do?"]\n}\n';
  assert.equal(matters("DriftRemote/Model/DriftIdeas.swift", "", ideas), false);
  assert.equal(matters("DriftRemote/Model/DriftIdeas.swift", ideas, ideas.replace("do?", "miss?")), false);
  assert.equal(matters("DriftRemote/Model/DriftIdeas.swift", ideas, `${ideas}extension RemoteCoordinator { func home() { perform(.key(.home)) } }\n`), true);
});

test("a change to what is sent still needs a try when it comes with one that doesn't", () => {
  const [link, session, type, remote, project] = Object.keys(LAID_OUT);
  for (const change of [
    [type, "coordinator?.type($0)", "coordinator?.type($0.lowercased())"],
    [type, "{ top = value }", "{ top = value; coordinator.endTyping() }"],
    [type, "  Button", "  if coordinator.typing == nil { return }\n  Button"],
    // Some of what is sent waits for an animation to end, a clock is one too, and a view that fades stays pressed.
    [type, "duration: 0.25", "duration: 3"],
    [type, "  view.moved = { value in withAnimation(.easeOut(duration: 0.25))", "  static let motion = Animation.easeOut(duration: 0.25)\n  view.moved = { value in withAnimation(DriftStyle.motion)"],
    [type, "  view.moved", "  TimelineView(.animation(minimumInterval: 0.15)) { _ in Volume() }\n  view.moved"],
    [type, "coordinator.endTyping)", "coordinator.endTyping).transition(.opacity)"],
    [type, "coordinator.endTyping)", "coordinator.endTyping)\n  .animation(.easeOut(duration: 2), value: top)"],
    [remote, "TypeBar(coordinator: coordinator)", "TypeBar(coordinator: coordinator).transition(.opacity)"],
    [remote, "Trackpad(coordinator: coordinator).transition(.identity)", "Trackpad(coordinator: coordinator)"],
    [remote, "if coordinator.typing != nil {", "if coordinator.typing == nil {"],
    [remote, "if coordinator.typing != nil {", "if coordinator.session.isConnected {"],
    [remote, "let covered", ".disabled(coordinator.session.isConnected)\nlet covered"],
    [remote, "let covered", ".animation(TypeBar.motion, value: coordinator.typing == nil)\nlet covered"],
    [remote, "let covered", ".id(coordinator.typing == nil)\nlet covered"],
    [remote, "let covered", ".animation(.easeOut(duration: 3), value: coordinator.typing == nil)\nlet covered"],
    [remote, "coordinator.touched()", "coordinator.typing == nil ? coordinator.touched() : ()"],
    [remote, "if coordinator.isDark {", "if !coordinator.isDark {"],
    [remote, "let covered", "coordinator.typing = nil\nlet covered"],
    [link, "radio = .bluetooth", "radio = .fixture"],
    [link, "  radio.open()", "  #if !DEBUG\n  radio.reset()\n  #endif\n  radio.open()"],
    [link, "  #if DEBUG\n", "  #if DEBUG\n  #if os(iOS)\n  #endif\n"],
    [link, "  #if DEBUG\n", "  #if targetEnvironment(simulator)\n"],
    [session, "case .looking:", "case .looking, .connected:"],
    [session, '"Wake it up."', '"\\(send())"'],
    [session, '"consumer"', '"keyboard"'],
    [project, "      - product: OuroHX", "      - product: OuroHX\n      - product: OuroReins"],
    [project, "      - product: OuroHX\n", "      - product: OuroHX\n      - package: OuroUIApple\n        product: OuroIdeasEverywhere\n"],
    [project, "archive: Release", "archive: Debug"],
  ]) assert.equal(holds(...change), true, change[2]);
});

test("the issue asks for proof, and for nobody to try the build", () => {
  const { title, body } = issueFor({ build: 18, files: ["DriftRemote/Model/KeyStroke.swift"], last: 17, sha: "abc" });
  assert.doesNotMatch(title, /\btry\b/i);
  assert.match(body, /Don't end it by asking a person to try the build/);
  assert.match(body, /KeyStroke\.swift/);
});

test("a build is held to the last one tried, not to one that was let through or is waiting", () => {
  const { root, git, sent } = app({ "project.yml": project("1.2", "1.22.0") }, { "DriftRemote/Bluetooth/Link.swift": "b" }, { "project.yml": project("1.2", "1.23.0") });
  const { build, files, last } = letThrough("main", root);
  assert.deepEqual([build, files, last], [4, ["DriftRemote/Bluetooth/Link.swift"], 1]);
  assert.deepEqual(sent(), ["app-store/1", "app-store/2"]);
  const title = (number) => issueFor({ build: number, files, last, sha: "abc" }).title;
  assert.deepEqual([stillAsks(title(3), 4, root), stillAsks(title(2), 4, root), stillAsks("Try build 3 on a real iPad", 4, root)], [true, false, true]);
  git("tag", "-d", "app-store/2"); git("tag", "app-store/3", "testflight/3");
  assert.equal(letThrough("main", root), undefined);
  assert.deepEqual(sent(), ["app-store/1", "app-store/3", "app-store/4"]);
});
