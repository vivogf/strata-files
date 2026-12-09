import AppKit
import Testing
@testable import Strata

/// Tabs above the address bar and AppKit's native tab bar, full screen and Customize Toolbar. The window boundary
/// records each tab bar request, so AppKit's app-wide Show Tab Bar default is never written.
@MainActor struct ExplorerTabBarTests {
    private func environment(_ windows: RecordingWindows) throws -> IndependentEnvironment {
        try IndependentEnvironment(windows: windows.boundary)
    }

    @Test func theLayoutShowsTheTabBarAndHidesOnlyTheOneItShowed() async throws {
        let tree = try TestTree("folder/"), windows = RecordingWindows()
        let environment = try environment(windows)
        defer { withExtendedLifetime(tree) { windows.detach() } }
        let owner = try windows.open(tree.url("folder"), services: environment.services)
        let window = try #require(owner.window)
        #expect(windows.tabBarRequests.isEmpty)
        for cycle in 1...2 {
            environment.preferences.explorerTabs = true
            #expect(windows.tabBarRequests.count == 2 * cycle - 1 && windows.isTabBarVisible(window), "\(cycle)")
            #expect(environment.preferences.tabBarShownByLayout, "\(cycle)")
            environment.preferences.explorerTabs = false
            #expect(windows.tabBarRequests.count == 2 * cycle && !windows.isTabBarVisible(window), "\(cycle)")
            #expect(!environment.preferences.tabBarShownByLayout, "\(cycle)")
        }
        #expect(windows.tabBarRequests.allSatisfy { $0 === window })
        // A tab bar the person showed is already there with the layout on, and stays after it.
        windows.showTabBar(window)
        environment.preferences.explorerTabs = true
        environment.preferences.explorerTabs = false
        #expect(windows.tabBarRequests.count == 4 && windows.isTabBarVisible(window))
        #expect(!environment.preferences.tabBarShownByLayout)
        #expect(!window.isVisible)
    }

    @Test func eachSeparateWindowHidesTheBarTheLayoutShowedInIt() async throws {
        let tree = try TestTree("a/", "b/"), windows = RecordingWindows()
        let environment = try environment(windows)
        defer { withExtendedLifetime(tree) { windows.detach() } }
        let first = try windows.open(tree.url("a"), services: environment.services)
        let second = try windows.open(tree.url("b"), services: environment.services)
        let a = try #require(first.window), b = try #require(second.window)
        environment.preferences.explorerTabs = true
        #expect(windows.isTabBarVisible(a) && windows.isTabBarVisible(b) && windows.tabBarRequests.count == 2)
        environment.preferences.explorerTabs = false
        #expect(!windows.isTabBarVisible(a) && !windows.isTabBarVisible(b) && windows.tabBarRequests.count == 4)
        #expect(!environment.preferences.tabBarShownByLayout)
    }

    @Test func turningItOffWithTwoTabsKeepsTheBarUntilOneTabIsLeft() async throws {
        let tree = try TestTree("folder/", "tab/"), windows = RecordingWindows()
        let environment = try environment(windows)
        defer { withExtendedLifetime(tree) { windows.detach() } }
        environment.preferences.explorerTabs = true
        let owner = try windows.open(tree.url("folder"), services: environment.services)
        let window = try #require(owner.window)
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        let tab = try #require(windows.boundary.openTab(at: tree.url("tab"), in: owner))
        let tabWindow = try #require(tab.window)
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        let asked = windows.tabBarRequests.count
        #expect(asked == 1 && windows.tabBarRequests.first === window && windows.isTabBarVisible(window))
        environment.preferences.explorerTabs = false
        #expect(windows.tabBarRequests.count == asked && windows.isTabBarVisible(window))
        #expect(environment.preferences.tabBarShownByLayout)
        tabWindow.close()
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        #expect(windows.tabBarRequests.count == asked + 1 && windows.tabBarRequests.last === window)
        #expect(!windows.isTabBarVisible(window) && !environment.preferences.tabBarShownByLayout)
    }

    private func nextTurn() async {
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    }

    /// AppKit makes a tab moved to a new window key; the window it left is never told.
    private func moveToNewWindow(_ tab: BrowserWindowController, _ windows: RecordingWindows) async throws {
        let window = try #require(tab.window)
        windows.moveTabToNewWindow(tab)
        window.delegate?.windowDidBecomeKey?(Notification(name: NSWindow.didBecomeKeyNotification, object: window))
        await nextTurn()
    }

    private func twoTabs(_ tree: TestTree, _ windows: RecordingWindows, _ environment: IndependentEnvironment) async throws
        -> (BrowserWindowController, BrowserWindowController) {
        let owner = try windows.open(tree.url("folder"), services: environment.services)
        await nextTurn()
        let tab = try #require(windows.boundary.openTab(at: tree.url("tab"), in: owner))
        await nextTurn()
        return (owner, tab)
    }

    @Test func aTabMovedToANewWindowLeavesBothWindowsWithTheTabBar() async throws {
        let tree = try TestTree("folder/", "tab/"), windows = RecordingWindows()
        let environment = try environment(windows)
        defer { withExtendedLifetime(tree) { windows.detach() } }
        let (owner, tab) = try await twoTabs(tree, windows, environment)
        let a = try #require(owner.window), b = try #require(tab.window)
        environment.preferences.explorerTabs = true
        #expect(windows.tabBarRequests.isEmpty && windows.isTabBarVisible(a))
        try await moveToNewWindow(tab, windows)
        #expect(windows.isTabBarVisible(a) && windows.isTabBarVisible(b))
        #expect(windows.tabBarRequests.count == 2 && windows.tabBarRequests.contains { $0 === a } && windows.tabBarRequests.contains { $0 === b })
        #expect(environment.preferences.tabBarShownByLayout)
        windows.mergeAllWindows()
        b.delegate?.windowDidBecomeMain?(Notification(name: NSWindow.didBecomeMainNotification, object: b))
        await nextTurn()
        #expect(windows.tabBarRequests.count == 2 && windows.isTabBarVisible(a))
    }

    @Test func aTabMovedOutGivesBackTheBarTheLayoutShowed() async throws {
        let tree = try TestTree("folder/", "tab/"), windows = RecordingWindows()
        let environment = try environment(windows)
        defer { withExtendedLifetime(tree) { windows.detach() } }
        environment.preferences.explorerTabs = true
        let (owner, tab) = try await twoTabs(tree, windows, environment)
        let a = try #require(owner.window), b = try #require(tab.window)
        #expect(windows.tabBarRequests.count == 1 && windows.tabBarRequests.first === a)
        environment.preferences.explorerTabs = false
        #expect(windows.tabBarRequests.count == 1 && windows.isTabBarVisible(a))
        try await moveToNewWindow(tab, windows)
        #expect(windows.tabBarRequests.count == 2 && windows.tabBarRequests.last === a)
        #expect(!windows.isTabBarVisible(a) && !windows.isTabBarVisible(b))
        #expect(!environment.preferences.tabBarShownByLayout)
    }

    @Test func aTabMovedOutKeepsTheBarThePersonShowed() async throws {
        let tree = try TestTree("folder/", "tab/"), windows = RecordingWindows()
        let environment = try environment(windows)
        defer { withExtendedLifetime(tree) { windows.detach() } }
        let (owner, tab) = try await twoTabs(tree, windows, environment)
        let a = try #require(owner.window)
        windows.showTabBar(a)
        try await moveToNewWindow(tab, windows)
        #expect(windows.tabBarRequests.isEmpty && windows.isTabBarVisible(a))
    }

    /// Option on, the person hides the layout's bar, turns the option off and shows the bar again: the layout never
    /// takes that bar for its own.
    @Test func aBarThePersonHidAndShowedAgainStaysInTheSameWindow() async throws {
        let tree = try TestTree("folder/"), windows = RecordingWindows()
        let environment = try environment(windows)
        defer { withExtendedLifetime(tree) { windows.detach() } }
        let owner = try windows.open(tree.url("folder"), services: environment.services)
        let window = try #require(owner.window)
        environment.preferences.explorerTabs = true
        #expect(windows.isTabBarVisible(window))
        windows.boundary.toggleTabBar(window)
        #expect(!windows.isTabBarVisible(window))
        environment.preferences.explorerTabs = false
        windows.showTabBar(window)
        let asked = windows.tabBarRequests.count
        environment.preferences.explorerTabs = true
        environment.preferences.explorerTabs = false
        #expect(windows.isTabBarVisible(window) && windows.tabBarRequests.count == asked)
    }

    /// The same steps leave no saved mark, so a new window opened with the person's saved Show Tab Bar keeps its bar.
    @Test func aBarThePersonHidAndShowedAgainStaysInANewWindow() async throws {
        let tree = try TestTree("a/", "b/"), windows = RecordingWindows()
        let environment = try environment(windows)
        defer { withExtendedLifetime(tree) { windows.detach() } }
        let owner = try windows.open(tree.url("a"), services: environment.services)
        let window = try #require(owner.window)
        await nextTurn()
        environment.preferences.explorerTabs = true
        windows.boundary.toggleTabBar(window)
        environment.preferences.explorerTabs = false
        #expect(!windows.isTabBarVisible(window) && !environment.preferences.tabBarShownByLayout)
        windows.showTabBar(window)
        windows.newWindowsShowTabBar = true
        let asked = windows.tabBarRequests.count
        let second = try windows.open(tree.url("b"), services: environment.services)
        let b = try #require(second.window)
        await nextTurn()
        #expect(windows.isTabBarVisible(b) && windows.tabBarRequests.count == asked)
    }

    /// A group of two tabs keeps the layout's bar after the option goes off, so the saved mark stays for it even when
    /// another window finds its bar hidden by the person.
    @Test func theSavedMarkStaysWhileAnotherWindowHoldsIt() async throws {
        let tree = try TestTree("folder/", "tab/", "other/"), windows = RecordingWindows()
        let environment = try environment(windows)
        defer { withExtendedLifetime(tree) { windows.detach() } }
        environment.preferences.explorerTabs = true
        let (owner, _) = try await twoTabs(tree, windows, environment)
        let other = try windows.open(tree.url("other"), services: environment.services)
        await nextTurn()
        let a = try #require(owner.window), b = try #require(other.window)
        windows.boundary.toggleTabBar(b)
        environment.preferences.explorerTabs = false
        #expect(windows.isTabBarVisible(a) && !windows.isTabBarVisible(b))
        #expect(owner.tabBarShownByLayout && !other.tabBarShownByLayout)
        #expect(environment.preferences.tabBarShownByLayout)
    }

    @Test func hideTabBarIsOffWhileTheLayoutKeepsTheTabBarShown() async throws {
        let tree = try TestTree("folder/"), windows = RecordingWindows()
        let environment = try environment(windows)
        defer { withExtendedLifetime(tree) { windows.detach() } }
        let owner = try windows.open(tree.url("folder"), services: environment.services)
        let window = try #require(owner.window)
        let tabBar = NSMenuItem(title: "", action: #selector(NSWindow.toggleTabBar(_:)), keyEquivalent: "")
        #expect(window.validateUserInterfaceItem(tabBar))
        environment.preferences.explorerTabs = true
        #expect(!window.validateUserInterfaceItem(tabBar))
        #expect(windows.isTabBarVisible(window) && windows.tabBarRequests.count == 1)
        environment.preferences.explorerTabs = false
        #expect(window.validateUserInterfaceItem(tabBar))
        #expect(!windows.isTabBarVisible(window) && windows.tabBarRequests.count == 2)
    }

    @Test func fullScreenFromTheWindowDelegateKeepsTheTabBarOnlyInTheLayout() async throws {
        let tree = try TestTree("folder/"), windows = RecordingWindows()
        let environment = try environment(windows)
        defer { withExtendedLifetime(tree) { windows.detach() } }
        let owner = try windows.open(tree.url("folder"), services: environment.services)
        let window = try #require(owner.window), delegate = try #require(window.delegate)
        let proposed: NSApplication.PresentationOptions = [.fullScreen, .autoHideMenuBar, .autoHideDock, .autoHideToolbar]
        func options() -> NSApplication.PresentationOptions? { delegate.window?(window, willUseFullScreenPresentationOptions: proposed) }
        #expect(options() == proposed)
        environment.preferences.explorerTabs = true
        #expect(options() == [.fullScreen, .autoHideMenuBar, .autoHideDock])
        environment.preferences.explorerTabs = false
        #expect(options() == proposed)
    }

    @Test func customizeToolbarIsOffWhileTheLayoutHidesTheToolbar() async throws {
        let tree = try TestTree("folder/"), windows = RecordingWindows()
        let environment = try environment(windows)
        defer { withExtendedLifetime(tree) { windows.detach() } }
        let owner = try windows.open(tree.url("folder"), services: environment.services)
        let customize = NSMenuItem(title: "", action: #selector(BrowserWindowController.customizeToolbar(_:)), keyEquivalent: "")
        #expect(owner.validateMenuItem(customize))
        environment.preferences.explorerTabs = true
        #expect(!owner.validateMenuItem(customize))
        owner.customizeToolbar(nil)
        #expect(owner.window?.toolbar?.customizationPaletteIsRunning == false)
        environment.preferences.explorerTabs = false
        #expect(owner.validateMenuItem(customize))
    }
}
