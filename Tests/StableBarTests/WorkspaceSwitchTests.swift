import Foundation
import Testing
@testable import StableBar

@Test @MainActor func aSwitchMovesTheHighlightBeforeAnyQueryAnswers() async throws {
    let fixture = try SwitchFixture()
    defer { fixture.close() }
    try fixture.setAnswer(focused: "2", visible: ["2", "3"])
    try fixture.receive(#"{"_event":"focused-workspace-changed","prevWorkspace":"1","workspace":"2"}"#)
    #expect(fixture.focused == ["2"])
    #expect(fixture.visible == ["2", "3"])
    // The window that had focus is on the workspace left behind.
    #expect(fixture.store.workspaces.flatMap(\.windows).map(\.isFocused) == [false])
    try await fixture.answerQueries(focused: "2", visible: ["2", "3"])
    #expect(fixture.focusChanges == ["2"])
    #expect(fixture.visibleChanges == [["2", "3"]])
}

@Test @MainActor func aRefreshFromBeforeASwitchDoesNotMoveTheHighlightBack() async throws {
    let fixture = try SwitchFixture()
    defer { fixture.close() }
    try fixture.receive(#"{"_event":"focus-changed","windowId":1,"workspace":"1"}"#)
    try await fixture.queriesStart()
    try fixture.receive(#"{"_event":"focused-workspace-changed","prevWorkspace":"1","workspace":"2"}"#)
    try await fixture.answerQueries(focused: "2", visible: ["2", "3"])
    #expect(fixture.focusChanges == ["2"])
    #expect(fixture.visibleChanges == [["2", "3"]])
}

@Test @MainActor func fastSwitchesNeverShowAnOlderWorkspaceAgain() async throws {
    let fixture = try SwitchFixture()
    defer { fixture.close() }
    try fixture.setAnswer(focused: "2", visible: ["2", "3"])
    try fixture.receive(#"{"_event":"focused-workspace-changed","prevWorkspace":"1","workspace":"2"}"#)
    try await fixture.queriesStart()
    try fixture.receive(#"{"_event":"focused-workspace-changed","prevWorkspace":"2","workspace":"4"}"#)
    try fixture.receive(#"{"_event":"focused-workspace-changed","prevWorkspace":"4","workspace":"1"}"#)
    try await fixture.answerQueries(focused: "1", visible: ["1", "4"])
    #expect(fixture.focusChanges == ["2", "4", "1"])
}

@Test @MainActor func aSwitchToAnotherDisplayKeepsTheWorkspaceVisibleOnTheFirst() async throws {
    let fixture = try SwitchFixture()
    defer { fixture.close() }
    try fixture.receive(#"{"_event":"focused-workspace-changed","prevWorkspace":"1","workspace":"4"}"#)
    #expect(fixture.focused == ["4"])
    #expect(fixture.visible == ["1", "4"])
    #expect(fixture.store.layout.focusedMonitor == 2)
}

@Test @MainActor func aSwitchToANewWorkspaceWaitsForTheRefreshThatListsIt() async throws {
    let fixture = try SwitchFixture()
    defer { fixture.close() }
    try fixture.receive(#"{"_event":"focus-changed","windowId":1,"workspace":"1"}"#)
    try await fixture.queriesStart()
    try fixture.receive(#"{"_event":"focused-workspace-changed","prevWorkspace":"1","workspace":"2"}"#)
    try fixture.receive(#"{"_event":"focused-workspace-changed","prevWorkspace":"2","workspace":"9"}"#)
    try await fixture.answerQueries(focused: "9", visible: ["9", "3"])
    #expect(fixture.focusChanges == ["2", "9"])
}

@Test @MainActor func aSwitchWithoutANameDoesNotMoveTheHighlightBack() async throws {
    let fixture = try SwitchFixture()
    defer { fixture.close() }
    try fixture.receive(#"{"_event":"focus-changed","windowId":1,"workspace":"1"}"#)
    try await fixture.queriesStart()
    try fixture.receive(#"{"_event":"focused-workspace-changed","prevWorkspace":"1","workspace":"2"}"#)
    try fixture.receive(#"{"_event":"focused-workspace-changed"}"#)
    try await fixture.answerQueries(focused: "4", visible: ["1", "4"])
    #expect(fixture.focusChanges == ["2", "4"])
}

@Test @MainActor func aWorkspaceSummonedToThisDisplayReportsTheDisplayItMovedTo() async throws {
    let fixture = try SwitchFixture()
    defer { fixture.close() }
    let after = (focused: "4", visible: Set(["4", "3"]), displays: ["4": 1])
    try fixture.setAnswer(focused: after.focused, visible: after.visible, displays: after.displays)
    try fixture.receive(#"{"_event":"focused-workspace-changed","prevWorkspace":"1","workspace":"4"}"#)
    try await fixture.answerQueries(focused: after.focused, visible: after.visible, displays: after.displays)
    #expect(fixture.focusChanges == ["4", "4"])
    #expect(fixture.store.layout.focusedMonitor == 1)
}

@Test @MainActor func aSwitchDuringTheRefreshAfterAFailedClickDoesNotReportAWindowThatIsGone() async throws {
    let fixture = try SwitchFixture()
    defer { fixture.close() }
    let window = try #require(fixture.store.workspaces.flatMap(\.windows).first)
    let click = fixture.store.focus(window)
    try await fixture.queriesStart()
    try fixture.setAnswer(focused: "9", visible: ["9", "3"], listsWindow: false)
    let clickQueries = fixture.startedQueries
    try fixture.receive(#"{"_event":"focused-workspace-changed","prevWorkspace":"1","workspace":"9"}"#)
    // The refresh the event requested would hide a false error, so it answers last.
    try await fixture.holdQueries(startedAfter: clickQueries)
    try fixture.release()
    await click?.value
    #expect(fixture.focused == ["9"])
    #expect(fixture.store.error == nil)
}

@Test(arguments: [
    #"{"_event":"focused-workspace-changed"}"#,
    #"{"_event":"focused-workspace-changed","prevWorkspace":"1","workspace":"9"}"#,
    #"{"_event":"focused-workspace-changed","prevWorkspace":"1","workspace":"1"}"#,
    #"{"_event":"focus-changed","windowId":2,"workspace":"2"}"#
]) @MainActor func eventsWithoutASwitchToAKnownWorkspaceOnlyRefresh(event: String) async throws {
    let fixture = try SwitchFixture()
    defer { fixture.close() }
    let before = fixture.store.workspaces
    try fixture.receive(event)
    #expect(fixture.store.workspaces == before)
    try await fixture.answerQueries(focused: "2", visible: ["2", "3"])
    #expect(fixture.focusChanges == ["2"])
}

@Test @MainActor func aConnectionForModesAloneIgnoresSwitches() throws {
    let fixture = try SwitchFixture()
    defer { fixture.close() }
    fixture.store.configure(source: .aerospace, workspaces: false, mode: true)
    try fixture.receive(#"{"_event":"focused-workspace-changed","prevWorkspace":"1","workspace":"2"}"#)
    #expect(fixture.focused == ["1"])
    #expect(fixture.focusChanges.isEmpty)
}

/// Workspaces 1 and 2 on one display, 3 and 4 on another, from an AeroSpace whose queries read their answer when
/// they start and hold it until `answerQueries`.
@MainActor private final class SwitchFixture {
    let store = WorkspaceStore()
    private(set) var focusChanges: [String] = []
    private(set) var visibleChanges: [Set<String>] = []
    private let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    var focused: [String] { store.workspaces.filter(\.isFocused).map(\.name) }
    var visible: Set<String> { Set(store.workspaces.filter(\.isVisible).map(\.name)) }

    init() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let executable = directory.appending(path: "aerospace")
        try Data("""
        #!/bin/sh
        cd '\(directory.path)' || exit 1
        case "$1 $2" in
            "list-workspaces --all") answer=$(cat spaces.json) ;;
            "list-windows --all") answer=$(cat windows.json) ;;
            "list-windows --focused") answer='[{"window-id":1}]' ;;
            "focus "*) echo 'Window no longer exists' >&2; exit 1 ;;
            *) exec /bin/sleep 5 ;;
        esac
        : > "started.$$"
        while [ ! -e answering ] || [ -e "held.$$" ]; do
            [ -e '\(executable.path)' ] || exit 1
            /bin/sleep 0.02
        done
        printf '%s' "$answer"
        """.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        try setAnswer(focused: "1", visible: ["1", "3"])
        store.executablePath = { executable.path }
        store.workspaces = try workspaceSnapshot(workspaces: Data(contentsOf: directory.appending(path: "spaces.json")),
                                                 windows: Data(contentsOf: directory.appending(path: "windows.json")), focusedWindow: 1)
        store.onWorkspaceChange = { [weak self] in self?.focusChanges += self?.focused ?? [] }
        store.onVisibleWorkspacesChange = { [weak self] in self?.visibleChanges.append(Set($0.filter(\.isVisible).map(\.name))) }
    }

    func receive(_ line: String) throws {
        store.receive(try JSONDecoder().decode(AeroSpaceEvent.self, from: Data(line.utf8)))
    }

    func setAnswer(focused: String, visible: Set<String>, displays: [String: Int] = [:], title: String = "Before",
                   listsWindow: Bool = true) throws {
        let names = Set(["1", "2", "3", "4", focused]).sorted()
        try JSONSerialization.data(withJSONObject: names.map {
            ["workspace": $0, "workspace-is-focused": $0 == focused, "workspace-is-visible": visible.contains($0),
             "monitor-appkit-nsscreen-screens-id": displays[$0] ?? (["3", "4"].contains($0) ? 2 : 1)] as [String: Any]
        }).write(to: directory.appending(path: "spaces.json"), options: .atomic)
        try JSONSerialization.data(withJSONObject: !listsWindow ? [] : [
            ["workspace": "1", "app-name": "Finder", "app-bundle-id": "com.apple.finder", "window-id": 1, "window-title": title] as [String: Any]
        ]).write(to: directory.appending(path: "windows.json"), options: .atomic)
    }

    /// Waits until the three queries of a refresh have read their answer.
    func queriesStart() async throws {
        try await awaitCondition { startedQueries.count == 3 }
    }

    /// The process IDs of the queries so far.
    var startedQueries: Set<String> {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return Set(files.filter { $0.hasPrefix("started.") }.map { String($0.dropFirst("started.".count)) })
    }

    /// Keeps the three queries of the next refresh from answering, even after `release`.
    func holdQueries(startedAfter earlier: Set<String>) async throws {
        try await awaitCondition { startedQueries.subtracting(earlier).count == 3 }
        for query in startedQueries.subtracting(earlier) { try Data().write(to: directory.appending(path: "held.\(query)")) }
    }

    /// Lets the queries answer.
    func release() throws {
        try Data().write(to: directory.appending(path: "answering"))
    }

    /// Lets the queries answer, later ones with this state, and waits until the store shows it.
    func answerQueries(focused: String, visible: Set<String>, displays: [String: Int] = [:]) async throws {
        try await queriesStart()
        try setAnswer(focused: focused, visible: visible, displays: displays, title: "After")
        try release()
        // A refresh that began before this state needs another to follow it.
        try receive(#"{"_event":"focus-changed"}"#)
        try await awaitCondition { startedQueries.count > 3 }
        try await awaitCondition { store.workspaces.flatMap(\.windows).contains { $0.title == "After" } }
        #expect(self.focused == [focused])
        #expect(self.visible == visible)
    }

    func close() {
        store.stop()
        try? FileManager.default.removeItem(at: directory)
    }
}
