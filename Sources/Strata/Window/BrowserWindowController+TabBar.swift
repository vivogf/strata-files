import AppKit

/// Tabs above the address bar keeps AppKit's tab bar shown, even with one tab and in full screen.
extension BrowserWindowController {
    /// Asks the window boundary, never AppKit directly: AppKit saves Show Tab Bar in the app's defaults.
    func applyTabBar() {
        guard !isClosed, let window else { return }
        let windows = services.windows, preferences = services.preferences
        let group = windows.tabs(window).filter { !$0.isClosed }
        let tabs = max(group.count, 1), alwaysShown = chromeLayout.tabBarAlwaysShown, isVisible = windows.isTabBarVisible(window)
        if !isVisible { forgetTabBarMark() }
        let shownByLayout = tabBarShownByLayout || group.contains { $0.tabBarShownByLayout }
        switch WindowChromeLayout.tabBarStep(alwaysShown: alwaysShown, isVisible: isVisible, tabs: tabs, shownByLayout: shownByLayout) {
        case .show:
            tabBarShownByLayout = true
            preferences.tabBarShownByLayout = true
            windows.toggleTabBar(window)
        case .hide:
            group.forEach { $0.tabBarShownByLayout = false }
            tabBarShownByLayout = false
            preferences.tabBarShownByLayout = false
            windows.toggleTabBar(window)
        case .none: break
        }
    }

    /// The person hid the bar: it is no longer the layout's, and the saved mark goes too unless another open window
    /// still holds it, so windows opened later keep a bar the person shows again.
    private func forgetTabBarMark() {
        tabBarShownByLayout = false
        let preferences = services.preferences
        guard preferences.tabBarShownByLayout,
              !services.windows.controllers().contains(where: { $0 !== self && !$0.isClosed && $0.tabBarShownByLayout })
        else { return }
        preferences.tabBarShownByLayout = false
    }

    /// While the layout's mark is saved, AppKit opens windows with the bar the layout showed, so each takes the mark
    /// as it opens: windows restored together all have it before the first gives the bar back. A new tab joins its
    /// group only after `init`, so the bar is looked at on the next turn of the run loop: a tab joining a group whose
    /// bar shows asks for nothing.
    func openTabBar() {
        if services.preferences.tabBarShownByLayout { tabBarShownByLayout = true }
        DispatchQueue.main.async { [weak self] in self?.applyTabBar() }
    }

    /// A closing tab may leave one tab whose bar only the layout showed. AppKit drops the tab from its group after
    /// `windowWillClose`, so the tab left behind looks on the next turn of the run loop.
    func tabWillClose() {
        guard let window else { return }
        let left = services.windows.tabs(window).filter { $0 !== self && !$0.isClosed }
        guard let next = left.first, left.count == 1 else { return }
        DispatchQueue.main.async { [weak next] in next?.applyTabBar() }
    }

    /// A tab moved to a new window, dragged out or merged in changes tab groups with no message to the windows; the
    /// window it came from is never told, so a window becoming key or main looks at every window's bar once AppKit
    /// has settled the groups.
    func windowDidBecomeMain(_ notification: Notification) { tabGroupsMayHaveChanged() }

    func tabGroupsMayHaveChanged() {
        DispatchQueue.main.async { [weak self] in
            self?.services.windows.controllers().forEach { $0.applyTabBar() }
        }
    }

    func window(_ window: NSWindow, willUseFullScreenPresentationOptions proposedOptions: NSApplication.PresentationOptions)
        -> NSApplication.PresentationOptions {
        chromeLayout.fullScreenOptions(proposed: proposedOptions)
    }
}
