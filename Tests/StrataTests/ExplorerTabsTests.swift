import AppKit
import Testing
@testable import Strata
@testable import StrataModel

/// Coming from Windows ▸ Tabs above the address bar.
@MainActor struct ExplorerTabsTests {
    @Test func theSettingIsOffOnFreshPreferencesAndIsKept() throws {
        let preferences = try Prefs.isolated(), other = try Prefs.isolated()
        #expect(!preferences.explorerTabs)
        preferences.explorerTabs = true
        let reopened = Prefs(defaults: preferences.defaults, domainName: preferences.domainName)
        #expect(reopened.explorerTabs && !other.explorerTabs)
    }

    @Test func eachChangePostsOneNotificationFromItsOwnPreferences() throws {
        let center = NotificationCenter()
        let one = try Prefs.isolated(notifications: center), two = try Prefs.isolated(notifications: center)
        var mine = 0, any = 0
        let observers = [
            center.addObserver(forName: .explorerTabsChanged, object: one, queue: nil) { _ in MainActor.assumeIsolated { mine += 1 } },
            center.addObserver(forName: .explorerTabsChanged, object: nil, queue: nil) { _ in MainActor.assumeIsolated { any += 1 } },
        ]
        defer { observers.forEach(center.removeObserver) }
        one.explorerTabs = false
        #expect(mine == 0 && any == 0)
        one.explorerTabs = true
        one.explorerTabs = true
        #expect(mine == 1 && any == 1)
        one.explorerTabs = false
        #expect(mine == 2 && any == 2)
        two.explorerTabs = true
        #expect(mine == 2 && any == 3)
    }

    @Test func theRowIsOnTheGeneralPageFourthInComingFromWindows() async throws {
        let entry = try #require(SettingsCatalog.entry(for: .explorerTabs))
        #expect(entry.page == .general)
        #expect(entry.title == String(localized: "Tabs above the address bar"))
        #expect(SettingsCatalog.entries.filter { $0.id == .explorerTabs }.count == 1)

        let environment = try IndependentEnvironment()
        let settings = SettingsWindowController(preferences: environment.preferences, userThemes: .shared, tags: environment.services.tags)
        let window = try #require(settings.window)
        defer { window.close() }
        settings.reveal(.explorerTabs, present: false)
        let row = try await anchor(.explorerTabs, in: window, focus: settings.settingsFocus)
        let tops = try [SettingID.windowsKeyboard, .explorerLayout, .sidebarThisMac].map { id in
            let view = try #require(settings.settingsFocus.anchor(for: id))
            return view.convert(view.bounds, to: nil).minY
        }
        let top = row.convert(row.bounds, to: nil).maxY
        #expect(tops == tops.sorted(by: >))
        #expect(top <= tops[2] + 1, "Tabs above the address bar sits under This Mac in the sidebar")
        #expect(!window.isVisible)
    }

    @Test func theSwitchWritesOnlyTheSettingsWindowsOwnPreferences() async throws {
        let environment = try IndependentEnvironment(), other = try IndependentEnvironment()
        let settings = SettingsWindowController(preferences: environment.preferences, userThemes: .shared, tags: environment.services.tags)
        let window = try #require(settings.window)
        defer { window.close() }
        settings.reveal(.explorerTabs, present: false)
        let marker = try await anchor(.explorerTabs, in: window, focus: settings.settingsFocus)
        let toggle = try toggle(at: marker, in: window)
        try #require(!window.isVisible && toggle.state == .off)
        toggle.performClick(nil)
        #expect(environment.preferences.explorerTabs && !other.preferences.explorerTabs && !Prefs.shared.explorerTabs)
        #expect(!environment.preferences.sidebarThisMac && !environment.preferences.windowsKeyboard)
        toggle.performClick(nil)
        #expect(!environment.preferences.explorerTabs && !window.isVisible)
    }

    @Test func layoutFollowsTheSettingDualPaneAndPaneAddressBars() {
        typealias Row = (tabs: Bool, dual: Bool, bars: Bool, toolbar: Bool, row: Bool, pathBar: Bool,
                         editor: WindowChromeLayout.LocationEditor)
        let table: [Row] = [
            (false, false, false, true, false, false, .toolbar),
            (false, false, true, true, false, false, .toolbar),
            (false, true, false, true, false, false, .toolbar),
            (false, true, true, true, false, false, .pane),
            (true, false, false, false, true, true, .row),
            (true, false, true, false, true, true, .row),
            (true, true, false, false, true, true, .row),
            (true, true, true, false, true, false, .pane),
        ]
        for row in table {
            let layout = WindowChromeLayout.decide(explorerTabs: row.tabs, dualPane: row.dual, dualPaneAddressBars: row.bars)
            #expect(layout == WindowChromeLayout(toolbarVisible: row.toolbar, tabBarAlwaysShown: row.row, addressRowVisible: row.row,
                                                 rowShowsPathBar: row.pathBar, locationEditor: row.editor), "\(row)")
        }
    }

    @Test func theTabBarIsShownForTheLayoutAndHiddenOnlyWhenTheLayoutShowedIt() {
        typealias Step = WindowChromeLayout.TabBarStep
        let table: [(alwaysShown: Bool, visible: Bool, tabs: Int, shownByLayout: Bool, step: Step)] = [
            (true, false, 1, false, .show), (true, false, 1, true, .show), (true, false, 3, false, .show),
            (true, true, 1, false, .none), (true, true, 3, true, .none),
            (false, true, 1, true, .hide), (false, true, 1, false, .none), (false, true, 2, true, .none),
            (false, false, 1, true, .none), (false, false, 1, false, .none),
        ]
        for row in table {
            #expect(WindowChromeLayout.tabBarStep(alwaysShown: row.alwaysShown, isVisible: row.visible, tabs: row.tabs,
                                                  shownByLayout: row.shownByLayout) == row.step, "\(row)")
        }
    }

    @Test func fullScreenKeepsTheTabBarOnlyInTheLayout() {
        let proposed: NSApplication.PresentationOptions = [.fullScreen, .autoHideMenuBar, .autoHideDock, .autoHideToolbar]
        for tabs in [false, true] {
            for dual in [false, true] {
                for bars in [false, true] {
                    let layout = WindowChromeLayout.decide(explorerTabs: tabs, dualPane: dual, dualPaneAddressBars: bars)
                    let expected: NSApplication.PresentationOptions = tabs ? [.fullScreen, .autoHideMenuBar, .autoHideDock] : proposed
                    #expect(layout.fullScreenOptions(proposed: proposed) == expected, "\((tabs, dual, bars))")
                    #expect(layout.fullScreenOptions(proposed: [.fullScreen]) == [.fullScreen], "\((tabs, dual, bars))")
                }
            }
        }
    }

    private func window(_ environment: IndependentEnvironment, at folder: URL) async throws -> BrowserWindowController {
        let owner = BrowserWindowController(location: folder, services: environment.services)
        let window = try #require(owner.window)
        window.setFrameAutosaveName("")
        owner.split.splitView.autosaveName = nil
        await owner.browser.directoryReads.task?.value
        return owner
    }

    private func close(_ owner: BrowserWindowController) {
        owner.panes.forEach { $0.stopBackgroundWork() }
        owner.window?.contentViewController = nil
    }

    /// Whether the window shows the address row, checking that toolbar, row and path bar agree about it.
    private func showsRow(_ owner: BrowserWindowController) throws -> Bool {
        let toolbar = try #require(owner.window?.toolbar)
        let row = owner.split.addressRow
        #expect(toolbar.isVisible == row.isHidden)
        #expect(row.controls.contains { $0 === owner.pathBar } == !row.isHidden)
        #expect((owner.toolbarItems.pathBar?.view === owner.pathBar) == row.isHidden)
        return !row.isHidden
    }

    @Test func turningItOnHidesTheToolbarAndShowsTheRowWithTheWindowsPathBar() async throws {
        let tree = try TestTree("folder/")
        let environment = try IndependentEnvironment()
        environment.preferences.explorerTabs = true
        let owner = try await window(environment, at: tree.url("folder"))
        defer { close(owner) }
        let toolbar = try #require(owner.window?.toolbar)
        let items = toolbar.itemIdentifiers
        #expect(items == BrowserToolbar.defaults)
        #expect(!toolbar.isVisible)
        #expect(try showsRow(owner))
        let row = owner.split.addressRow
        let content = owner.split.splitViewItems[1]
        #expect(content.topAlignedAccessoryViewControllers.first === row)
        let expected: [NSView] = [row.back, row.forward, row.up, owner.pathBar, row.search, row.transfers]
        #expect(row.controls.map(ObjectIdentifier.init) == expected.map(ObjectIdentifier.init))
        #expect(owner.pathBar.isDescendant(of: row.view) && !owner.pathBar.isHidden)
        // The toolbar is hidden, not emptied: its Location item waits with a stand-in view.
        #expect(toolbar.itemIdentifiers == items)
        #expect(owner.toolbarItems.pathBar?.view === owner.pathBarStandIn)
        for (button, command) in [(row.back, StrataCommand.goBack), (row.forward, .goForward), (row.up, .goToEnclosingFolder)] {
            #expect(button.target === owner && button.action == command.action, "\(command.title)")
        }
        #expect(row.search.delegate === owner)
        #expect(row.transfers.action == #selector(BrowserWindowController.showTransfers(_:)))
        owner.window?.contentView?.superview?.layoutSubtreeIfNeeded()
        #expect(owner.pathBar.frame.width > 0 && row.view.frame.height == 40)
        #expect(tree.snapshot() == ["folder/"])
        #expect(!(owner.window?.isVisible ?? true))
    }

    @Test func openWindowsFollowLiveAndAnotherEnvironmentKeepsItsToolbar() async throws {
        let tree = try TestTree("folder/")
        // One notification center, as the app's windows share: only the owner's notification may move a window.
        let center = NotificationCenter()
        let environment = try IndependentEnvironment(preferences: Prefs.isolated(notifications: center))
        let other = try IndependentEnvironment(preferences: Prefs.isolated(notifications: center))
        let first = try await window(environment, at: tree.url("folder"))
        let second = try await window(environment, at: tree.url("folder"))
        let elsewhere = try await window(other, at: tree.url("folder"))
        defer { [first, second, elsewhere].forEach(close) }
        #expect(try !showsRow(first) && !showsRow(second) && !showsRow(elsewhere))
        environment.preferences.explorerTabs = true
        #expect(try showsRow(first) && showsRow(second))
        #expect(try !showsRow(elsewhere) && elsewhere.window?.toolbar?.isVisible == true)
        environment.preferences.explorerTabs = false
        #expect(try !showsRow(first) && !showsRow(second) && !showsRow(elsewhere))
        #expect(elsewhere.window?.toolbar?.isVisible == true)
        #expect(tree.snapshot() == ["folder/"])
    }

    @Test func turningItOffGivesBackTheToolbarExactlyTwiceOver() async throws {
        let tree = try TestTree("folder/")
        let environment = try IndependentEnvironment()
        var layout = BrowserToolbar.defaults
        layout.insert(BrowserToolbar.identifier(.openInTerminal), at: try #require(layout.firstIndex(of: .viewMode)))
        environment.preferences.toolbarItems = layout.map(\.rawValue)
        let owner = try await window(environment, at: tree.url("folder"))
        defer { close(owner) }
        let window = try #require(owner.window), toolbar = try #require(window.toolbar)
        let items = toolbar.itemIdentifiers, saved = environment.preferences.toolbarItems
        #expect(items == layout)
        for cycle in 1...2 {
            environment.preferences.explorerTabs = true
            #expect(!toolbar.isVisible && toolbar.itemIdentifiers == items, "\(cycle)")
            environment.preferences.explorerTabs = false
            window.contentView?.superview?.layoutSubtreeIfNeeded()
            #expect(toolbar.isVisible && toolbar.itemIdentifiers == items, "\(cycle)")
            #expect(owner.toolbarItems.pathBar?.view === owner.pathBar, "\(cycle)")
            #expect(owner.split.addressRow.isHidden && !owner.split.addressRow.controls.contains { $0 === owner.pathBar })
            #expect(environment.preferences.toolbarItems == saved, "\(cycle)")
            #expect(owner.pathBar.frame.width >= 200 && owner.pathBar.frame.width <= 720, "\(cycle)")
        }
        // A toolbar you hid yourself stays hidden afterwards, twice over.
        toolbar.isVisible = false
        for cycle in 1...2 {
            environment.preferences.explorerTabs = true
            #expect(try showsRow(owner) && !toolbar.isVisible, "\(cycle)")
            environment.preferences.explorerTabs = false
            #expect(!toolbar.isVisible && toolbar.itemIdentifiers == items, "\(cycle)")
            #expect(owner.toolbarItems.pathBar?.view === owner.pathBar && owner.split.addressRow.isHidden, "\(cycle)")
        }
        #expect(tree.snapshot() == ["folder/"])
    }

    @Test func rowButtonsAreEnabledExactlyWhenTheirMenuCommandsAreAndGoWhereTheyDo() async throws {
        let tree = try TestTree("folder/inner/", "other/")
        let on = try IndependentEnvironment(), off = try IndependentEnvironment()
        on.preferences.explorerTabs = true
        let owner = try await window(on, at: tree.url("folder"))
        let reference = try await window(off, at: tree.url("folder"))
        defer { close(owner); close(reference) }
        let row = owner.split.addressRow
        func matchesMenu(_ state: String) {
            #expect(row.back.isEnabled == owner.validateMenuItem(StrataCommand.goBack.menuItem()), "\(state)")
            #expect(row.forward.isEnabled == owner.validateMenuItem(StrataCommand.goForward.menuItem()), "\(state)")
            #expect(row.up.isEnabled == owner.validateMenuItem(StrataCommand.goToEnclosingFolder.menuItem()), "\(state)")
        }
        func settle() async {
            for p in owner.panes + reference.panes { await p.browser.directoryReads.task?.value }
        }
        func both(_ step: (BrowserWindowController) -> Void) async {
            step(owner); step(reference)
            await settle()
        }
        func click(_ button: NSButton, _ command: StrataCommand) async {
            #expect(button.isEnabled, "\(command.title)")
            button.performClick(nil)
            NSApp.sendAction(command.action, to: reference, from: command.menuItem())
            await settle()
            #expect(owner.destination == reference.destination, "\(command.title)")
        }
        matchesMenu("fresh")
        #expect(!row.back.isEnabled && !row.forward.isEnabled && row.up.isEnabled)
        await both { $0.navigate(to: tree.url("folder/inner")) }
        matchesMenu("subfolder")
        #expect(row.back.isEnabled && !row.forward.isEnabled)
        await click(row.back, .goBack)
        matchesMenu("after Back")
        #expect(row.forward.isEnabled)
        await click(row.forward, .goForward)
        matchesMenu("after Forward")
        await click(row.up, .goToEnclosingFolder)
        matchesMenu("after Up")
        #expect(owner.location.lexicallyStandardized.path == tree.url("folder").lexicallyStandardized.path)
        await both { $0.navigate(to: URL(fileURLWithPath: "/")) }
        matchesMenu("at /")
        #expect(!row.up.isEnabled)
        // The focused pane decides: the second pane starts with no history of its own.
        await both { $0.toggleDualPane(at: tree.url("other")) }
        #expect(owner.pane === owner.panes[0])
        matchesMenu("dual pane")
        #expect(row.back.isEnabled && !row.up.isEnabled)
        owner.focusOtherPane(nil)
        #expect(owner.pane === owner.panes[1])
        matchesMenu("second pane")
        #expect(!row.back.isEnabled && row.up.isEnabled)
        #expect(tree.snapshot() == ["folder/", "folder/inner/", "other/"])
    }

    @Test func editLocationAndGoToFolderEditTheRowsPathBarWithoutShowingTheToolbar() async throws {
        let tree = try TestTree("folder/")
        let environment = try IndependentEnvironment()
        environment.preferences.explorerTabs = true
        let owner = try await window(environment, at: tree.url("folder"))
        defer { close(owner) }
        let window = try #require(owner.window), toolbar = try #require(window.toolbar)
        for command in [StrataCommand.editLocation, .goToFolder] {
            NSApp.sendAction(command.action, to: owner, from: command.menuItem())
            #expect(owner.pathBar.isEditing, "\(command.title)")
            #expect(owner.pathBar.isDescendant(of: owner.split.addressRow.view), "\(command.title)")
            #expect(!toolbar.isVisible, "\(command.title)")
            owner.pathBar.cancelEditing()
        }
        #expect(try showsRow(owner))
        #expect(tree.snapshot() == ["folder/"])
    }

    @Test func showToolbarIsUnavailableWhileTheLayoutHidesTheToolbar() async throws {
        let tree = try TestTree("folder/")
        let environment = try IndependentEnvironment()
        let owner = try await window(environment, at: tree.url("folder"))
        defer { close(owner) }
        let window = try #require(owner.window), toolbar = try #require(window.toolbar)
        let showToolbar = NSMenuItem(title: "", action: #selector(NSWindow.toggleToolbarShown(_:)), keyEquivalent: "")
        #expect(window.validateUserInterfaceItem(showToolbar))
        environment.preferences.explorerTabs = true
        #expect(!window.validateUserInterfaceItem(showToolbar))
        window.toggleToolbarShown(nil)
        #expect(!toolbar.isVisible && !owner.split.addressRow.isHidden)
        owner.revealToolbarItem(.search)
        #expect(!toolbar.isVisible)
        environment.preferences.explorerTabs = false
        #expect(window.validateUserInterfaceItem(showToolbar) && toolbar.isVisible)
        #expect(tree.snapshot() == ["folder/"])
    }

    @Test func dualPaneUsesThePanesAddressBarsWhileTheyAreOn() async throws {
        let tree = try TestTree("left/", "right/")
        let environment = try IndependentEnvironment()
        environment.preferences.explorerTabs = true
        environment.preferences.dualPaneAddressBars = true
        let owner = try await window(environment, at: tree.url("left"))
        defer { close(owner) }
        let window = try #require(owner.window), toolbar = try #require(window.toolbar)
        let row = owner.split.addressRow
        func rowShowsPath() -> Bool {
            owner.pathBar.isDescendant(of: row.view) && !owner.pathBar.isHidden
        }
        // One pane: the row shows the window's path bar even with the panes' bars on.
        #expect(try showsRow(owner) && rowShowsPath())
        owner.toggleDualPane(at: tree.url("right"))
        for pane in owner.panes { await pane.browser.directoryReads.task?.value }
        let (left, right) = (owner.panes[0], owner.panes[1])
        func editsOnly(_ bar: PathBar) {
            for command in [StrataCommand.editLocation, .goToFolder] {
                NSApp.sendAction(command.action, to: owner, from: command.menuItem())
                for other in [owner.pathBar, left.host.pathBar, right.host.pathBar] {
                    #expect(other.isEditing == (other === bar), "\(command.title)")
                }
                #expect(!toolbar.isVisible, "\(command.title)")
                bar.cancelEditing()
            }
        }
        // Each pane shows its own path bar; the row keeps Back, Forward, Up, search and Transfers and no path.
        #expect(try showsRow(owner) && !toolbar.isVisible && !rowShowsPath())
        // Transfers hides with an empty queue, as the toolbar item does.
        #expect(row.transfers.isDescendant(of: row.view) && row.transfers.isHidden == environment.services.transfers.jobs.isEmpty)
        for control in [row.back, row.forward, row.up, row.search] {
            #expect(control.isDescendant(of: row.view) && !control.isHidden)
        }
        #expect(!left.host.pathBar.isHidden && !right.host.pathBar.isHidden)
        #expect(owner.pane === left)
        editsOnly(left.host.pathBar)
        owner.focusOtherPane(nil)
        #expect(owner.pane === right)
        editsOnly(right.host.pathBar)
        // With the panes' bars off, the row shows the window's path bar again, and ⌘L edits it.
        environment.preferences.dualPaneAddressBars = false
        #expect(try showsRow(owner) && !toolbar.isVisible && rowShowsPath())
        editsOnly(owner.pathBar)
        environment.preferences.dualPaneAddressBars = true
        #expect(!rowShowsPath())
        owner.toggleDualPane(nil)
        #expect(try showsRow(owner) && rowShowsPath() && !toolbar.isVisible)
        #expect(tree.snapshot() == ["left/", "right/"])
    }

    @Test func findFocusesTheRowsSearchSearchesAsTheToolbarDoesAndClearingReturns() async throws {
        let tree = try TestTree("docs/report.txt", "docs/notes.txt")
        let on = try IndependentEnvironment(), off = try IndependentEnvironment()
        on.preferences.explorerTabs = true
        let owner = try await window(on, at: tree.url("docs"))
        let reference = try await window(off, at: tree.url("docs"))
        defer { close(owner); close(reference) }
        let window = try #require(owner.window), toolbar = try #require(window.toolbar)
        let row = owner.split.addressRow.search
        let toolbarField = try #require(reference.toolbarItems.search?.searchField)
        NSApp.sendAction(StrataCommand.focusSearch.action, to: owner, from: StrataCommand.focusSearch.menuItem())
        let editor = try #require(window.firstResponder as? NSTextView)
        #expect(editor.delegate === row)
        #expect(!toolbar.isVisible)
        func type(_ text: String) {
            row.stringValue = text
            owner.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: row))
            toolbarField.stringValue = text
            reference.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: toolbarField))
        }
        type("report")
        #expect(owner.destination == reference.destination && owner.browser.filter == reference.browser.filter)
        #expect(!owner.browser.filter.isEmpty || owner.browser.isShowingResults)
        owner.searchFieldDidEndSearching(row)
        reference.searchFieldDidEndSearching(toolbarField)
        #expect(showsFolder(owner, tree.url("docs")) && owner.browser.filter.isEmpty)
        #expect(owner.destination == reference.destination && owner.browser.filter == reference.browser.filter)
        // A search shown in the pane shows in the row, and clearing the row returns to the folder.
        owner.search("report", in: tree.url("docs"))
        #expect(row.stringValue == "report")
        guard case .search = owner.destination else { Issue.record("no search"); return }
        type("")
        #expect(showsFolder(owner, tree.url("docs")))
        #expect(owner.destination == reference.destination)
        #expect(!toolbar.isVisible)
        #expect(tree.snapshot() == ["docs/", "docs/notes.txt", "docs/report.txt"])
    }

    @Test func rowTransfersShowsTheToolbarItemsStateAndOpensTheSameTransfersWindow() async throws {
        let tree = try TestTree("folder/", "file", "out/")
        let recording = RecordingWindows()
        defer { recording.detach() }
        let environment = try IndependentEnvironment(windows: recording.boundary)
        environment.preferences.explorerTabs = true
        let queue = environment.services.transfers
        let owner = try await window(environment, at: tree.url("folder"))
        defer { close(owner) }
        let button = owner.split.addressRow.transfers
        let item = try #require(owner.window?.toolbar?.items.first { $0.itemIdentifier == .transfers } as? TransfersToolbarItem)
        func sameState(_ state: String) {
            #expect(button.indicator != nil && button.indicator == item.indicator, "\(state)")
            #expect(button.isHidden == item.isHidden, "\(state)")
            #expect(button.toolTip == item.toolTip, "\(state)")
            #expect(button.image != nil && button.image?.accessibilityDescription == item.image?.accessibilityDescription, "\(state)")
        }
        sameState("empty")
        #expect(item.isHidden && item.style == .plain)
        let job = queue.enqueue([tree.url("file")], to: tree.url("out"), mode: .copy, undo: nil, conflicts: .keepBoth)
        job.pause()
        NotificationCenter.default.post(name: TransferQueue.didChangeNotification, object: queue)
        sameState("held job")
        #expect(!item.isHidden && item.style == .prominent && item.visibilityPriority == .high)
        #expect(button.indicator?.ring.step != nil)

        button.performClick(nil)
        let panel = try #require(recording.shown.last)
        #expect(panel.contentViewController is TransfersViewController && panel.title == TransfersToolbarItem.localizedLabel)
        item.onOpenWindow?()
        #expect(recording.shown.count == 2 && recording.shown.last === panel)
        #expect(!panel.isVisible && !(owner.window?.isVisible ?? true))
        panel.close()
        job.cancel()
        await job.finished()
    }

    @Test func onlyASearchHandsItsQueryToTheShownField() {
        let folder = URL(fileURLWithPath: "/tmp/folder")
        #expect(WindowChromeLayout.searchText(for: .search("report", scope: folder)) == "report")
        #expect(WindowChromeLayout.searchText(for: .search("report", scope: nil)) == "report")
        #expect(WindowChromeLayout.searchText(for: .folder(folder)) == nil)
        #expect(WindowChromeLayout.searchText(for: .recents) == nil)
        #expect(WindowChromeLayout.searchText(for: .duplicates) == nil)
        #expect(!WindowChromeLayout.isEditing(nil, firstResponder: nil))
        #expect(!WindowChromeLayout.isEditing(NSSearchField(), firstResponder: nil))
    }

    @Test func changingTheLayoutEndsTypingInTheSearchFieldItHides() async throws {
        let tree = try TestTree("docs/report.txt")
        let environment = try IndependentEnvironment()
        let owner = try await window(environment, at: tree.url("docs"))
        defer { close(owner) }
        let window = try #require(owner.window)
        let toolbarField = try #require(owner.toolbarItems.search?.searchField), rowField = owner.split.addressRow.search
        // The toolbar puts its items' views into the window only when it lays the window out, which the run loop does
        // only when it goes idle; a loaded suite can keep it busy past the folder read, and a field outside its window
        // becomes first responder without an editor.
        window.layoutIfNeeded()
        try #require(toolbarField.window === window)
        // Off: the toolbar's field is being typed in, then the option turns on and hides it.
        #expect(window.makeFirstResponder(toolbarField))
        let toolbarEditor = try #require(toolbarField.currentEditor())
        #expect(window.firstResponder === toolbarEditor)
        #expect(WindowChromeLayout.isEditing(toolbarField, firstResponder: window.firstResponder))
        #expect(!WindowChromeLayout.isEditing(rowField, firstResponder: window.firstResponder))
        environment.preferences.explorerTabs = true
        #expect(toolbarField.currentEditor() == nil)
        #expect(window.firstResponder === owner.browser.focusView)
        // On: the row's field is being typed in, then the option turns off and hides the row.
        #expect(window.makeFirstResponder(rowField))
        #expect(WindowChromeLayout.isEditing(rowField, firstResponder: window.firstResponder))
        environment.preferences.explorerTabs = false
        #expect(rowField.currentEditor() == nil)
        #expect(window.firstResponder === owner.browser.focusView)
        // Keys typed now go to the list, so neither field's text changes.
        window.firstResponder?.insertText("x")
        #expect(toolbarField.stringValue.isEmpty && rowField.stringValue.isEmpty)
        #expect(showsFolder(owner, tree.url("docs")))
        #expect(tree.snapshot() == ["docs/", "docs/report.txt"])
    }

    @Test func theFieldTheLayoutShowsShowsTheActiveSearch() async throws {
        let tree = try TestTree("docs/report.txt")
        let environment = try IndependentEnvironment()
        let owner = try await window(environment, at: tree.url("docs"))
        defer { close(owner) }
        let toolbarField = try #require(owner.toolbarItems.search?.searchField), rowField = owner.split.addressRow.search
        owner.search("rep", in: tree.url("docs"))
        // Typing on in a search changes its query without touching the other field, as the toolbar field does.
        toolbarField.stringValue = "report"
        owner.destination = .search("report", scope: tree.url("docs"))
        #expect(rowField.stringValue == "rep")
        environment.preferences.explorerTabs = true
        #expect(rowField.stringValue == "report")
        rowField.stringValue = "report.txt"
        owner.destination = .search("report.txt", scope: tree.url("docs"))
        environment.preferences.explorerTabs = false
        #expect(toolbarField.stringValue == "report.txt")
        // Outside a search the shown field keeps what it has.
        owner.navigate(to: tree.url("docs"))
        await owner.browser.directoryReads.task?.value
        #expect(toolbarField.stringValue.isEmpty && rowField.stringValue.isEmpty)
        environment.preferences.explorerTabs = true
        #expect(rowField.stringValue.isEmpty)
        #expect(tree.snapshot() == ["docs/", "docs/report.txt"])
    }

    private func showsFolder(_ owner: BrowserWindowController, _ folder: URL) -> Bool {
        guard case .folder(let shown) = owner.destination else { return false }
        return shown.lexicallyStandardized.path == folder.lexicallyStandardized.path
    }

    private func anchor(_ id: SettingID, in window: NSWindow, focus: SettingsFocus) async throws -> NSView {
        for _ in 0..<100 {
            window.contentView?.layoutSubtreeIfNeeded()
            if let view = focus.anchor(for: id), view.window === window, view.bounds.height > 0 {
                await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
                if let scroll = view.enclosingScrollView, let document = scroll.documentView {
                    let rect = document.convert(view.bounds, from: view), visible = scroll.documentVisibleRect.insetBy(dx: -1, dy: -1)
                    if rect.minY >= visible.minY && rect.maxY <= visible.maxY { return view }
                }
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        return try #require(focus.anchor(for: id), "No native anchor for \(id.rawValue)")
    }

    private func toggle(at marker: NSView, in window: NSWindow) throws -> NSSwitch {
        let content = try #require(window.contentView)
        let bounds = marker.convert(marker.bounds, to: content)
        return try #require(switches(in: content).first { control in
            bounds.contains(content.convert(NSPoint(x: control.bounds.midX, y: control.bounds.midY), from: control))
        })
    }

    private func switches(in view: NSView) -> [NSSwitch] {
        if let control = view as? NSSwitch { return [control] }
        return view.subviews.flatMap { switches(in: $0) }
    }
}
