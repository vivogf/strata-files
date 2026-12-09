import AppKit
import Testing
@testable import Strata
@testable import StrataFiles
@testable import StrataModel

/// Coming from Windows ▸ This Mac in the sidebar: a section like File Explorer's This PC, with the folders macOS makes
/// in your home, as `PlaceChecks` last read them, then the disks, which leave Devices and Locations while it's on.
@MainActor struct ThisMacSidebarTests {
    private static let standard = ["Desktop", "Documents", "Downloads", "Pictures", "Music", "Movies"]
    private static func folder(_ name: String) -> URL { Places.home.appending(path: name).lexicallyStandardized }
    private static let main = Place(title: "Macintosh HD", url: URL(filePath: "/Volumes/Macintosh HD", directoryHint: .isDirectory), symbol: "internaldrive")
    private static let backup = Place(title: "Backup", url: URL(filePath: "/Volumes/Backup", directoryHint: .isDirectory), symbol: "externaldrive", isEjectable: true)

    /// What a read would find, without asking any disk: the standard folders but `missing`, named `names`, and two disks.
    private static func snapshot(missing: Set<String> = [], names: [String: String] = [:]) -> PlaceChecks.Snapshot {
        var snapshot = PlaceChecks.Snapshot(volumes: [main, backup])
        for name in standard {
            let path = folder(name).path
            if missing.contains(name) {
                snapshot.missing.insert(path)
            } else {
                snapshot.folders.insert(path)
                snapshot.names[path] = names[name] ?? name
            }
        }
        return snapshot
    }

    private func sidebar(_ snapshot: PlaceChecks.Snapshot = snapshot(), preferences: Prefs? = nil) async throws
        -> (SidebarViewController, IndependentEnvironment) {
        let environment = try IndependentEnvironment(preferences: preferences, readPlaces: { _ in snapshot })
        if preferences == nil { environment.preferences.favoritePaths = [] }
        environment.services.places.refresh()
        await environment.services.places.task?.value
        let sidebar = SidebarViewController(services: environment.services)
        _ = sidebar.view
        return (sidebar, environment)
    }

    private func titles(of id: String, in sidebar: SidebarViewController) -> [String]? {
        sidebar.sections.first { $0.id == id }?.items.map(\.title)
    }

    private func row(_ title: String, in id: String, of sidebar: SidebarViewController) throws -> SidebarItem {
        try #require(sidebar.sections.first { $0.id == id }?.items.first { $0.title == title })
    }

    /// Each section with its rows' titles, targets and symbols, to compare a whole sidebar.
    private func record(_ sidebar: SidebarViewController) -> [String] {
        sidebar.sections.map { section in
            "\(section.id) \(section.title): " + section.items.map { "\($0.title) \($0.target) \($0.symbol)" }.joined(separator: ", ")
        }
    }

    @Test func thisMacListsTheStandardFoldersByFindersNamesThenTheDisks() async throws {
        let (sidebar, environment) = try await sidebar(Self.snapshot(missing: ["Music"], names: ["Pictures": "Bilder"]))
        defer { withExtendedLifetime(environment) {} }
        #expect(!environment.preferences.sidebarThisMac)
        #expect(titles(of: "thisMac", in: sidebar) == nil)
        environment.preferences.sidebarThisMac = true
        let thisMac = try #require(sidebar.sections.first { $0.id == "thisMac" })
        #expect(thisMac.title == String(localized: "This Mac", comment: "Sidebar section title: your folders and disks, like Windows’ This PC"))
        #expect(thisMac.items.map(\.title) == ["Desktop", "Documents", "Downloads", "Bilder", "Movies", "Macintosh HD", "Backup"])
        #expect(thisMac.items.prefix(5).map(\.url?.path) == ["Desktop", "Documents", "Downloads", "Pictures", "Movies"].map { Self.folder($0).path })
        #expect(!thisMac.items.contains { $0.url?.path == Places.home.path })
    }

    @Test func aFolderNotReadYetIsShownAndPlaceChecksReadsAllSix() async throws {
        let preferences = try Prefs.isolated()
        var asked: [String] = []
        let checks = PlaceChecks(preferences: preferences, visits: Frecency(preferences: preferences.defaults), workspace: NotificationCenter()) { paths in
            asked = paths
            return PlaceChecks.Snapshot()
        }
        #expect(Places.thisMacFolders(checks: checks).map(\.title) == Self.standard)
        checks.refresh()
        await checks.task?.value
        for name in Self.standard { #expect(asked.contains(Self.folder(name).path), "\(name)") }
    }

    @Test func turningItOnPutsThisMacAfterFrequentWithTheDisksAndOffPutsThemBack() async throws {
        let (sidebar, environment) = try await sidebar()
        defer { withExtendedLifetime(environment) {} }
        let tree = try TestTree("often/")
        environment.services.visits.record(tree.url("often"))
        sidebar.reload()
        let before = sidebar.sections.map(\.id)
        #expect(before.contains("frequent") && titles(of: "locations", in: sidebar)?.prefix(2) == ["Macintosh HD", "Backup"])

        environment.preferences.sidebarThisMac = true
        let ids = sidebar.sections.map(\.id)
        #expect(ids.firstIndex(of: "thisMac") == ids.firstIndex(of: "frequent").map { $0 + 1 })
        #expect(ids.filter { $0 != "thisMac" } == before)
        let everyRow = sidebar.sections.flatMap(\.items).map(\.title)
        #expect(everyRow.filter { $0 == "Macintosh HD" }.count == 1 && everyRow.filter { $0 == "Backup" }.count == 1)
        #expect(titles(of: "locations", in: sidebar) == [String(localized: "Trash", comment: "Sidebar item: the Trash")])

        environment.preferences.sidebarThisMac = false
        #expect(sidebar.sections.map(\.id) == before)
        #expect(titles(of: "locations", in: sidebar)?.prefix(2) == ["Macintosh HD", "Backup"])
        #expect(tree.snapshot() == ["often/"])
    }

    @Test func withDevicesSeparatedTheDisksStillShowOnceAndGoBackToDevices() async throws {
        let (sidebar, environment) = try await sidebar()
        defer { withExtendedLifetime(environment) {} }
        environment.preferences.sidebarSeparatesDevices = true
        environment.preferences.sidebarThisMac = true
        #expect(titles(of: "devices", in: sidebar) == nil)
        #expect(titles(of: "thisMac", in: sidebar)?.suffix(2) == ["Macintosh HD", "Backup"])
        #expect(titles(of: "locations", in: sidebar)?.contains("Macintosh HD") == false)
        environment.preferences.sidebarThisMac = false
        #expect(titles(of: "devices", in: sidebar) == ["Macintosh HD", "Backup"])
    }

    @Test func turningItOffRestoresTheSidebarExactlyAlsoTwice() async throws {
        let (sidebar, environment) = try await sidebar()
        defer { withExtendedLifetime(environment) {} }
        environment.preferences.favoritePaths = [Self.folder("Desktop").path]
        let off = record(sidebar)
        environment.preferences.sidebarThisMac = true
        let on = record(sidebar)
        #expect(on != off)
        environment.preferences.sidebarThisMac = false
        #expect(record(sidebar) == off)
        environment.preferences.sidebarThisMac = true
        #expect(record(sidebar) == on)
        environment.preferences.sidebarThisMac = false
        #expect(record(sidebar) == off)
    }

    @Test func aFolderShownInThisMacLeavesFrequentUntilItIsTurnedOff() async throws {
        let (sidebar, environment) = try await sidebar()
        defer { withExtendedLifetime(environment) {} }
        environment.services.visits.record(Self.folder("Documents"))
        sidebar.reload()
        #expect(titles(of: "frequent", in: sidebar) == ["Documents"])
        environment.preferences.sidebarThisMac = true
        #expect(titles(of: "frequent", in: sidebar) == nil)
        #expect(titles(of: "thisMac", in: sidebar)?.filter { $0 == "Documents" }.count == 1)
        environment.preferences.sidebarThisMac = false
        #expect(titles(of: "frequent", in: sidebar) == ["Documents"])
    }

    @Test func aWindowFollowsOnlyItsOwnSettingAndTheSettingIsKept() async throws {
        let center = NotificationCenter()
        let (first, one) = try await sidebar(preferences: Prefs.isolated(notifications: center))
        let (second, two) = try await sidebar(preferences: Prefs.isolated(notifications: center))
        defer { withExtendedLifetime((one, two)) {} }
        var notices = 0
        let observer = center.addObserver(forName: .sidebarThisMacChanged, object: one.preferences, queue: nil) { _ in
            MainActor.assumeIsolated { notices += 1 }
        }
        defer { center.removeObserver(observer) }
        let elsewhere = record(second)
        one.preferences.sidebarThisMac = true
        one.preferences.sidebarThisMac = true
        #expect(notices == 1)
        #expect(titles(of: "thisMac", in: first) != nil && record(second) == elsewhere)
        let reopened = Prefs(defaults: try #require(UserDefaults(suiteName: one.preferences.domainName)), domainName: one.preferences.domainName)
        #expect(reopened.sidebarThisMac && !two.preferences.sidebarThisMac)
    }

    @Test func aSavedSectionOrderGetsThisMacRightAfterFrequentAndKeepsWhereYouMovedIt() async throws {
        let (sidebar, environment) = try await sidebar()
        defer { withExtendedLifetime(environment) {} }
        let tree = try TestTree("often/")
        environment.services.visits.record(tree.url("often"))
        let preferences = environment.preferences
        preferences.sidebarSectionOrder = ["tags", "frequent", "locations"]
        preferences.sidebarThisMac = true
        #expect(Array(sidebar.sections.map(\.id).prefix(4)) == ["tags", "frequent", "thisMac", "locations"])
        preferences.sidebarSectionOrder = try #require(sidebar.layout.moving("thisMac", toGap: 0))
        preferences.sidebarThisMac = false
        preferences.sidebarThisMac = true
        #expect(sidebar.sections.first?.id == "thisMac")
        #expect(tree.snapshot() == ["often/"])
    }

    @Test func aFolderNotYetAFavoriteIsOfferedAndOneThatIsNeverMoves() async throws {
        let (sidebar, environment) = try await sidebar()
        defer { withExtendedLifetime(environment) {} }
        let desktop = Self.folder("Desktop")
        environment.preferences.favoritePaths = [desktop.path]
        environment.preferences.sidebarThisMac = true
        func menu(for item: SidebarItem) -> [String] {
            let menu = NSMenu()
            sidebar.updateMenu(menu, for: item)
            return menu.items.map(\.title)
        }
        let pictures = try row("Pictures", in: "thisMac", of: sidebar)
        #expect(sidebar.canAddToFavorites(pictures) && !sidebar.isFavorite(pictures))
        #expect(menu(for: pictures).contains(String(localized: "Add to Favorites")))
        #expect(sidebar.outlineView(sidebar.outline, pasteboardWriterForItem: pictures) != nil)

        let mine = try row("Desktop", in: "thisMac", of: sidebar)
        #expect(!sidebar.canAddToFavorites(mine) && !sidebar.isFavorite(mine))
        #expect(!menu(for: mine).contains(String(localized: "Add to Favorites")))
        #expect(!menu(for: mine).contains(String(localized: "Remove from Sidebar")))
        #expect(sidebar.outlineView(sidebar.outline, pasteboardWriterForItem: mine) == nil)
        // The favorite's own row still offers its removal.
        let favorite = try row("Desktop", in: "favorites", of: sidebar)
        #expect(menu(for: favorite).contains(String(localized: "Remove from Sidebar")))
        #expect(environment.preferences.favoritePaths == [desktop.path])
    }

    @Test func aThisMacFolderIsHiddenAndShownAgainOnItsOwn() async throws {
        let (sidebar, environment) = try await sidebar()
        defer { withExtendedLifetime(environment) {} }
        environment.preferences.sidebarThisMac = true
        let pictures = try row("Pictures", in: "thisMac", of: sidebar)
        let menu = NSMenu()
        sidebar.updateMenu(menu, for: pictures)
        let hide = try #require(menu.item(withTitle: String(localized: "Hide “\(pictures.title)”")))
        menu.performActionForItem(at: menu.index(of: hide))
        #expect(environment.preferences.hiddenSidebarItems == [SidebarItem.hideKey(forFolder: Self.folder("Pictures"))])
        #expect(titles(of: "thisMac", in: sidebar)?.contains("Pictures") == false)
        #expect(titles(of: "thisMac", in: sidebar)?.count == 7)
        #expect(sidebar.layout.hiddenRows.map(\.title) == ["Pictures"])
        environment.preferences.sidebarThisMac = false
        #expect(sidebar.layout.hiddenRows.isEmpty)
        environment.preferences.sidebarThisMac = true
        #expect(sidebar.layout.hiddenRows.map(\.title) == ["Pictures"])
        environment.preferences.hiddenSidebarItems = []
        #expect(titles(of: "thisMac", in: sidebar)?.contains("Pictures") == true)
    }

    @Test func aSelectedDiskOrFolderKeepsItsSectionAcrossRebuilds() async throws {
        let (sidebar, environment) = try await sidebar()
        defer { withExtendedLifetime(environment) {} }
        environment.preferences.favoritePaths = [Self.folder("Desktop").path]
        var navigations = 0
        sidebar.onSelect = { [weak sidebar] target in
            navigations += 1
            sidebar?.highlight(target)
        }
        func select(_ title: String, in id: String) throws {
            let index = sidebar.outline.row(forItem: try row(title, in: id, of: sidebar))
            try #require(index >= 0)
            sidebar.outline.selectRowIndexes([index], byExtendingSelection: false)
        }
        func selectedSection() -> String? {
            guard let item = sidebar.outline.item(atRow: sidebar.outline.selectedRow) else { return nil }
            return (sidebar.outline.parent(forItem: item) as? SidebarSection)?.id
        }
        environment.preferences.sidebarThisMac = true
        try select("Desktop", in: "thisMac")
        sidebar.reload()
        #expect(selectedSection() == "thisMac" && navigations == 1)

        environment.preferences.sidebarThisMac = false
        try select("Backup", in: "locations")
        #expect(navigations == 2)
        environment.preferences.sidebarThisMac = true
        #expect(selectedSection() == "thisMac")
        environment.preferences.sidebarThisMac = false
        #expect(selectedSection() == "locations" && navigations == 2)
    }

    @Test func collapsingThisMacIsRememberedAcrossRebuildsAndOffAndOn() async throws {
        let (sidebar, environment) = try await sidebar()
        defer { withExtendedLifetime(environment) {} }
        environment.preferences.sidebarThisMac = true
        let section = { try #require(sidebar.sections.first { $0.id == "thisMac" }) }
        #expect(sidebar.outline.isItemExpanded(try section()))
        sidebar.outline.collapseItem(try section())
        #expect(environment.preferences.collapsedSidebarSections == ["thisMac"])
        sidebar.reload()
        #expect(!sidebar.outline.isItemExpanded(try section()))
        environment.preferences.sidebarThisMac = false
        environment.preferences.sidebarThisMac = true
        #expect(!sidebar.outline.isItemExpanded(try section()))
        #expect(sidebar.sections.filter { $0.id != "thisMac" }.allSatisfy { sidebar.outline.isItemExpanded($0) })
    }

    @Test func theSettingIsOnTheGeneralPageAndIsFoundBySearch() {
        let entry = SettingsCatalog.entry(for: .sidebarThisMac)
        #expect(entry?.page == .general)
        #expect(entry?.title == String(localized: "This Mac in the sidebar"))
        #expect(SettingsCatalog.entries.filter { $0.id == .sidebarThisMac }.count == 1)
    }
}
