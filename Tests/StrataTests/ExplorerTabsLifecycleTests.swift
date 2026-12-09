import AppKit
import Testing
@testable import Strata
@testable import StrataModel

/// Tabs above the address bar for windows as they open: new native tabs, restored Workspaces, pane tabs, and the tab
/// bar AppKit restores at launch from the Show Tab Bar the layout saved.
@MainActor struct ExplorerTabsLifecycleTests {
    private func environment(_ windows: RecordingWindows) throws -> IndependentEnvironment {
        try IndependentEnvironment(windows: windows.boundary)
    }

    /// A window looks at its tab bar on the next turn of the run loop, after AppKit has put it in its group.
    private func nextTurn() async {
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    }

    private func startsInTheLayout(_ owner: BrowserWindowController) -> Bool {
        let row = owner.split.addressRow
        return owner.window?.toolbar?.isVisible == false && !row.isHidden && row.controls.contains { $0 === owner.pathBar }
    }

    private func ids(_ windows: [NSWindow?]) -> [ObjectIdentifier?] { windows.map { $0.map(ObjectIdentifier.init) } }

    @Test func newTabsAndRestoredWorkspacesStartInTheLayout() async throws {
        let tree = try TestTree("left/", "right/"), windows = RecordingWindows()
        let environment = try environment(windows)
        defer { withExtendedLifetime(tree) { windows.detach() } }
        environment.preferences.explorerTabs = true
        let owner = try windows.open(tree.url("left"), services: environment.services)
        let window = try #require(owner.window)
        await nextTurn()
        #expect(ids(windows.tabBarRequests) == ids([window]))
        owner.newWindowForTab(nil)
        try #require(windows.opened.count == 2)
        let tab = windows.opened[1]
        #expect(windows.boundary.tabs(window).contains { $0 === tab } && tab.services === environment.services)
        let saved = Workspace(name: "Work", tabs: [[tree.url("left").path], [tree.url("left").path, tree.url("right").path]])
        let restored = environment.services.workspaces.openWindows(WorkspacePlan(saved, exists: { _ in true }), name: saved.name)
        try #require(restored.count == 2)
        #expect(restored[1].isDualPane)
        let solo = Workspace(name: "Solo", tabs: [[tree.url("right").path]])
        let alone = environment.services.workspaces.openWindows(WorkspacePlan(solo, exists: { _ in true }), name: solo.name)
        try #require(alone.count == 1)
        let opened = [tab] + restored + alone
        for controller in opened { #expect(startsInTheLayout(controller)) }
        await nextTurn()
        // A tab joining a group whose bar shows asks for nothing; a new group of one asks exactly once.
        #expect(ids(windows.tabBarRequests) == ids([window, alone[0].window]))
        for controller in [owner] + opened {
            #expect(try windows.isTabBarVisible(#require(controller.window)) && startsInTheLayout(controller))
        }
        for controller in opened {
            for pane in controller.panes { await pane.browser.directoryReads.task?.value }
            #expect(startsInTheLayout(controller))
        }
        #expect(windows.tabBarRequests.count == 2)
        #expect(tree.snapshot() == ["left/", "right/"])
    }

    @Test func paneTabsOpenAsUpstreamWithTheirStripUnderTheRow() async throws {
        let tree = try TestTree("folder/"), windows = RecordingWindows()
        let environment = try environment(windows)
        defer { withExtendedLifetime(tree) { windows.detach() } }
        environment.preferences.explorerTabs = true
        environment.preferences.tabsInPanes = true
        let owner = try windows.open(tree.url("folder"), services: environment.services)
        owner.split.splitView.autosaveName = nil
        await owner.browser.directoryReads.task?.value
        let strip = owner.sides[0].container.strip
        #expect(strip.isHidden && owner.sides[0].tabs.count == 1)
        owner.newWindowForTab(nil)
        #expect(windows.opened.count == 1 && owner.sides[0].tabs.count == 2)
        #expect(!strip.isHidden && strip.items.count == 2)
        await nextTurn()
        owner.window?.contentView?.superview?.layoutSubtreeIfNeeded()
        let row = owner.split.addressRow.view
        let rowBottom = row.convert(row.bounds, to: nil).minY, stripTop = strip.convert(strip.bounds, to: nil).maxY
        #expect(startsInTheLayout(owner) && !row.isHidden && strip.frame.height > 0)
        #expect(stripTop > 0 && rowBottom >= stripTop - 0.5, "The pane strip sits under the address row")
    }

    /// At launch AppKit shows each window's bar from the Show Tab Bar the layout saved. With the option off, single
    /// tabs give that bar back; groups of two or more keep it until one tab is left.
    @Test func atLaunchWithTheOptionOffTheLayoutsSavedBarLeavesSingleTabs() async throws {
        let tree = try TestTree("a/", "b/", "c/"), windows = RecordingWindows()
        let environment = try environment(windows)
        defer { withExtendedLifetime(tree) { windows.detach() } }
        environment.preferences.tabBarShownByLayout = true
        windows.newWindowsShowTabBar = true
        let a = try windows.open(tree.url("a"), services: environment.services)
        let b = try windows.open(tree.url("b"), services: environment.services)
        let c = try windows.open(tree.url("c"), services: environment.services)
        let tab = try #require(windows.boundary.openTab(at: tree.url("a"), in: c))
        await nextTurn()
        let aw = try #require(a.window), bw = try #require(b.window), cw = try #require(c.window)
        #expect(Set(ids(windows.tabBarRequests)) == Set(ids([aw, bw])) && windows.tabBarRequests.count == 2)
        #expect(!windows.isTabBarVisible(aw) && !windows.isTabBarVisible(bw) && windows.isTabBarVisible(cw))
        #expect(!environment.preferences.tabBarShownByLayout)
        try #require(tab.window).close()
        await nextTurn()
        #expect(windows.tabBarRequests.count == 3 && windows.tabBarRequests.last === cw && !windows.isTabBarVisible(cw))
    }

    @Test func atLaunchWithTheOptionOnTheSavedBarStaysAndLeavesWhenItIsTurnedOff() async throws {
        let tree = try TestTree("folder/"), windows = RecordingWindows()
        let environment = try environment(windows)
        defer { withExtendedLifetime(tree) { windows.detach() } }
        environment.preferences.tabBarShownByLayout = true
        environment.preferences.explorerTabs = true
        windows.newWindowsShowTabBar = true
        let owner = try windows.open(tree.url("folder"), services: environment.services)
        let window = try #require(owner.window)
        await nextTurn()
        #expect(windows.tabBarRequests.isEmpty && windows.isTabBarVisible(window))
        environment.preferences.explorerTabs = false
        #expect(ids(windows.tabBarRequests) == ids([window]) && !windows.isTabBarVisible(window))
        #expect(!environment.preferences.tabBarShownByLayout)
    }

    @Test func atLaunchABarThePersonShowedStays() async throws {
        let tree = try TestTree("folder/"), windows = RecordingWindows()
        let environment = try environment(windows)
        defer { withExtendedLifetime(tree) { windows.detach() } }
        windows.newWindowsShowTabBar = true
        let owner = try windows.open(tree.url("folder"), services: environment.services)
        let window = try #require(owner.window)
        await nextTurn()
        environment.preferences.explorerTabs = true
        environment.preferences.explorerTabs = false
        #expect(windows.tabBarRequests.isEmpty && windows.isTabBarVisible(window))
        #expect(!environment.preferences.tabBarShownByLayout)
    }
}
