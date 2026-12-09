import AppKit
import Testing
@testable import Strata

/// A window boundary that opens unshown windows and records what it was asked: each `present` (in `opened`), each
/// `show`, the frame each window opened with, native tab groups and their selected tab, each alert (left unanswered
/// until a test answers it), each request for the system's Quick Look panel and each request to show or hide a native
/// tab bar (in `tabBarRequests`; AppKit's app-wide Show Tab Bar default is never written).
@MainActor final class RecordingWindows {
    static let availableFrame = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    struct Alert {
        let message: String
        let window: NSWindow?
        let answer: (NSApplication.ModalResponse) -> Void
    }

    var opened: [BrowserWindowController] = []
    var alerts: [Alert] = []
    var systemPreviews = 0
    var shown: [NSWindow] = []
    var framesAtOpening: [NSRect] = []
    var closeBeforeReturning = false
    var tabBarRequests: [NSWindow] = []
    /// New windows open with their tab bar shown, as AppKit opens them while its saved Show Tab Bar is on.
    var newWindowsShowTabBar = false
    /// Windows whose single-tab bar is shown; as in AppKit, a group of two or more open tabs always shows its bar.
    private var tabBarShown: Set<ObjectIdentifier> = []
    private var groups: [ObjectIdentifier: [BrowserWindowController]] = [:]
    private var selected: [ObjectIdentifier: NSWindow] = [:]

    var boundary: BrowserWindows {
        var boundary = BrowserWindows(controllers: { [weak self] in self?.opened ?? [] }, present: { [weak self] folder, second, placement, frame in
            guard let self else { return nil }
            let owner = BrowserWindowController(location: folder, secondPane: second, services: placement.services, frame: frame)
            owner.split.splitView.autosaveName = nil
            if let window = owner.window {
                window.isReleasedWhenClosed = false
                let group: [BrowserWindowController] = switch placement {
                case .separateWindow: []
                case .tab(let parent): parent.window.flatMap { groups[ObjectIdentifier($0)] } ?? []
                }
                for member in group + [owner] {
                    if let window = member.window { groups[ObjectIdentifier(window)] = group + [owner] }
                }
                framesAtOpening.append(window.frame)
                if newWindowsShowTabBar { tabBarShown.insert(ObjectIdentifier(window)) }
            }
            opened.append(owner)
            if closeBeforeReturning { owner.window?.close() }
            return owner
        }, show: { [weak self] window in self?.shown.append(window) },
        tabs: { [weak self] window in self?.groups[ObjectIdentifier(window)] ?? [] },
        selectedTab: { [weak self] window in self?.selected[ObjectIdentifier(window)] ?? window },
        selectTab: { [weak self] window in
            guard let self else { return }
            for owner in groups[ObjectIdentifier(window)] ?? [] {
                if let member = owner.window { selected[ObjectIdentifier(member)] = window }
            }
        }, frameBounds: { [RecordingWindows.availableFrame] })
        boundary.isTabBarVisible = { [weak self] window in self?.isTabBarVisible(window) ?? false }
        boundary.toggleTabBar = { [weak self] window in
            guard let self else { return }
            tabBarRequests.append(window)
            if isTabBarVisible(window) {
                for member in openTabs(of: window) { tabBarShown.remove(ObjectIdentifier(member)) }
            } else {
                tabBarShown.insert(ObjectIdentifier(window))
            }
        }
        boundary.alert = { [weak self] alert, window, answer in
            self?.alerts.append(Alert(message: alert.messageText, window: window, answer: answer))
        }
        boundary.sheet = { [weak self] alert, window, answer in
            self?.alerts.append(Alert(message: alert.messageText, window: window, answer: answer))
        }
        boundary.openSystemPreview = { [weak self] _ in
            self?.systemPreviews += 1
            return true
        }
        return boundary
    }

    /// The person chose View ▸ Show Tab Bar.
    func showTabBar(_ window: NSWindow) {
        tabBarShown.insert(ObjectIdentifier(window))
    }

    /// Window ▸ Move Tab to New Window, or a tab dragged out: the tab leaves its group and opens as a window of its
    /// own, with its bar shown only while new windows show it.
    func moveTabToNewWindow(_ owner: BrowserWindowController) {
        guard let window = owner.window else { return }
        let rest = (groups[ObjectIdentifier(window)] ?? []).filter { $0 !== owner }
        for member in rest {
            if let member = member.window { groups[ObjectIdentifier(member)] = rest }
        }
        groups[ObjectIdentifier(window)] = [owner]
        selected[ObjectIdentifier(window)] = window
        if newWindowsShowTabBar { tabBarShown.insert(ObjectIdentifier(window)) } else { tabBarShown.remove(ObjectIdentifier(window)) }
    }

    /// Window ▸ Merge All Windows: every open window becomes a tab of one group.
    func mergeAllWindows() {
        let all = opened.filter { !$0.isClosed }
        for owner in all {
            if let window = owner.window { groups[ObjectIdentifier(window)] = all }
        }
    }

    func isTabBarVisible(_ window: NSWindow) -> Bool {
        let tabs = openTabs(of: window)
        return tabs.count > 1 || tabs.contains { tabBarShown.contains(ObjectIdentifier($0)) }
    }

    private func openTabs(of window: NSWindow) -> [NSWindow] {
        guard let group = groups[ObjectIdentifier(window)] else { return [window] }
        return group.filter { !$0.isClosed }.compactMap(\.window)
    }

    func open(_ folder: URL, services: BrowserServices, second: URL? = nil) throws -> BrowserWindowController {
        try #require(boundary.openWindow(at: folder, secondPane: second, services: services))
    }

    func detach() {
        for owner in opened {
            owner.window?.delegate = nil
            owner.allPanes.forEach { $0.stopBackgroundWork() }
            owner.window?.contentViewController = nil
            owner.window?.close()
        }
        opened.removeAll()
        shown.removeAll()
        alerts.removeAll()
        systemPreviews = 0
        groups.removeAll()
        selected.removeAll()
        tabBarRequests.removeAll()
        tabBarShown.removeAll()
        newWindowsShowTabBar = false
    }
}
