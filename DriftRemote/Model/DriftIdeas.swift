import Foundation
import OuroIdeas
import OuroIdeasService

/// "Got an idea?": the only part of Drift that goes online, and only once someone opens it. The screens and the calls
/// are Ouro UI's. Nothing here knows about the remote.
extension Ideas {
    /// One for the whole app, so what someone is writing is still there after Help closes or a Duo folds.
    static let drift = Ideas(
        words: IdeasWords(
            app: "Drift",
            questions: ["what do you still get out of bed for?", "which button do you keep reaching for?", "what's hard to do in the dark?",
                        "what does your iPad do that Drift can't?", "what bugs you every single time?"],
            readBy: ["Cloudflare"]),
        store: driftStore)

    #if DEBUG
    // For made-up ideas, so nobody meets a test on the real board.
    private static let board = "rehearsal"
    #else
    private static let board = "drift"
    #endif

    private static var driftStore: IdeasStore {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-drift-fixture") { return PretendIdeas().store }
        #endif
        var store = IdeasStore.service(board: board)
        // It would look up what somebody is still writing. Nothing they write leaves the phone before they press Send.
        store.find = nil
        return store
    }

    /// Whether this phone has used the board before. Until it has, there's no news to look for, so opening Help sends nothing.
    static var driftMayHaveNews: Bool { (try? IdeasPhoneID.file(for: board).read()).flatMap { $0 } != nil }
}

#if DEBUG
/// A made-up board on this phone, for tests and pictures. An idea someone sends has its answer the next time it's looked at.
private actor PretendIdeas {
    private var page = IdeasPage(others: [
        IdeasOther(id: "skip", words: "a button that skips the intro", place: .building),
        IdeasOther(id: "sleep", words: "turn the iPad off by itself once I'm asleep", line: "You'd pick how long it waits."),
    ], readBy: ["Cloudflare"])

    nonisolated var store: IdeasStore {
        IdeasStore(load: { await self.load() }, send: { await self.send($0) }, yes: { try await self.change($0) { IdeasMine(id: $0.id, words: $0.words, state: .yes, line: $0.line) } },
                   changeWords: { id, words in try await self.change(id) { IdeasMine(id: $0.id, words: words) } }, takeDown: { await self.takeDown($0) },
                   takeAllBack: { await self.takeAllBack() }, want: { try await self.want($0, $1) }, report: { await self.report($0) },
                   saw: { await self.saw($0) }, picture: { _ in throw URLError(.fileDoesNotExist) })
    }

    private func load() -> IdeasPage {
        let now = page
        page.yours = page.yours.map {
            $0.state == .sent ? IdeasMine(id: $0.id, words: $0.words, state: .asked, line: "You'd find it beside Play/Pause.", unseen: true) : $0
        }
        return now
    }

    private func send(_ draft: IdeasDraft) -> IdeasMine {
        if let mine = page.yours.first(where: { $0.id == draft.id }) { return mine }
        let mine = IdeasMine(id: draft.id, words: draft.words)
        page.yours.insert(mine, at: 0)
        return mine
    }

    private func change(_ id: String, _ new: @Sendable (IdeasMine) -> IdeasMine) throws -> IdeasMine {
        guard let index = page.yours.firstIndex(where: { $0.id == id }) else { throw IdeasRefusal("That idea isn't here any more.") }
        page.yours[index] = new(page.yours[index])
        return page.yours[index]
    }

    private func takeDown(_ id: String) { page.yours.removeAll { $0.id == id } }
    private func report(_ id: String) { page.others.removeAll { $0.id == id } }

    private func takeAllBack() {
        page.yours = []
        page.others = page.others.map { Self.wanting($0, false) }
    }

    private func want(_ id: String, _ wanted: Bool) throws -> IdeasOther {
        guard let index = page.others.firstIndex(where: { $0.id == id }) else { throw IdeasRefusal("That idea isn't here any more.") }
        page.others[index] = Self.wanting(page.others[index], wanted)
        return page.others[index]
    }

    private static func wanting(_ other: IdeasOther, _ wanted: Bool) -> IdeasOther {
        IdeasOther(id: other.id, words: other.words, place: other.place, line: other.line, wanted: wanted, count: wanted ? 2 : nil, canReport: other.canReport)
    }

    private func saw(_ ideas: [IdeasSeen]) {
        for index in page.yours.indices where ideas.contains(where: { $0.id == page.yours[index].id }) { page.yours[index].unseen = false }
    }
}
#endif
