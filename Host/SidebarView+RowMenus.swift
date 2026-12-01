import AppKit

extension SidebarView {
  // MARK: Selection


  func isSelected(_ entry: SidebarEntry) -> Bool {
    entry === active || selection.contains { $0 === entry }
  }

  /// ⌘-click adds or takes out a tab (the active one counts as picked), ⇧-click picks the shown tabs from the anchor to it.
  /// Neither switches tabs. Returns whether the click was one of those.
  @discardableResult
  func select(_ entry: SidebarEntry, with flags: NSEvent.ModifierFlags) -> Bool {
    let flags = flags.intersection([.command, .shift])
    guard !flags.isEmpty, !entry.isFolder, entry.kind != .favorite else { return false }
    let tabs = (visibleTree(pinned, without: nil) + visibleTree(today, without: nil)).map(\.entry).filter { !$0.isFolder }
    var picked = selection.isEmpty ? [active].compactMap { $0 }.filter { a in tabs.contains { $0 === a } } : selection
    if flags.contains(.shift) {
      let anchor = selectionAnchor.flatMap { a in tabs.firstIndex { $0 === a } }
        ?? active.flatMap { a in tabs.firstIndex { $0 === a } } ?? 0
      guard let to = tabs.firstIndex(where: { $0 === entry }) else { return true }
      let range = Array(tabs[min(anchor, to)...max(anchor, to)])
      picked = flags.contains(.command) ? picked + range.filter { r in !picked.contains { $0 === r } } : range
    } else if let at = picked.firstIndex(where: { $0 === entry }) {
      picked.remove(at: at)
      selectionAnchor = entry
    } else {
      picked.append(entry)
      selectionAnchor = entry
    }
    selection = tabs.filter { t in picked.contains { $0 === t } }
    if selection.count < 2 { selection = [] }
    showSelection()
    return true
  }

  func clearSelection() {
    selectionAnchor = nil
    guard !selection.isEmpty else { return }
    selection = []
    showSelection()
  }

  private func showSelection() {
    for (row, entry) in zip(pinnedRows + todayRows, pinned + today) where !entry.isFolder {
      row.setSelected(isSelected(entry))
    }
    delegate?.sidebarSelectionChanged(self)
  }

  /// The menu for a right-click on one of several selected tabs: what applies to all of them, in the single tab's menu's
  /// order.
  private func selectionMenu(_ entries: [SidebarEntry]) -> NSMenu {
    let menu = NSMenu()
    func item(_ title: String, _ action: SidebarRowAction) -> NSMenuItem {
      let item = NSMenuItem(title: title, action: #selector(selectionAction(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = SelectionChoice(action: action, entries: entries)
      return item
    }
    let count = entries.count
    let copy = item("Copy \(count) Links", .copyLinks)
    copyLinkKey(copy)
    menu.addItem(copy)
    menu.addItem(.separator())
    menu.addItem(item("New Folder with \(count) Tabs", .newFolder))
    menu.addItem(item("Duplicate \(count) Tabs", .duplicate))
    let move = NSMenuItem(title: "Move to", action: nil, keyEquivalent: "")
    move.submenu = moveMenu(for: entries, item)
    menu.addItem(move)
    menu.addItem(.separator())
    menu.addItem(item("Close \(count) Tabs", .close))
    return menu
  }

  @objc private func selectionAction(_ item: NSMenuItem) {
    guard let choice = item.representedObject as? SelectionChoice else { return }
    clearSelection()
    delegate?.sidebar(self, perform: choice.action, onAll: choice.entries)
  }

  // MARK: Row menus

  /// A row's menu: the link (Copy Link, Share), the row itself (icon, name, sound, its pinned page), copies and moves
  /// (Duplicate, Move to), then what removes it. A folder's: Share Folder…, what it holds, its look, Duplicate and Move to,
  /// Delete. Ray's own items: Add to Favorites by Duplicate, Close Tab under Remove Pin, Colour by Rename (Today folders
  /// are Chrome tab groups), New Tab in Folder and Close Tabs on Today folders.
  func menu(for entry: SidebarEntry) -> NSMenu {
    if selection.count > 1, selection.contains(where: { $0 === entry }) { return selectionMenu(selection) }
    let menu = NSMenu()
    menu.autoenablesItems = false
    func item(_ title: String, _ action: SidebarRowAction, enabled: Bool = true) -> NSMenuItem {
      let item = NSMenuItem(title: title, action: #selector(menuAction(_:)), keyEquivalent: "")
      item.target = self
      item.isEnabled = enabled
      item.representedObject = RowMenuChoice(action: action, entry: entry)
      return item
    }
    @discardableResult
    func add(_ title: String, _ action: SidebarRowAction, enabled: Bool = true) -> NSMenuItem {
      let made = item(title, action, enabled: enabled)
      menu.addItem(made)
      return made
    }
    func addSubmenu(_ title: String, _ submenu: NSMenu) {
      let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
      holder.submenu = submenu
      menu.addItem(holder)
    }
    func addMove() { addSubmenu("Move to", moveMenu(for: [entry]) { item($0, $1) }) }

    if entry.isFolder {
      let inToday = today.contains { $0 === entry }
      let links = contents(of: entry).filter { !$0.isFolder && !$0.currentURL.isEmpty }
      add("Share Folder…", .shareFolder, enabled: !links.isEmpty)
      menu.addItem(.separator())
      if inToday { add("New Tab in Folder", .newTabInFolder) } else { add("New Nested Folder…", .newNestedFolder) }
      add("Copy All Links", .copyLinks, enabled: !links.isEmpty)
      menu.addItem(.separator())
      add("Change Icon…", .changeIcon)
      add("Rename…", .renameFolder)
      let colours = NSMenu()
      for color in [nil] + FolderLook.colors.map(Optional.some) {
        let choice = item(FolderLook.title(color), .setColor(color))
        choice.image = FolderLook.swatch(color)
        choice.state = entry.color == color ? .on : .off
        colours.addItem(choice)
      }
      addSubmenu("Colour", colours)
      menu.addItem(.separator())
      add("Duplicate", .duplicate)
      addMove()
      menu.addItem(.separator())
      if inToday { add("Close Tabs", .closeFolderTabs) }
      add("Delete", .deleteFolder)
      return menu
    }

    let copy = add("Copy Link", .copyLinks, enabled: !entry.currentURL.isEmpty)
    copyLinkKey(copy)
    menu.addItem(shareItem(for: [entry]))
    menu.addItem(.separator())
    add("Change Icon…", .changeIcon)
    add("Rename…", .renameFolder)
    if entry.customTitle != nil {
      let item = NSMenuItem(title: "Use Page Title", action: #selector(usePageTitle(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = entry
      menu.addItem(item)
    }
    // Mute is greyed while the tab is silent, Unmute while it's muted.
    let muted = entry.isLive && entry.tab?.muted == true
    add(muted ? "Unmute" : "Mute", .toggleMute, enabled: muted || entry.isLive && entry.tab?.audible == true)
    if entry.kind != .today {
      let word = entry.kind == .favorite ? "Favorite" : "Pinned"
      let page = NSMenu()
      page.autoenablesItems = false
      if entry.isAwayFromPinned { page.addItem(item("Back to \(word) URL", .backToPinned)) }
      page.addItem(item("Replace \(word) URL with Current", .replacePinnedURL,
                        enabled: entry.isLive && !entry.currentURL.isEmpty && entry.currentURL != entry.pinnedURL))
      page.addItem(item("Edit…", .editPinnedURL))
      addSubmenu("Edit \(word) Page", page)
    }
    menu.addItem(.separator())
    add("Duplicate", .duplicate)
    if entry.kind != .favorite { add("Add to Favorites", .addToFavorites) }
    addMove()
    menu.addItem(.separator())
    switch entry.kind {
    case .pinned:
      add("Remove Pin", .unpin)
      if entry.isLive { add("Close Tab", .unload) }
    case .favorite:
      add("Remove from Favorites", .removeFromFavorites)
      if entry.isLive { add("Close Tab", .unload) }
    default:
      add("Close Tab", .close)
    }
    return menu
  }

  /// Copy Link answers to Copy URL's key as the main menu has it now.
  private func copyLinkKey(_ item: NSMenuItem) {
    guard let main = MenuShortcuts.command("copyURL")?.item else { return }
    item.keyEquivalent = main.keyEquivalent
    item.keyEquivalentModifierMask = main.keyEquivalentModifierMask
  }

  private func shareItem(for entries: [SidebarEntry]) -> NSMenuItem {
    let urls = entries.compactMap { URL(string: $0.currentURL) }.filter { $0.scheme != nil }
    guard !urls.isEmpty else {
      let item = NSMenuItem(title: "Share", action: nil, keyEquivalent: "")
      item.isEnabled = false
      return item
    }
    let item = NSSharingServicePicker(items: urls).standardShareMenuItem
    item.title = "Share"
    return item
  }

  /// Move to ›: Pinned and Today (each unless it's already there, at the top), a new folder (tabs), then every folder it
  /// can go into, Today's then the pinned ones with nested ones indented.
  private func moveMenu(for entries: [SidebarEntry], _ item: (String, SidebarRowAction) -> NSMenuItem) -> NSMenu {
    let menu = NSMenu()
    let single = entries.count == 1 ? entries[0] : nil
    let folder = single?.isFolder == true
    let topPinned = single.map { one in one.parentID == nil && pinned.contains { $0 === one } } ?? false
    let topToday = single.map { one in one.parentID == nil && today.contains { $0 === one } } ?? false
    if !topPinned {
      menu.addItem(item("Pinned", .moveToPinned))
    }
    if !topToday {
      menu.addItem(item("Today", .moveToToday))
    }
    if single != nil, !folder { menu.addItem(item("New Folder", .newFolder)) }
    // Today folders are one level: only tabs go into one.
    let todayChoices = folder ? [] : today.filter { $0.isFolder && $0.id != single?.parentID }
    let pinnedChoices = pinned.filter { candidate in
      candidate.isFolder && candidate.id != single?.parentID
        && single.map { $0 !== candidate && !isInside(candidate, $0) } ?? true
    }
    let sections = [("Today", todayChoices), ("Pinned", pinnedChoices)].filter { !$0.1.isEmpty }
    defer {
      let others = spaceChoices(item, for: entries)
      if !others.isEmpty {
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Spaces"))
        others.forEach(menu.addItem)
      }
    }
    for (name, choices) in sections {
      menu.addItem(.separator())
      if sections.count > 1 { menu.addItem(.sectionHeader(title: name)) }
      for choice in choices {
        let made = item(folderName(choice), .moveToFolder(choice.id))
        made.image = FolderLook.swatch(choice.color)
        made.indentationLevel = min(depthOf(choice), 8)
        menu.addItem(made)
      }
    }
    return menu
  }

  private func contents(of folder: SidebarEntry) -> [SidebarEntry] {
    (today.contains { $0 === folder } ? today : pinned).filter { isInside($0, folder) }
  }

  @objc private func usePageTitle(_ item: NSMenuItem) {
    guard let entry = item.representedObject as? SidebarEntry else { return }
    delegate?.sidebar(self, name: entry, as: "")
  }

  /// The titles of an entry's context menu, separators as "-", a submenu's after its title as "a > b|c", a greyed item with
  /// "~" before it, an item's key after it in brackets ("Copy Link [shift+cmd+c]").
  func debugMenuTitles(for entry: SidebarEntry) -> [String] {
    func title(_ item: NSMenuItem) -> String {
      if item.isSeparatorItem { return "-" }
      var text = (item.isEnabled ? "" : "~") + item.title
      if let key = KeyCombo(item: item) { text += " [\(key.text)]" }
      return text
    }
    return menu(for: entry).items.map { item in
      guard let sub = item.submenu, item.title != "Share" else { return title(item) }
      return title(item) + " > " + sub.items.map(title).joined(separator: "|")
    }
  }

  /// What a context menu item does, as choosing it would (a submenu's item as "Move to > Today"). Returns whether there was
  /// such an item.
  func debugPressMenuItem(_ path: String, for entry: SidebarEntry) -> Bool {
    var items = menu(for: entry).items
    var found: NSMenuItem?
    for part in path.components(separatedBy: " > ") {
      guard let item = items.first(where: { $0.title == part && !$0.isSeparatorItem }) else { return false }
      found = item
      items = item.submenu?.items ?? []
    }
    guard let found, found.isEnabled, let action = found.action, found.submenu == nil else { return false }
    return NSApp.sendAction(action, to: found.target, from: found)
  }

  /// A folder's name as rows and menus show it: an unnamed one (a tab group an extension didn't name) by its tabs.
  func folderName(_ folder: SidebarEntry) -> String {
    if !folder.title.isEmpty { return folder.title }
    let count = (pinned + today).filter { $0.parentID == folder.id && !$0.isFolder }.count
    return count == 1 ? "1 tab" : "\(count) tabs"
  }

  @objc private func menuAction(_ item: NSMenuItem) {
    guard let choice = item.representedObject as? RowMenuChoice else { return }
    if case .renameFolder = choice.action {
      beginRename(choice.entry)
      return
    }
    delegate?.sidebar(self, perform: choice.action, on: choice.entry)
  }

  private func depthOf(_ entry: SidebarEntry) -> Int {
    let list = today.contains { $0 === entry } ? today : pinned
    var depth = 0
    var parent = entry.parentID
    while let id = parent, let folder = list.first(where: { $0.id == id }), depth < 64 {
      depth += 1
      parent = folder.parentID
    }
    return depth
  }

  @objc func toggle() { delegate?.sidebarToggle(self) }
  @objc func back() { delegate?.sidebarBack(self) }
  @objc func forward() { delegate?.sidebarForward(self) }
  @objc func reload() { delegate?.sidebarReload(self) }
  @objc func showDownloads() { delegate?.sidebarDownloads(self, anchor: downloadsButton) }

  /// The downloads button is always in the footer; while files are coming in, a ring around it fills with their progress.
  func setDownloads(progress: Double?) {
    downloadsRing.strokeColor = ProfileColor.accent.cgColor
    downloadsRing.isHidden = progress == nil
    downloadsRing.strokeEnd = CGFloat(progress ?? 0)
  }

  var downloadsAnchor: NSView { downloadsButton }
  func historyButton(forward: Bool) -> HistoryButton? { (forward ? forwardButton : backButton) as? HistoryButton }

  var bookmarksAnchor: NSView { downloadsButton }
  var spaceDockOffset: CGFloat { spaceDock.frame.midX - bounds.midX }

  @objc func newSpace() {
    let menu = NSMenu()
    for (title, action) in [("New Space…", #selector(menuNewSpace)), ("New Folder", #selector(menuNewFolder)),
                            ("New Tab", #selector(menuNewTab))] {
      let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
      item.target = self
      menu.addItem(item)
    }
    if TestEnvironment.isTestBuild { return menuNewSpace() }
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: newSpaceButton.bounds.height + 4), in: newSpaceButton)
  }
  @objc private func menuNewSpace() { delegate?.sidebarNewSpace(self) }
  @objc private func menuNewFolder() { NSApp.sendAction(#selector(AppController.newFolder(_:)), to: nil, from: self) }
  @objc private func menuNewTab() { delegate?.sidebarNewTab(self) }

  var libraryProgress: CGFloat { librarySpring.value }

  /// On the spring, or at once when nothing would see it move (Reduce Motion, a window off screen).
  func slideLibrary(to target: CGFloat) {
    let seen = window?.occlusionState.contains(.visible) == true
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || !seen {
      librarySpring.jump(to: target)
    } else {
      librarySpring.animate(to: target, in: self)
    }
  }

  /// Where the Library sits: the sidebar's whole width, its bottom on the footer's top, a fixed height (at most 440 pt).
  var libraryFrame: NSRect {
    let bottom = downloadsButton.frame.minY - 4
    let height = min(440, max(160, bottom - contentTop))
    return NSRect(x: 0, y: bottom - height, width: bounds.width, height: height).integral
  }

  func layoutLibrary() {
    libraryClip.frame = libraryFrame
    let size = libraryClip.bounds.size
    let progress = librarySpring.value
    let y = (size.height * (1 - progress)).rounded()
    let height = size.height + LibrarySheetView.radius
    librarySheet?.frame = NSRect(x: 0, y: y, width: size.width, height: height)
    leavingSheet?.frame = NSRect(x: 0, y: y, width: size.width, height: height)
    if librarySheet == nil, progress <= 0.001, librarySpring.target == 0 {
      leavingSheet?.removeFromSuperview()
      leavingSheet = nil
      libraryClip.isHidden = true
    }
  }


  /// Where the list's rows start in the scrolled content: under the Space's name when it shows.
  var listTop: CGFloat { spaceHeader.isHidden ? 0 : SpaceHeaderView.height + 2 }

}

final class SelectionChoice {
  let action: SidebarRowAction
  let entries: [SidebarEntry]
  init(action: SidebarRowAction, entries: [SidebarEntry]) {
    self.action = action
    self.entries = entries
  }
}

final class RowMenuChoice {
  let action: SidebarRowAction
  let entry: SidebarEntry

  init(action: SidebarRowAction, entry: SidebarEntry) {
    self.action = action
    self.entry = entry
  }
}
