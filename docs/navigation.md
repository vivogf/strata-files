# Pointer navigation

Strata uses mouse side buttons 3 and 4 for Back and Forward. They act on the pane under the pointer and give that
pane keyboard focus. Primary, secondary and middle clicks keep their normal behavior. Events stay within the
browser window; the app installs no global event monitor and needs no Accessibility permission for this feature.

Page-swipe gestures use macOS's own swipe tracking and the setting in System Settings. Horizontal scrolling in
Columns and Gallery keeps its existing meaning. Discrete page-swipe events and mouse buttons can still navigate
those views. Swipe directions mirror the window's layout direction.

A fluid swipe captures its pane and navigation revisions. Starting another folder open, changing the location or
view, removing that pane, closing the window, losing key status or cancelling the gesture prevents a late commit.
The gesture commits only once, after AppKit settles the swipe. Editable text keeps its scrolling and editing.

Headless tests send private synthetic mouse events directly to unshown browser windows, never to the system event
queue. They exercise both panes in all five views and control swipe completions to cover stale and cancelled work,
right-to-left layout and teardown. Hardware gesture feel and native animation still need a manual check on a
trackpad or Magic Mouse; these tests do not simulate physical touches.

# The address row

With Settings ▸ General ▸ Coming from Windows ▸ Tabs above the address bar on, the toolbar is hidden. The window
shows its tab bar at the top, even with one tab, and an address row at the top of the file area: Back, Forward, Up,
the path, search and Transfers. The buttons send the same commands as Go ▸ Back, Forward and Enclosing Folder and are
dimmed when those are. ⌘L and Go to Folder (⌘⇧G) edit the row's path, unless Dual Pane shows each pane's own path bar
(Address bar in each pane), where they edit the focused pane's. ⌘F goes to the row's search field. Neither shows the
toolbar. New tabs, Workspaces and full screen keep the layout. `WindowChromeLayout` decides it.
