import AppKit

/// Tabs above the address bar: the toolbar hides (it stays attached, so its items and saved layout are kept) and the
/// address row holds the window's own path bar.
extension BrowserWindowController {
    var chromeLayout: WindowChromeLayout {
        WindowChromeLayout.decide(explorerTabs: services.preferences.explorerTabs, dualPane: isDualPane,
                                  dualPaneAddressBars: services.preferences.dualPaneAddressBars)
    }

    @objc func explorerTabsChanged() {
        applyChromeLayout()
    }

    /// Turning the row off gives back exactly what turning it on took: the toolbar's visibility and the path bar in
    /// its item. Dual Pane and the panes' address bars change the layout too, so this runs on every header update and
    /// does nothing while the layout stays the same.
    func applyChromeLayout(withTabBar: Bool = true) {
        guard !isClosed, let window, let toolbar = window.toolbar else { return }
        let layout = chromeLayout, row = split.addressRow
        guard layout != appliedChrome else { return }
        let hadRow = appliedChrome?.addressRowVisible == true
        if layout.addressRowVisible, !hadRow {
            toolbarVisibleBeforeRow = toolbar.isVisible
            handOverSearch(from: toolbarItems.search?.searchField, to: row.search)
            pathBar.cancelEditing()
            toolbarItems.pathBar?.view = pathBarStandIn
            pathBar.isInAddressRow = true
            row.hold(pathBar)
            toolbar.isVisible = false
            row.isHidden = false
        } else if !layout.addressRowVisible, hadRow {
            handOverSearch(from: row.search, to: toolbarItems.search?.searchField)
            pathBar.cancelEditing()
            row.release(pathBar)
            pathBar.isInAddressRow = false
            pathBar.isHidden = false
            toolbarItems.pathBar?.view = pathBar
            row.isHidden = true
            toolbar.isVisible = toolbarVisibleBeforeRow
        }
        if layout.addressRowVisible {
            if !layout.rowShowsPathBar { pathBar.cancelEditing() }
            pathBar.isHidden = !layout.rowShowsPathBar
            row.showsPathBar(layout.rowShowsPathBar)
        }
        (window as? BrowserWindow)?.keepsToolbarHidden = !layout.toolbarVisible
        (window as? BrowserWindow)?.keepsTabBarShown = layout.tabBarAlwaysShown
        appliedChrome = layout
        validateAddressRow()
        if withTabBar { applyTabBar() }
    }

    /// The field the layout hides gives up typing, and the one it shows takes over the active search's query.
    private func handOverSearch(from hidden: NSSearchField?, to shown: NSSearchField?) {
        guard let window else { return }
        if WindowChromeLayout.isEditing(hidden, firstResponder: window.firstResponder) { focusList() }
        if let shown, let text = WindowChromeLayout.searchText(for: destination), shown.stringValue != text {
            shown.stringValue = text
        }
    }

    /// The row's buttons are enabled exactly when their Go menu commands are for the focused pane.
    func validateAddressRow() {
        guard appliedChrome?.addressRowVisible == true else { return }
        split.addressRow.validate { validateMenuItem($0.menuItem()) }
    }

    func windowDidUpdate(_ notification: Notification) {
        validateAddressRow()
    }
}
