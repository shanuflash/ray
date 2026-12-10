// Which checks in checks.mjs a change can affect. `scripts/test.sh --changed` runs only those (boot, quit and
// restore always run). Keys are a path, a folder ending in "/", or "path#Section" for one `// MARK: Section` of a
// big file (`# MARK:` in a script; the lines from that mark to the next). Values are check names, "all", or [] (nothing beyond the unit
// tests, which always run).
//
// Anything without an entry runs the whole suite, so a missing entry costs time, never coverage. When you add a
// file, a MARK section or a check, add it here in the same change.

const pages = ["page-channel", "navigate", "target-blank", "window-open", "background-tab", "create-target",
  "activate-target", "page-closes-itself", "close-target"];
const permissions = ["permission", "permission-allow"];
// What pages ask beside permissions (PagePrompts.swift, CrashedPage.swift): app links, blocked pop-ups, a crashed or
// stuck page.
const pagePrompts = ["app-link-prompt", "popup-blocked", "crashed-page", "page-unresponsive"];
const commandBar = ["address-new-tab", "address-cancel", "bar-lists-tabs", "bar-switch-to-tab", "bar-history",
  "address-navigate", "address-javascript", "bar-one-row", "bar-search-suggestions", "bar-search-google", "bar-actions",
  "bar-ranking", "bar-sites", "bar-preconnect", "bar-arrow-fill", "tab-to-search", "bar-fills-rows", "bar-key-work", "settings-bar",
  "search-engine", "search-suggestions-off", "site-search", "bookmarks", "bar-address-return"];
const drag = ["sidebar-drops", "drag-click-selects", "drag-reorder", "drag-to-pin", "drag-to-favorite", "drag-pin-hint-gone",
  "drag-out-cancels", "drag-favorite-to-today", "multi-drag-stack"];
// Folders in Pinned and Today (Today's are Chrome tab groups), their icon and Change Icon.
const folders = ["folders", "folders-relaunch", "multi-select", "folder-create", "folder-toggle", "folder-rename", "folder-animation",
  "folder-drag-in", "folder-drag-folder", "folder-out-and-delete"];
// Spaces (Spaces.swift, SpaceSlide.swift, SpaceEditor.swift, `// MARK: Spaces` and the sections after it).
const spaceChecks = ["spaces", "spaces-migrate", "profiles", "space-background-open"];
// SidebarView's rows, tiles, the address field and the top row, and its sections (by their checks).
const sidebarRows = [...drag, ...folders, "screen-share", "tile-hover", "row-hover-close", "pinned-row-button", "favorites", "pin-unload-restore",
  "sidebar-toggle", "peek-zones", "window-lights", "page-toolbar", "clear", "downloads", "address-fragment", "tab-rename",
  "settings-sidebar-button", "settings-fade-unloaded", "row-menus", "icons-on-pixels", "tab-sound", "back-forward-list", "bookmarks", "tab-switch-cheap"];
const sidebarSpaces = [...spaceChecks, "row-menus", "sidebar-follows-active", "sidebar-resize"];
const sidebarFolderFold = ["folder-animation", "folder-toggle", "folder-rename", ...drag];
const sidebarFolderMotion = [...folders, ...drag, "tab-rename", "row-menus"];
const sidebarRowMenus = ["row-menus", "folders", "multi-select", "tab-rename"];
const sidebarSelection = [...folders, ...drag, "copy-url", "row-menus"];
const sidebarDragDrop = [...drag, "folder-drag-in", "folder-drag-folder", "folder-rename", "tab-rename", "settings-reorder-haptics"];
const sidebarDropsFrom = ["sidebar-drops", "drag-to-peek"];
const sidebarDropEdge = ["drag-to-peek"];
// The data panes' profile pop-up reaches every data pane.
const dataPanes = ["settings-passwords", "settings-autofill", "settings-extensions", "settings-privacy", "profiles"];
const sidebarMotion = ["sidebar-toggle", "peek-zones", "window-lights", "toggle-keeps-page-still", "sidebar-resize", "peek-dock",
  "sidebar-motion-cheap"];
const tabSwitchCost = ["tab-switch-cheap", "tab-switcher"];
const pageSurface = ["switch-back-latency", "switch-no-blank", "top-strip-click", "toggle-keeps-page-still", "activate-target",
  "sidebar-motion-cheap",
  "devtools-docked", "background-tab"];

const otherApps = ["open-from-other-apps", "open-from-other-apps-launch"];
// Tabs and sidebar, Appearance and Shortcuts rows with features of their own.
const settingFeatures = ["settings-appearance-mode", "settings-scroll-bars", "settings-page-address-bar",
  "settings-sidebar-button", "settings-fade-unloaded", "settings-reorder-haptics", "settings-undo-reopens"];
const settings = ["settings-window", "settings-catalog", "settings-minimal-url", "settings-loading-progress", "settings-theme",
  "settings-zoom", "settings-private-zoom", "settings-new-tab-position", "settings-recent-tab-cycling", "tab-switcher",
  "settings-shortcuts", "settings-shortcut-editor", "settings-routes", "settings-trimmed", "settings-persist", "settings-panes", "settings-search",
  "settings-bar", "settings-colours", ...settingFeatures,
  "search-engine", "search-suggestions-off", "site-search", "jumpcloud-relay"];
// Settings › General (SettingsGeneral.swift, CloseWarnings.swift): its pane, the two warnings and Start fresh.
settings.push("settings-general", "warn-before-quitting", "warn-before-closing-window");
settings.push("settings-privacy", "settings-extensions");
settings.push("settings-passwords", "settings-autofill", "password-prompt", "autofill-prompt");
// What a setting's value or its change notice reaches: the settings checks, the welcome (theme, keys), and the
// features they drive (address bar, loading, site controls' zoom reset, ⇧⌘C, ⌘S, menu keys in the command bar).
const settingReaders = [...settings, "onboarding", "page-toolbar", "page-loading", "load-sweep-once", "address-fragment",
  "site-controls", "copy-url", "sidebar-toggle", "page-commands", "bar-actions", "notes", "panels"];

export const areas = {
  // Central: windows, menus, key routing, saved state, the engine bridge.
  "Host/AppController.swift": "all",
  "Host/AppController.swift#Welcome again": ["onboarding"],
  // Which menu commands are enabled: the menu's keys and the command bar's action rows.
  "Host/AppController.swift#Menu validation": [...commandBar, "page-commands", "copy-url", "find-in-page", "site-controls",
    "settings-shortcuts", "clear", "folder-create", "pin-unload-restore"],
  "Host/MainMenu.swift": "all",
  "Host/Shortcuts.swift": "all",
  // Each menu command's key (defaults, the user's shortcuts, the ⇧⌘C and ⌘S switches) and the reserved keys.
  "Host/MenuShortcuts.swift": "all",
  // The setting's value (its text, Settings.json, validation): the settings checks and the editor's.
  "Host/MenuShortcuts.swift#Setting": [...settingReaders, "settings-shortcut-editor"],
  // What a command conflicts with: the editor's refusals and Replace.
  "Host/MenuShortcuts.swift#Who holds a key": ["settings-shortcut-editor", "settings-catalog"],
  "Host/MenuShortcuts.swift#Tests": ["settings-shortcut-editor", "settings-persist"],
  // Settings › Shortcuts' editor (its list, recording, conflicts, Reset All).
  "Host/SettingsShortcutEditor.swift": ["settings-shortcut-editor", "settings-shortcuts", "settings-panes", "settings-window",
    "settings-search", "settings-catalog", "settings-persist"],
  "Host/SidebarModel.swift": "all",
  "Host/SidebarUndo.swift": ["sidebar-undo", "spaces"],
  "Host/BrowserWindowController+TabHistory.swift#Sidebar undo": ["sidebar-undo", "settings-undo-reopens", "spaces", "pinned-row-button"],
  "Host/BrowserWindowController.swift#Sidebar undo state": ["sidebar-undo", "settings-undo-reopens", "spaces"],
  // What Sidebar.json keeps of an entry, its name and titles, and what the sidebar shows of it.
  "Host/SidebarModel.swift#Names and saved fields": [...pages, ...drag, ...commandBar, "tab-rename", "folder-create",
    "folder-rename", "favorites", "pin-unload-restore", "tile-hover", "clear", "reopen-closed-tab", "arc-import",
    "import-browser", "private-window", "close-last-window", "sidebar-undo", "folders", "row-menus"],
  // A tab opened behind (unseen), its opener, and when it was last used.
  "Host/SidebarModel.swift#Tab use": ["close-shows-last-used", "tab-switcher", "back-closes-link-tab", "background-tab", "bar-ranking"],
  // When a pinned tab or favorite counts as away from its page.
  "Host/SidebarModel.swift#Pinned page": ["pin-unload-restore", "reopen-closed-tab", "favorites", "row-menus"],
  // Duplicate's copy of an entry.
  "Host/SidebarModel.swift#Duplicate": ["row-menus"],
  // Today folders as Chrome tab groups (the engine's tab strip events, `ac_tabs_group`).
  "Host/Spaces.swift": [...spaceChecks, "settings-theme", "settings-colours", "import-browser"],
  "Host/SpaceSlide.swift": [...spaceChecks, "sidebar-follows-active", "icons-on-pixels"],
  "Host/SpaceEditor.swift": spaceChecks,
  "Host/SpaceCreate.swift": spaceChecks,
  "Host/Library.swift": ["library", "downloads", "download-held", "bookmarks"],
  "Host/ProfileCopy.swift": ["profiles"],
  "Host/ColorPad.swift": [...spaceChecks, "settings-colours", "settings-theme", "onboarding"],
  "Host/SettingsSpaces.swift": [...spaceChecks, "settings-window", "settings-panes", "settings-catalog", "settings-search"],
  "Host/SettingsProfiles.swift": dataPanes,
  "Host/BrowserWindowController+Spaces.swift#Spaces in Settings": spaceChecks,
  "Host/BrowserWindowController+Spaces.swift#Profiles": [...spaceChecks, "import-browser", "onboarding"],
  "Host/BrowserWindowController.swift#Profiles state": [...spaceChecks, "import-browser", "onboarding"],
  "Host/ArcIconNames.swift": ["import-browser", "onboarding"],
  "Host/BrowserWindowController+Spaces.swift#Spaces": [...spaceChecks, "little-ray"],
  "Host/BrowserWindowController.swift#Spaces state": [...spaceChecks, "little-ray"],
  "Host/BrowserWindowController+Spaces.swift#Space editor": spaceChecks,
  "Host/BrowserWindowController+Spaces.swift#Deleting a Space": [...spaceChecks, "reopen-closed-tab"],
  "Host/BrowserWindowController+Spaces.swift#Move to Space": [...spaceChecks, "row-menus"],
  "Host/BrowserWindowController+Testing.swift#Space tests": spaceChecks,
  "Host/SidebarView+Spaces.swift#Spaces": sidebarSpaces,
  "Host/SidebarView+Spaces.swift#Scroll per Space": sidebarSpaces,
  "Host/SidebarView+Spaces.swift": sidebarSpaces,
  "Host/SidebarView.swift#Spaces state": sidebarSpaces,
  "Host/TabGroups.swift": [...spaceChecks, ...folders, "extensions", "clear", "reopen-closed-tab"],
  // The folder icon's layers and Change Icon's panel.
  "Host/FolderIcon.swift": [...folders, ...drag, "row-menus"],
  "Host/TileSelection.swift": ["tile-hover", "favorites"],
  "Host/FolderIconPicker.swift": [...folders, "panels"],
  "Host/EngineCalls.swift": "all",
  "Host/TestEnvironment.swift": "all",
  // Test builds only: main-thread stalls in the state log.
  "Host/HangWatch.swift": ["long-session"],
  // Reading Sidebar.json and Settings.json at launch: a damaged file kept aside, the last good one loaded.
  "Host/SavedFile.swift": ["saved-files", "restore", "spaces-migrate"],
  // Colours only: the checks that read a colour or draw with it.
  "Host/ProfileColor.swift": ["page-loading", "site-controls", "tile-hover", "drag-to-favorite", "settings-theme", "settings-window",
    "settings-colours", "onboarding"],
  "Host/main.swift": "all",
  "Host/Bridging.h": "all",
  "Resources/": "all",
  // The page script: the page channel's hello and getDisplayMedia's way to Ray's picker.
  "Resources/page_script.js": [...pages, "screen-share"],
  "engine/": "all",
  // Tab-modal dialogs (print preview): where they sit and their corners.
  "engine/raycore/src/ray/core/ac_modal_dialog_host.mm": ["page-commands"],
  // A series line changes with its patch file, which has its own entry (or falls under engine/: all).
  "engine/patches/series": [],
  "engine/patches/chromium-web-dialog-rounded-corners.patch": ["page-commands"],
  "engine-ray/fixups/0004-dialogs-centred-and-rounded.patch": ["page-commands"],
  // The command bar's preconnect (ac_preconnect): a new engine call, nothing else in the engine changes.
  "engine/chromium/src/chrome/browser/ray/ac_preconnect.cc": ["bar-preconnect"],
  "engine-ray/fixups/0006-command-bar-preconnect.patch": ["bar-preconnect"],
  "engine-ray/": "all",
  "engine.lock": "all",
  "scripts/build-app.sh": "all",
  // Which certificate signs the apps (the checks run on the mock keychain; only updater-config reads the signature).
  "scripts/build-app.sh#Signing": ["updater-config"],
  "tools/": "all",
  // The pak tools only touch the engine's own pages: the rebranded About page, and the trimmed settings page.
  "tools/rebrand-pak.py": ["about-panel", "settings-trimmed"],
  "tools/trim-settings-pak.py": ["about-panel", "settings-trimmed"],
  "Branding/": ["about-panel"],
  // Self-update (Sparkle): the build's Info.plist keys, the embedded framework, and the updater staying off in tests.
  "Branding/sparkle-public-key.txt": ["updater-config"],
  "VERSION": ["updater-config", "about-panel"],
  "sparkle.lock": ["updater-config"],
  "scripts/fetch-sparkle.sh": ["updater-config"],

  // BrowserWindowController: by section. Lines outside them (properties, init) run everything.
  // A page in full screen: the window's chrome out of the way, Escape and a tab switch end it.
  "Host/BrowserWindowController.swift#Page full screen": ["page-fullscreen"],
  // The peeking sidebar's floating card (its corners, edge and shadow flatten as it docks).
  "Host/FloatingSidebarFrame.swift": ["peek-zones", "peek-dock", "drag-to-peek", "sidebar-toggle", "toggle-keeps-page-still"],
  // The launch's --keep-old-history (and the test switch that drops it).
  "Host/main.swift#History": ["keep-old-history"],
  // A page's sized pop-up in its own window (owner's pick B), Open as Tab, and the tabs it opens.
  "Host/PopupWindow.swift": ["popup-window", "window-open", "popup-blocked", "little-ray", "jumpcloud-relay"],
  "Host/BrowserWindowController+Page.swift#Pop-up windows": ["popup-window"],
  "Host/BrowserWindowController.swift#Pop-up windows state": ["popup-window"],
  // Links, files and text dropped on the sidebar, and ⌥-drag's copy.
  "Host/BrowserWindowController+SidebarLayout.swift#Drag to peek": ["drag-to-peek", "peek-zones", "peek-dock"],
  "Host/BrowserWindowController.swift#Drag to peek state": ["drag-to-peek", "peek-zones", "peek-dock"],
  "Host/BrowserWindowController+SidebarRows.swift#Sidebar drops": ["sidebar-undo", "sidebar-drops", "row-menus"],
  "Host/SidebarView+Drag.swift#Drops from elsewhere": sidebarDropsFrom,
  "Host/SidebarView.swift#Drops from elsewhere state": sidebarDropsFrom,
  "Host/SidebarView+Drag.swift#Drop edge": sidebarDropEdge,
  // Back closing a tab a link opened; ⌘-click and a middle click on Back and Forward.
  "Host/BrowserWindowController+TabHistory.swift#Back and forward": ["back-closes-link-tab", "back-forward-list", "navigate", "reopen-closed-tab"],
  "Host/SidebarView.swift#Active tab in view": ["sidebar-follows-active", "tab-switcher", "bar-switch-to-tab"],
  "Host/BrowserWindowController.swift#Layout": [...sidebarMotion, ...pageSurface, "page-toolbar", "site-controls", "page-fullscreen",
    "find-in-page", "copy-url", "notes", "crashed-page"],
  "Host/BrowserWindowController+Library.swift#Extensions and downloads": ["extensions", "extension-prompt", "downloads",
    "download-held", "download-insecure-blocked", "site-controls"],
  "Host/BrowserWindowController.swift#Extensions and downloads state": ["extensions", "extension-prompt", "downloads",
    "download-held", "download-insecure-blocked", "site-controls"],
  "Host/BrowserWindowController+Testing.swift#Test snapshots": ["folder-rename", "tile-hover", "bar-actions", "load-sweep-once"],
  "Host/BrowserWindowController+Import.swift#Arc import": ["arc-import", "import-browser"],
  "Host/BrowserWindowController.swift#Arc import state": ["arc-import", "import-browser"],
  "Host/BrowserWindowController+Import.swift#Browser import": ["import-browser", "arc-import", "onboarding", "tab-rename"],
  "Host/BrowserWindowController.swift#Browser import state": ["import-browser", "arc-import", "onboarding", "tab-rename"],
  "Host/BrowserWindowController+Import.swift#Onboarding": ["onboarding"],
  "Host/BrowserWindowController.swift#Onboarding state": ["onboarding"],
  "Host/BrowserWindowController+Overlays.swift#Permission prompts": permissions,
  "Host/BrowserWindowController.swift#Permission prompts state": permissions,
  "Host/BrowserWindowController+Overlays.swift#Password prompts": ["password-prompt", "autofill-prompt"],
  "Host/BrowserWindowController.swift#Password prompts state": ["password-prompt", "autofill-prompt"],
  "Host/BrowserWindowController+Overlays.swift#Autofill prompts": ["autofill-prompt", "password-prompt"],
  "Host/BrowserWindowController.swift#Autofill prompts state": ["autofill-prompt", "password-prompt"],
  "Host/BrowserWindowController+Overlays.swift#Page prompts": [...pagePrompts, "quit-with-downloads", "panels"],
  "Host/BrowserWindowController.swift#Page prompts state": [...pagePrompts, "quit-with-downloads", "panels"],
  "Host/BrowserWindowController+Overlays.swift#Panels": ["panels", "site-controls", "link-preview", "swipe-indicator", "screen-share"],
  "Host/BrowserWindowController.swift#Panels state": ["panels", "site-controls", "link-preview", "swipe-indicator", "screen-share"],
  // Screen sharing: the picker over the asking tab, the share note, the rows' marks and the shared page's ring.
  "Host/BrowserWindowController+Overlays.swift#Screen sharing": ["screen-share"],
  "Host/BrowserWindowController.swift#Screen sharing state": ["screen-share"],
  "Host/BrowserWindowController+Overlays.swift#Notes": ["notes", "copy-url", "page-commands", "find-in-page", "link-preview", "swipe-indicator"],
  "Host/BrowserWindowController.swift#Notes state": ["notes", "copy-url", "page-commands", "find-in-page", "link-preview", "swipe-indicator"],
  // The hovered link's address at the page's bottom left, and the engine's status text for it.
  "Host/BrowserWindowController+Overlays.swift#Link preview": ["link-preview", "notes"],
  "Host/BrowserWindowController.swift#Link preview state": ["link-preview", "notes"],
  "Host/BrowserWindowController+Overlays.swift#Swipe indicator": ["swipe-indicator"],
  "Host/BrowserWindowController.swift#Swipe indicator state": ["swipe-indicator"],
  // A tab's sound mark in the sidebar (rows and favorites) as its sound starts, stops or is muted.
  "Host/BrowserWindowController+SidebarRows.swift#Tab sound": ["tab-sound", "row-menus"],
  // Chrome's picture-in-picture window opening and closing, in the state log.
  "Host/BrowserWindowController+Page.swift#Picture in picture": ["auto-picture-in-picture"],
  "Host/BrowserWindowController.swift#Picture in picture state": ["auto-picture-in-picture"],
  // Back's and forward's history lists: the panel, the buttons' presses, going there.
  "Host/BrowserWindowController+TabHistory.swift#History list": ["back-forward-list", "panels"],
  "Host/BrowserWindowController.swift#History list state": ["back-forward-list", "panels"],
  "Host/BrowserWindowController+Overlays.swift#Find in page": ["find-in-page", "copy-url", "arc-daily-edges"],
  "Host/BrowserWindowController.swift#Find in page state": ["find-in-page", "copy-url"],
  "Host/BrowserWindowController+Overlays.swift#Site controls": ["panels", "site-controls", "extensions", "copy-url", "find-in-page", "settings-privacy"],
  "Host/BrowserWindowController.swift#Site controls state": ["panels", "site-controls", "extensions", "copy-url", "find-in-page", "settings-privacy"],
  "Host/BrowserWindowController.swift#Entries": "all",
  "Host/BrowserWindowController.swift#Closing": ["restore-tab-history", "arc-daily-edges", "multi-select", "close-last-window", "reopen-closed-tab", "close-shows-last-used",
    "settings-undo-reopens", "address-fragment", "page-commands", "bar-actions"],
  // What a row's menu items, close buttons and the `rowaction` test command do (pin, move, folders, close…).
  "Host/BrowserWindowController+SidebarRows.swift#Row actions": ["sidebar-undo", ...drag, ...folders, "row-menus", "favorites", "pin-unload-restore", "pinned-row-button",
    "tab-rename", "reopen-closed-tab", "tile-hover", "peek-zones", "clear", "copy-url", "bar-actions", "bar-ranking",
    "settings-fade-unloaded", "settings-new-tab-position", "warn-before-quitting"],
  // File › New Folder, ⌘D, Back to Pinned URL, Clear Today, tab cycling and ⌘1–9: the rest of Entries.
  "Host/BrowserWindowController+SidebarRows.swift#Sidebar commands": ["sidebar-undo", ...folders, "clear", "clear-today-keeps-current", "arc-keys", "peek-zones", "pin-unload-restore", "favorites",
    "settings-recent-tab-cycling", "settings-shortcut-editor", "folder-rename", "row-menus"],
  // Arc's ⌃Tab switcher: the walk, its panel and the page pictures.
  "Host/BrowserWindowController+TabHistory.swift#Tab switcher": ["settings-recent-tab-cycling", ...tabSwitchCost, "tab-pictures-dropped", "close-shows-last-used"],
  "Host/BrowserWindowController+TabHistory.swift#Saved history": ["restore-tab-history", "reopen-closed-tab"],
  "Host/BrowserWindowController+TabHistory.swift#Recently closed": ["sidebar-undo", "reopen-closed-tab", "tab-rename", "warn-before-quitting", "clear-today-keeps-current", "back-closes-link-tab"],
  // A tab's own name: Rename…, the double click, the test command's `rename` (folders too).
  "Host/BrowserWindowController+SidebarRows.swift#Tab names": ["sidebar-undo", "tab-rename", "folder-rename"],
  // The rows' menu items: Duplicate, Share Folder…, Edit Pinned Page.
  "Host/BrowserWindowController+SidebarRows.swift#Row menus": ["row-menus", "folders", "multi-select"],
  "Host/BrowserWindowController.swift#Row menus state": ["row-menus", "folders", "multi-select"],
  "Host/BrowserWindowController+SidebarLayout.swift#Page toolbar": ["pending-security", "pending-address", "page-toolbar", "address-fragment", "page-loading", "load-sweep-once", "site-controls",
    "sidebar-toggle", "settings-page-address-bar"],
  "Host/BrowserWindowController+SidebarLayout.swift#Sidebar visibility": [...sidebarMotion, "page-toolbar", "downloads", "drag-to-peek"],
  "Host/BrowserWindowController.swift#Sidebar visibility state": [...sidebarMotion, "page-toolbar", "downloads", "drag-to-peek"],
  // The sidebar's width: the strip on its edge, the drag and its rubber band, the remembered width.
  "Host/BrowserWindowController+SidebarLayout.swift#Sidebar width": sidebarMotion,
  "Host/BrowserWindowController.swift#Sidebar width state": sidebarMotion,
  "Host/SidebarResize.swift": ["sidebar-resize"],
  "Host/RaySettings.swift#Sidebar width": ["sidebar-resize"],
  "Host/BrowserWindowController+CommandBar.swift#Command bar": [...commandBar, "restore-tab-history", "arc-daily-edges", "copy-url", "onboarding", "tab-rename"],
  "Host/BrowserWindowController+CommandBar.swift#Preconnect": ["bar-preconnect"],
  "Host/BrowserWindowController.swift#Preconnect state": ["bar-preconnect"],
  "Host/BrowserWindowController.swift#Pages": pageSurface,
  "Host/BrowserWindowController.swift#SidebarViewDelegate": "all",
  "Host/BrowserWindowController.swift#RayCoreWindowDelegate": [...pages, "tab-pictures-dropped", "private-window", "close-last-window", "warn-before-closing-window",
    "close-shows-last-used", "back-closes-link-tab", "page-fullscreen",
    "crashed-page", "quit-with-downloads"],
  "Host/BrowserWindowController.swift#RayCoreTabDelegate": [...pages, ...permissions, "pending-address", "pending-security", "page-toolbar", "page-loading",
    "load-sweep-once", "site-controls", "find-in-page", "settings-zoom", "settings-routes", "settings-trimmed",
    "address-fragment", "jumpcloud-relay", "popup-blocked", "crashed-page"],
  "Host/BrowserWindowController+Page.swift#Settings": [...settings, "page-toolbar", "page-loading"],
  "Host/BrowserWindowController.swift#Settings state": [...settings, "page-toolbar", "page-loading"],
  "Host/BrowserWindowController+Page.swift#Page commands": ["page-commands"],
  "Host/BrowserWindowController.swift#Page commands state": ["page-commands"],
  "Host/BrowserWindowController+Page.swift#Page zoom": ["settings-zoom", "settings-private-zoom", "settings-window", "site-controls",
    "page-commands"],
  "Host/BrowserWindowController.swift#Page zoom state": ["settings-zoom", "settings-private-zoom", "settings-window", "site-controls",
    "page-commands"],
  "Host/BrowserWindowController+Testing.swift#State log": ["tab-pictures-dropped"],

  // The rest of SidebarView (rows, tiles, the address field, the top row): the sidebar's own checks.
  "Host/SidebarView.swift": sidebarRows,
  "Host/SidebarRowView.swift": sidebarRows,
  "Host/FavoriteTileView.swift": sidebarRows,
  "Host/SidebarChrome.swift": sidebarRows,
  "Host/SidebarSupport.swift": sidebarRows,
  "Host/SidebarView+FolderMotion.swift": [...new Set([...sidebarFolderMotion, ...sidebarFolderFold])],
  "Host/SidebarView+Drag.swift": [...new Set([...sidebarDragDrop, ...sidebarDropsFrom, ...sidebarDropEdge])],
  "Host/SidebarView+RowMenus.swift": [...new Set([...sidebarRowMenus, ...sidebarSelection])],
  "Host/SidebarView+FolderMotion.swift#Folder fold": sidebarFolderFold,
  "Host/SidebarView.swift#Folder fold state": sidebarFolderFold,
  // Also where Change Icon… points, and the inline field for Rename… and Edit Pinned Page › Edit….
  "Host/SidebarView+FolderMotion.swift#Folder motion": sidebarFolderMotion,
  "Host/SidebarView.swift#Folder motion state": sidebarFolderMotion,
  // Tabs', favorites' and folders' context menus (Arc's), and the test hooks that read and press them.
  "Host/BrowserWindowController+SidebarRows.swift#Folder icon": folders,
  "Host/BrowserWindowController.swift#Folder icon state": folders,
  "Host/BrowserWindowController+SidebarRows.swift#Selection": [...folders, ...drag, "copy-url", "row-menus", "multi-drag-stack"],
  "Host/SidebarView+RowMenus.swift#Row menus": sidebarRowMenus,
  "Host/SidebarView.swift#Row menus state": sidebarRowMenus,
  "Host/SidebarView+RowMenus.swift#Selection": sidebarSelection,
  "Host/SidebarView.swift#Selection state": sidebarSelection,
  // Also the rows' menus and the test hooks for renaming (the field, its Done button).
  "Host/SidebarView+Drag.swift#Drag and drop": sidebarDragDrop,
  "Host/SidebarView.swift#Drag and drop state": sidebarDragDrop,

  "Host/AddressInput.swift": ["pending-security", "pending-address", ...commandBar, "page-toolbar", "site-controls", "settings-routes", "settings-trimmed",
    "address-fragment", "settings-privacy", "settings-extensions"],
  // How the page address bar splits an address (lead, host, rest), and which URL a view-source: one is about.
  "Host/AddressInput.swift#Address display": ["address-fragment", "page-toolbar", "settings-minimal-url", "site-controls",
    "page-commands"],
  // The helpers that read what was typed: the command bar's.
  "Host/AddressInput.swift#Typed addresses": [...commandBar, "settings-routes"],
  // Which links and files from other apps Ray takes.
  "Host/AddressInput.swift#Opens from other apps": otherApps,
  // Which site search addresses Ray takes, and how a query goes into one.
  "Host/AddressInput.swift#Search templates": ["site-search", "search-engine", "bar-search-suggestions", "bar-search-google"],
  // Links and files from other apps (and the one that launched Ray), and where they open.
  "Host/LinksFromApps.swift": [...otherApps, "little-ray"],
  "Host/LittleRay.swift": ["little-ray", "spaces", "jumpcloud-relay"],
  "Host/RelayStrip.swift": ["little-ray", "jumpcloud-relay"],
  "Host/BrowserWindowController.swift#Links from other apps": otherApps,
  // The settings: storage and observers, and the catalog of what they are (each entry's window row and test command).
  "Host/RaySettings.swift": [...settingReaders, "undo-reopens-default-on"],
  "Host/SettingsCatalog.swift": settingReaders,
  // The Settings window: its frame and sidebar, the panes' layout, the pane-content registry and each pane's own
  // content, the controls (RaySwitch and the swatches are also the welcome's), the live pictures and search (whose
  // matches are also the command bar's "Settings: …" rows).
  "Host/SettingsWindow.swift": settings,
  "Host/SettingsPaneView.swift": settings,
  "Host/SettingsPanes.swift": settings,
  "Host/SettingsAppearance.swift": ["settings-panes", "settings-window", "settings-page-address-bar", "app-icon"],
  "Host/SettingsTabs.swift": ["settings-panes", "settings-window"],
  "Host/SettingsAbout.swift": ["settings-panes", "settings-search", "settings-general"],
  "Host/SettingsGeneral.swift": ["little-ray", "settings-general", "settings-panes", "settings-search", "warn-before-quitting", "updater-config",
    "default-browser-ask", "onboarding"],
  "Host/CloseWarnings.swift": ["panels", "warn-before-quitting", "warn-before-closing-window", "close-last-window", "private-window",
    "quit-with-downloads"],
  // Settings › Privacy and Settings › Extensions, over the engine's data calls, and the pieces they share.
  "Host/SettingsPrivacy.swift": ["settings-privacy", "settings-panes", "settings-search", "site-controls"],
  "Host/SettingsExtensions.swift": ["settings-extensions", "settings-panes", "settings-search", "extensions"],
  "Host/SettingsDataRows.swift": ["settings-privacy", "settings-extensions", "settings-autofill", "autofill-prompt"],
  // Settings › Passwords and › Autofill (on the engine's ac_passwords_* and ac_autofill_*), and their shared pieces.
  "Host/SettingsPasswords.swift": ["settings-passwords", "settings-panes", "settings-search", "jumpcloud-relay", "password-prompt"],
  "Host/SettingsAutofill.swift": ["settings-autofill", "settings-panes", "settings-search", "autofill-prompt"],
  // Its stack also holds a group's live picture over its rows.
  "Host/SettingsDataViews.swift": ["settings-passwords", "settings-autofill", "settings-panes", "settings-window"],
  // Settings › Search: its rows and controls, and the engines and site searches the command bar searches with.
  "Host/SettingsSearchPane.swift": ["search-engine", "search-suggestions-off", "site-search", "settings-catalog", "settings-panes",
    "settings-window", "settings-search", "settings-bar", "settings-persist"],
  "Host/SearchEngines.swift": [...commandBar, "settings-catalog", "private-window"],
  // JumpCloud Go through Chrome: the login pages, Chrome's pipe, the cookies (tests/ has its Chrome stand-in), and
  // Passwords' setup row.
  "Host/JumpCloudRelay.swift": ["jumpcloud-relay"],
  "Host/JumpCloudLogin.swift": ["jumpcloud-relay"],
  "Host/RelayChrome.swift": ["jumpcloud-relay"],
  "Host/SettingsJumpCloud.swift": ["settings-panes", "settings-search", "jumpcloud-relay"],
  "tests/jumpcloud-chrome-standin.mjs": ["jumpcloud-relay"],
  "Host/TestCommands.swift#JumpCloud relay": ["jumpcloud-relay"],
  "Host/SettingsControls.swift": [...settings, "onboarding"],
  "Host/MiniRayWindow.swift": ["settings-panes", "settings-window"],
  "Host/SettingsSearch.swift": [...settings, ...commandBar],
  "Host/ArcImport.swift": ["arc-import", "import-browser"],
  // The first run's welcome and File › Import from Browser… (on the fake importer).
  "Host/Onboarding.swift": ["onboarding"],
  "Host/RaySettings.swift#Onboarding": ["onboarding"],
  // Asking to be the default browser: the launch note's rules, and the onboarding's step that counts as an ask.
  "Host/DefaultBrowserAsk.swift": ["default-browser-ask", "onboarding"],
  "Host/RaySettings.swift#Default browser ask": ["default-browser-ask", "onboarding"],
  // The settings in the state log: the checks that compare them (the restore check reads them after settings-persist).
  "Host/RaySettings.swift#State log": [...settings, "onboarding"],
  "Host/CommandBarView.swift": commandBar,
  "Host/Suggestions.swift": [...commandBar, "tab-rename"],
  // The command bar's action rows: menu commands by name (they run through the menu's own validation and selectors).
  "Host/BarActions.swift": [...commandBar, "page-commands", "copy-url"],
  "Host/Downloads.swift": ["downloads", "download-held", "download-insecure-blocked", "bookmarks"],
  // Bookmarks: the store and the menu bar's menu, the panel, and the window's part (open, pin, Open All, ⌘D's twin).
  "Host/Bookmarks.swift": ["bookmarks"],
  "Host/BookmarksPanel.swift": ["bookmarks"],
  "Host/BrowserWindowController+Library.swift#Bookmarks": ["bookmarks", "library"],
  "Host/BrowserWindowController.swift#Bookmarks state": ["bookmarks", "library"],
  "Host/BrowserWindowController+Library.swift#Library": ["library", "downloads", "bookmarks"],
  "Host/BrowserWindowController.swift#Library state": ["library", "downloads", "bookmarks"],
  "Host/Extensions.swift": ["extensions", "extension-prompt", "extension-crx-drop", "site-controls", "panels"],
  "Host/FindBar.swift": ["find-in-page", "notes"],
  // Which page the engine is told the user sees (`noteShown(byHost:)`): automatic picture in picture and the
  // permission prompts follow it.
  "Host/PageContainerView.swift": [...pageSurface, ...permissions, "auto-picture-in-picture"],
  "Host/PageContainerView.swift#Window sight": [...permissions, "auto-picture-in-picture", "switch-no-blank"],
  // Settings › Tabs › Automatic Picture in Picture: the engine's switch, and the engine feature main.swift passes.
  "Host/AutoPictureInPicture.swift": ["auto-picture-in-picture", "settings-panes"],
  // The section runs to the end of the file (the launch's last lines, which change rarely).
  "Host/main.swift#Picture in picture": ["auto-picture-in-picture"],
  "Host/main.swift#Profile defaults": ["third-party-cookies"],
  // When a page that was just shown has drawn (the tab switch holds the page left until then).
  "Host/PageFrameWatch.swift": pageSurface,
  "Host/PageToolbar.swift": ["address-not-clipped", "pending-security", "pending-address", "new-tab-sweep", "page-toolbar", "address-fragment", "settings-minimal-url", "page-loading", "load-sweep-once", "site-controls", "sidebar-toggle", "sidebar-motion-cheap",
    "top-strip-click", "settings-sidebar-button"],
  // Which loads the address field sweeps for.
  "Host/LoadSweep.swift": ["new-tab-sweep", "page-loading", "load-sweep-once", "settings-loading-progress", "page-toolbar", "back-forward-list"],
  "Host/LinkPreview.swift": ["link-preview"],
  "Host/HistoryList.swift": ["back-forward-list"],
  // The back/forward swipe's chip, and the hook on Chrome's own overlay.
  "Host/SwipeIndicator.swift": ["swipe-indicator"],
  "Host/PermissionPrompt.swift": [...permissions, "password-prompt", "autofill-prompt"],
  // "Save password?" (its panel, the setting that drives Chrome's switch) and the fill dropdown's report.
  "Host/PasswordPrompt.swift": ["password-prompt", "autofill-prompt", "panels"],
  // "Save address?", "Update address?", "Save card?" (the password prompt's card) and the switches behind them.
  "Host/AutofillPrompt.swift": ["autofill-prompt", "password-prompt"],
  "Host/PagePrompts.swift": ["app-link-prompt", "popup-blocked", "page-unresponsive", "panels", "notes"],
  "Host/CrashedPage.swift": ["crashed-page", "page-unresponsive"],
  // Screen sharing (ScreenShare.swift: live shares, Chrome's bar, the note, ring and marks; SharePicker.swift: the
  // picker and its sources).
  "Host/ScreenShare.swift": ["screen-share", "notes", "surfaces-snap"],
  "Host/SharePicker.swift": ["screen-share", "panels", "surfaces-snap"],
  "Host/SiteControls.swift": ["panels", "site-controls", "extensions", "settings-privacy"],
  "Host/Spring.swift": [...sidebarMotion, "drag-reorder"],
  "Host/TabSwitcher.swift": ["settings-recent-tab-cycling", ...tabSwitchCost, "tab-pictures-dropped"],
  "Host/Notes.swift": ["notes", "copy-url", "page-commands", "find-in-page", "jumpcloud-relay", "link-preview", "default-browser-ask",
    "screen-share"],
  "Host/NoteView.swift": ["notes", "copy-url", "page-commands", "find-in-page", "jumpcloud-relay", "link-preview", "default-browser-ask",
    "screen-share"],
  "Host/NoteParts.swift": ["notes", "copy-url", "page-commands", "find-in-page", "jumpcloud-relay", "link-preview", "default-browser-ask",
    "screen-share"],
  "Host/Panels.swift": ["panels", "site-controls", "link-preview", "back-forward-list", "extensions", "extension-prompt", "settings-privacy", "warn-before-quitting", "warn-before-closing-window", ...folders],
  "Host/Surface.swift": ["surfaces-snap", "panels", "notes", "site-controls", "permission", "permission-allow", "downloads"],
  "Host/Updater.swift": ["updater-config", "settings-general"],
  // ⇧⌘T and History › Recently Closed.
  "Host/ClosedTabs.swift": ["sidebar-undo", "reopen-closed-tab", "tab-rename", "clear-today-keeps-current"],
  // ⌘Z: Edit › Undo, or reopening a closed tab outside text.
  "Host/ClosedTabs.swift#Undo close tab": ["sidebar-undo", "settings-undo-reopens", "reopen-closed-tab", "settings-shortcuts"],
  // Light or dark for Ray's windows, and the scroll bars pages are told to draw.
  "Host/AppLook.swift": ["settings-appearance-mode", "settings-scroll-bars", "settings-panes", "settings-window", "app-icon"],
  // The app icon: the setting's control, its application, the Dock tile plug-in and the alternates the build exports.
  "Host/AppIcon.swift": ["app-icon", "stingray-icon-default", "settings-catalog", "settings-window", "settings-panes", "settings-appearance-mode"],
  "Host/AppIconCanvas.swift": ["app-icon"],
  "DockTile/": ["app-icon"],
  "Host/BundleRename.swift": ["bundle-rename"],
  "Branding/Ray.icon/": ["app-icon", "about-panel"],
  "Branding/alternates/": ["app-icon"],
  "Host/SafeStorage.swift": ["safe-storage-migration"],
  // Chrome's third-party cookie default written into the profile before the engine starts.
  "Host/ProfileDefaults.swift": ["third-party-cookies"],
  "Host/WindowDragArea.swift": ["top-strip-click", "window-lights", "drag-click-selects"],
  // Test hooks: the feature's own files bring in its checks.
  "Host/TestCommands.swift#Settings": [...settings, "onboarding"],
  "Host/TestCommands.swift#Bookmarks": ["bookmarks"],
  "Host/TestCommands.swift": ["closed-log-pipe", "pinned-row-button", "little-ray", "extension-crx-drop", "memory-saver-default", "screen-share", "site-search", "search-engine", "folder-rename", "tile-hover", "icons-on-pixels", "import-browser", "onboarding", "bar-actions", "load-sweep-once",
    "reopen-closed-tab", "close-last-window", ...otherApps, "switch-no-blank", "tab-rename", "settings-general",
    "warn-before-quitting", "warn-before-closing-window", "settings-undo-reopens", "settings-shortcut-editor", "notes",
    "row-menus", "multi-select", "folders", "password-prompt", "autofill-prompt", "link-preview", "tab-sound", "back-forward-list",
    "auto-picture-in-picture", "swipe-indicator"],

  // Nothing to run beyond the unit tests.
  "tests/AddressInputTests.swift": [],
  "tests/SafeStorageTests.swift": [],
  "tests/ProfileDefaultsTests.swift": [],
  // The importer's own tests (swift test) cover its readers; import-browser runs it end to end in the app, and
  // onboarding drives its screens on the importer's fixtures.
  "Importer/": ["import-browser", "onboarding", "jumpcloud-relay"],
  "Importer/Tests/": [],
  "Host/ImportSession.swift": ["import-browser", "onboarding"],
  "Host/ImportWriter.swift": ["import-browser", "onboarding"],
  "tests/affected.mjs": [],
  "tests/changed.mjs": [],
  // The perf harness measures; it changes no check.
  "tests/perf.mjs": [],
  "tests/perf-rusage.py": [],
  "scripts/test.sh": [],
  "scripts/relaunch.sh": [],
  "scripts/release.sh": [],
  // Release-only: the DMG and the Homebrew cask (no check runs them; release.sh and make-dmg.sh verify their output).
  "scripts/make-dmg.sh": [],
  "scripts/ray-cask.rb": [],
  "tools/dmg-window.swift": [],
  "scripts/run-hidden.sh": [],
  "scripts/fetch-engine.sh": [],
  "CLAUDE.md": [],
  "PLAN.md": [],
  "README.md": [],
  "docs/": [],
  "NOTICE": [],
  "LICENSE": [],
  "LICENSE.Apache-2.0": [],
  ".gitignore": [],
  // tests/checks.mjs is handled in changed.mjs: the checks whose bodies changed, or all if shared code changed.
};

// Checks that build on what an earlier check left (the folder checks use the folder folder-create makes): selecting
// one also runs these, in suite order.
export const needs = {
  "folder-toggle": ["folder-create"],
  // Its double click starts on an open folder, as folder-toggle leaves it.
  "folder-rename": ["folder-create", "folder-toggle"],
  "folder-animation": ["folder-create"],
  "folder-drag-in": ["folder-create"],
  "folder-drag-folder": ["folder-create"],
  "folder-out-and-delete": ["folder-create"],
  "drag-to-favorite": ["drag-click-selects", "drag-reorder", "drag-to-pin"],
  // It clicks a link on /a, which these open and load.
  "background-tab": ["page-channel", "navigate"],
};
