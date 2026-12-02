import AppKit

extension BrowserWindowController {
  // MARK: Row actions

  /// What a row's menu item (or its close button) does to an entry. Changes to the sidebar's organisation are one ⌘Z each.
  func perform(_ action: SidebarRowAction, on entry: SidebarEntry) {
    guard let name = Self.undoName(action, entry) else { return performNow(action, on: entry) }
    sidebarUndo.edit(name, state: state) { performNow(action, on: entry) }
  }

  private func performNow(_ action: SidebarRowAction, on entry: SidebarEntry) {
    // Changes that move rows around slide them there (and drop new ones in) rather than jump.
    switch action {
    case .newFolder, .moveToFolder, .removeFromFolder, .deleteFolder, .pinFolder, .unpinFolder, .pin, .unpin,
         .closeFolderTabs, .newNestedFolder, .moveToPinned, .moveToToday, .duplicate, .removePinned:
      sidebar.animateNextChange()
    default: break
    }
    switch action {
    case .close, .unload:
      // Both are the row's Close Tab (a pinned or favorite row stays, unloaded): either can be reopened with ⇧⌘T.
      if entry.isLive {
        closeByUser(entry)
      } else if entry.kind == .today {
        rememberClosed(entry, key: nil, favicon: nil)
        state.remove(entry)
        changed("remove")
      }
      return
    case .copyLinks:
      copyLinks(entry.isFolder ? state.block(of: entry) : [entry])
      return
    case .shareFolder:
      shareLinks(of: entry)
      return
    case .duplicate:
      duplicate(entry)
      return
    case .toggleMute:
      guard let tab = entry.tab, entry.isLive else { return }
      tab.muted = !tab.muted
      logState("mute")
      return
    case .stopSharing:
      guard let tab = entry.tab, entry.isLive else { return }
      _ = ScreenShares.shared.stopSharing(tab)
      return
    case .moveToPinned:
      move(entry, to: .pinned(state.pinned.count, parent: nil))
      return
    case .moveToToday:
      move(entry, to: .today(0, parent: nil))
      return
    case .moveToSpace(let id):
      move(entry, toSpace: id)
      return
    case .replacePinnedURL, .editPinnedURL, .setPinnedURL:
      editPinnedPage(entry, action)
      return
    case .backToPinned:
      if let target = entry.pinnedURL, let tab = entry.tab, entry.isLive {
        tab.userLoad(target)
      }
      return
    case .pin:
      guard entry.kind == .today else { return }
      move(entry, to: .pinned(state.pinned.count, parent: nil))
      return
    case .unpin:
      guard entry.kind == .pinned else { return }
      move(entry, to: .today(0, parent: nil))
      return
    case .pinFolder:
      guard state.isTodayFolder(entry) else { return }
      move(entry, to: .pinned(state.pinned.count, parent: nil))
      return
    case .unpinFolder:
      guard entry.isFolder, !state.isTodayFolder(entry) else { return }
      move(entry, to: .today(0, parent: nil))
      return
    case .renameFolder:
      sidebar.beginRename(entry)
      return
    case .changeIcon:
      showIconPicker(for: entry)
      return
    case .setColor(let color):
      guard entry.isFolder else { return }
      entry.color = color.flatMap { FolderLook.colors.contains($0) ? $0 : nil }
    case .setIcon(let icon):
      // A folder's glyph on its flap; a tab's in place of its favicon (nil: the favicon again).
      entry.icon = FolderLook.validIcon(icon)
    case .toggleFolder:
      guard entry.isFolder else { return }
      entry.isOpen = !(entry.isOpen ?? true)
    case .newFolder:
      // Around this tab: a new folder where it is, with the tab inside, ready to name. In Today it's a Chrome tab
      // group too, and takes the colour Chrome would give a new group.
      if entry.kind == .today {
        let folder = SidebarEntry.folder("New Folder", in: nil)
        folder.color = FolderLook.nextColor(avoiding: state.todayFolders.map(\.color))
        state.today.insert(folder, at: state.today.firstIndex { $0 === entry } ?? 0)
        move(entry, to: .folder(folder.id))
        sidebar.beginRename(folder)
        return
      }
      let folder = SidebarEntry.folder("New Folder", in: entry.kind == .pinned ? entry.parentID : nil)
      let at = entry.kind == .pinned ? state.pinned.firstIndex { $0 === entry } ?? state.pinned.count : state.pinned.count
      state.pinned.insert(folder, at: at)
      move(entry, to: .folder(folder.id))
      sidebar.beginRename(folder)
      return
    case .newNestedFolder:
      guard entry.isFolder, !state.isTodayFolder(entry) else { return }
      let folder = SidebarEntry.folder("New Folder", in: entry.id)
      entry.isOpen = true
      state.pinned.append(folder)
      state.normalizePinned()
      changed("sidebar")
      sidebar.beginRename(folder)
      return
    case .newTabInFolder:
      guard state.isTodayFolder(entry) else { return }
      entry.isOpen = true
      beginNewTab()
      newTabFolder = entry.id
      return
    case .closeFolderTabs:
      guard state.isTodayFolder(entry) else { return }
      let tabs = state.today.filter { $0.parentID == entry.id }
      closingTogether = Set(tabs.map(\.id))
      defer { closingTogether = [] }
      for tab in tabs.reversed() {
        if tab.isLive {
          closeByUser(tab)
        } else {
          rememberClosed(tab, key: nil, favicon: nil)
          state.remove(tab)
        }
      }
    case .moveToFolder(let id):
      move(entry, to: .folder(id))
      return
    case .removeFromFolder:
      guard let parentID = entry.parentID, let parent = state.entry(id: parentID) else { return }
      if state.isTodayFolder(parent) {
        let end = (state.today.firstIndex { $0 === parent } ?? 0) + state.block(of: parent).count
        let at = end - (state.today.firstIndex { $0 === entry }.map { $0 < end ? 1 : 0 } ?? 0)
        move(entry, to: .today(at, parent: nil))
        return
      }
      let end = (state.pinned.firstIndex { $0 === parent } ?? 0) + state.block(of: parent).count
      move(entry, to: .pinned(end, parent: parent.parentID))
      return
    case .deleteFolder:
      // The folder goes, what was inside moves up a level. A Today folder's group is taken apart.
      guard entry.isFolder else { return }
      if state.isTodayFolder(entry) {
        groups.release(entry)
        for child in state.today where child.parentID == entry.id { child.parentID = nil }
        state.today.removeAll { $0 === entry }
      } else {
        for child in state.pinned where child.parentID == entry.id { child.parentID = entry.parentID }
        state.pinned.removeAll { $0 === entry }
        state.normalizePinned()
      }
    case .addToFavorites:
      guard entry.kind != .favorite else { return }
      move(entry, to: .favorites(state.favorites.count))
      return
    case .removePinned:
      // Only an unloaded one: a loaded pinned tab's button closes it and keeps the pin.
      guard entry.kind == .pinned, !entry.isLive, !entry.isFolder else { return }
      state.pinned.removeAll { $0 === entry }
      state.normalizePinned()
      if state.activeEntryID == entry.id { state.activeEntryID = nil }
    case .removeFromFavorites:
      guard entry.kind == .favorite else { return }
      state.favorites.removeAll { $0 === entry }
      if entry.isLive {
        entry.kind = .today
        entry.pinnedURL = nil
        state.today.insert(entry, at: 0)
      } else if state.activeEntryID == entry.id {
        state.activeEntryID = nil
      }
    }
    changed("sidebar")
  }

  /// Moves an entry to a section and place; pinning keeps the page it's on as its pinned URL. A folder moves with
  /// everything inside it. Today folders are one level: nothing but tabs goes into one, and a pinned folder that
  /// comes to Today brings the tabs of the folders inside it into itself. A Today folder that's pinned stops being a
  /// Chrome tab group (Chrome never lets a pinned tab be in one).
  func move(_ entry: SidebarEntry, to target: SidebarDropTarget) {
    let name: String
    if case .favorites = target { name = entry.kind == .favorite ? "Move Favorite" : "Add to Favorites" } else {
      name = entry.isFolder ? "Move Folder" : "Move Tab"
    }
    sidebarUndo.edit(name, state: state) { moveNow(entry, to: target) }
  }

  private func moveNow(_ entry: SidebarEntry, to target: SidebarDropTarget) {
    guard state.entry(id: entry.id) === entry else { return }
    let fromToday = state.today.contains { $0 === entry }
    let block = entry.isFolder || entry.kind == .pinned ? state.block(of: entry) : [entry]
    var parent: UUID?
    switch target {
    case .pinned(_, let id), .today(_, let id): parent = id
    case .folder(let id): parent = id
    case .favorites: if entry.isFolder { return }
    }
    if let parent, parent == entry.id || block.contains(where: { $0.id == parent }) { return }
    let todayFolder = parent.flatMap { id in state.todayFolders.first { $0.id == id } }
    if let parent, todayFolder == nil, state.pinned.first(where: { $0.id == parent })?.isFolder != true { return }
    switch target {
    case .today: if parent != nil && (todayFolder == nil || entry.isFolder) { return }
    case .pinned: if todayFolder != nil { return }
    case .folder: if todayFolder != nil && entry.isFolder { return }
    case .favorites: break
    }
    let leavesToday: Bool = {
      if case .today = target { return false }
      if case .folder = target, todayFolder != nil { return false }
      return true
    }()
    if entry.isFolder, fromToday, leavesToday { groups.release(entry) }
    state.favorites.removeAll { $0 === entry }
    state.pinned.removeAll { item in block.contains { $0 === item } }
    state.today.removeAll { item in block.contains { $0 === item } }
    entry.parentID = nil
    switch target {
    case .favorites(let index):
      if entry.pinnedURL == nil { entry.pinnedURL = entry.currentURL }
      entry.kind = .favorite
      state.favorites.insert(entry, at: min(index, state.favorites.count))
    case .pinned(let index, let parent):
      pin(block, at: index, in: parent)
    case .folder(let id):
      if let folder = todayFolder {
        folder.isOpen = true
        entry.kind = .today
        entry.pinnedURL = nil
        entry.parentID = id
        state.today.insert(entry, at: (state.today.firstIndex { $0 === folder } ?? 0) + state.block(of: folder).count)
      } else {
        let folder = state.pinned.first { $0.id == id }!
        folder.isOpen = true
        pin(block, at: (state.pinned.firstIndex { $0 === folder } ?? 0) + state.block(of: folder).count, in: id)
      }
    case .today(let index, let parent):
      var items = [entry]
      if entry.isFolder {
        // Its tabs, and the tabs of the folders inside it, straight inside it.
        items += block.filter { !$0.isFolder && $0 !== entry }
        for tab in items.dropFirst() { tab.parentID = entry.id }
      } else {
        entry.parentID = parent
      }
      for item in items where !item.isFolder {
        item.kind = .today
        item.pinnedURL = nil
      }
      state.today.insert(contentsOf: items, at: min(index, state.today.count))
    }
    changed("sidebar")
  }

  func pin(_ block: [SidebarEntry], at index: Int, in parent: UUID?) {
    guard let entry = block.first else { return }
    for item in block where !item.isFolder && item.kind != .pinned {
      if item.pinnedURL == nil { item.pinnedURL = item.currentURL }
      item.kind = .pinned
    }
    for item in block where item.isFolder { item.groupToken = nil }
    entry.parentID = parent
    state.pinned.insert(contentsOf: block, at: min(index, state.pinned.count))
    state.normalizePinned()
  }

  // MARK: Sidebar commands

  /// File › New Folder: an empty folder at the end of the pinned tabs, named and ready to rename.
  func newFolder() {
    let folder = SidebarEntry.folder("New Folder", in: nil)
    sidebarUndo.edit("New Folder", state: state) { state.pinned.append(folder) }
    changed("sidebar")
    // From the menu or the bar with the sidebar hidden: the name is typed into a row you can see.
    if state.sidebarHidden, !peeking { beginPeek() }
    sidebar.beginRename(folder)
  }

  func rename(_ entry: SidebarEntry, to title: String) {
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard entry.isFolder, state.entry(id: entry.id) === entry else { return }
    sidebarUndo.edit("Rename Folder", state: state) { entry.title = title.isEmpty ? "New Folder" : String(title.prefix(200)) }
    changed("sidebar")
  }

  func togglePin() {
    guard let entry = activeEntry else { return }
    perform(entry.kind == .today ? .pin : .unpin, on: entry)
  }

  func backToPinned() {
    guard let entry = activeEntry else { return }
    perform(.backToPinned, on: entry)
  }

  /// Clear Today (⇧⌘K): every Today tab but the one you're on and those playing sound; ⇧⌘T (or ⌘Z) brings the whole clear
  /// back.
  func clearToday() {
    let batch = UUID()
    for entry in state.today where !entry.isFolder {
      if entry.id == state.activeEntryID || entry.isLive && entry.tab?.audible == true { continue }
      if entry.isLive {
        closeByUser(entry, batch: batch)
      } else {
        rememberClosed(entry, key: nil, favicon: nil, batch: batch)
        state.remove(entry)
      }
    }
    changed("clear")
  }

  func cycleTab(by step: Int) {
    // The Space on screen only: ⇧⌘] never walks into another Space.
    let live = state.shownEntries.filter { $0.isLive && !$0.isFolder }
    guard !live.isEmpty else { return }
    let index = live.firstIndex { $0.id == state.activeEntryID } ?? 0
    select(live[(index + step + live.count) % live.count])
  }

  func selectTab(number: Int) {
    // ⌘1–9 count the shown Space's favorites, pinned and Today, never another Space's.
    let entries = state.shownEntries.filter { !$0.isFolder }
    guard !entries.isEmpty else { return }
    select(number >= 9 ? entries[entries.count - 1] : entries[min(number, entries.count) - 1])
  }

  // MARK: Tab names

  /// A tab's own name, from its row's Rename… or a double click on its title: shown in place of the page's title in the
  /// sidebar, the command bar and Recently Closed. An empty name, or the page's own title, clears it.
  func setName(_ entry: SidebarEntry, to text: String) {
    guard !entry.isFolder, state.entry(id: entry.id) === entry else { return }
    var name = SidebarEntry.name(from: text)
    if name == entry.pageTitle { name = nil }
    guard name != entry.customTitle else { return }
    sidebarUndo.edit("Rename Tab", state: state) { entry.customTitle = name }
    changed("rename")
  }

  func sidebar(_ sidebar: SidebarView, name entry: SidebarEntry, as name: String) { setName(entry, to: name) }

  func renameEntry(_ entry: SidebarEntry, to text: String) {
    // As typing it into the open field and pressing Return would: the field closes without committing its own text.
    sidebar.cancelRename(entry)
    if entry.isFolder { rename(entry, to: text) } else { setName(entry, to: text) }
  }

  func menuTitles(for entry: SidebarEntry) -> [String] { sidebar.debugMenuTitles(for: entry) }

  // MARK: Row menus

  /// Duplicate: a copy right after it in the same place. A live tab's copy is the engine's duplicate (history kept) and
  /// becomes the active tab; an unloaded one's opens on its page when clicked.
  @discardableResult
  func duplicate(_ entry: SidebarEntry, select: Bool = true) -> SidebarEntry? {
    guard state.entry(id: entry.id) === entry else { return nil }
    if entry.isFolder {
      duplicateFolder(entry)
      return nil
    }
    let copy = entry.duplicate()
    switch entry.kind {
    case .favorite:
      state.favorites.insert(copy, at: (state.favorites.firstIndex { $0 === entry } ?? state.favorites.count - 1) + 1)
    case .pinned:
      state.pinned.insert(copy, at: (state.pinned.firstIndex { $0 === entry } ?? state.pinned.count - 1) + 1)
      state.normalizePinned()
    case .today, .folder:
      state.today.insert(copy, at: (state.today.firstIndex { $0 === entry } ?? -1) + 1)
    }
    if let tab = entry.tab, entry.isLive {
      loadingEntry = copy
      let made = coreWindow.duplicate(tab, profile: coreProfile(for: entry), foreground: select)
      loadingEntry = nil
      if let made, copy.tab !== made { bind(copy, made) }
      if select { self.select(copy) }
    }
    changed("duplicate")
    return copy
  }

  private func duplicateFolder(_ folder: SidebarEntry) {
    let block = state.block(of: folder)
    var ids: [UUID: UUID] = [:]
    let copies = block.map { item -> SidebarEntry in
      let copy = item.duplicate()
      ids[item.id] = copy.id
      return copy
    }
    for copy in copies.dropFirst() { copy.parentID = copy.parentID.map { ids[$0] ?? $0 } }
    if state.isTodayFolder(folder) {
      state.today.insert(contentsOf: copies, at: (state.today.firstIndex { $0 === folder } ?? 0) + block.count)
    } else {
      state.pinned.insert(contentsOf: copies, at: (state.pinned.firstIndex { $0 === folder } ?? 0) + block.count)
      state.normalizePinned()
    }
    changed("duplicate")
  }

  private func shareLinks(of folder: SidebarEntry) {
    let urls = state.block(of: folder).filter { !$0.isFolder }.compactMap { URL(string: $0.currentURL) }
    guard !urls.isEmpty, let frame = sidebar.iconFrame(of: folder, in: root) else { return }
    lastShared = urls.count
    logState("share")
    // Test instances record it only: a picker over the hidden window would wait for a click no check makes.
    if TestEnvironment.isTestBuild, TestEnvironment["RAY_TEST_COMMANDS"] != nil { return }
    NSSharingServicePicker(items: urls).show(relativeTo: frame, of: root, preferredEdge: .maxX)
  }

  /// Edit Pinned Page ›: Replace Pinned URL with Current, and Edit…, the pinned address in the row's field. What's typed goes
  /// through `AddressInput` as the address bar's does, and only a web page or one of the engine's own (never a file, data or
  /// script) can be pinned. A tab that was on its pinned page follows it there; an unloaded one opens there next.
  private func editPinnedPage(_ entry: SidebarEntry, _ action: SidebarRowAction) {
    guard !entry.isFolder, entry.kind != .today, entry.pinnedURL != nil, state.entry(id: entry.id) === entry else { return }
    switch action {
    case .replacePinnedURL:
      guard entry.isLive, Self.isPinnable(entry.currentURL), entry.currentURL != entry.pinnedURL else { return }
      entry.pinnedURL = entry.currentURL
    case .editPinnedURL:
      sidebar.beginEditPinnedURL(entry)
      return
    case .setPinnedURL(let text):
      guard let url = AddressInput.url(for: text), Self.isPinnable(url), url != entry.pinnedURL else { return }
      let wasHome = !entry.isAwayFromPinned
      entry.pinnedURL = url
      if !entry.isLive {
        entry.url = url
      } else if wasHome {
        entry.tab?.userLoad(url)
      }
    default:
      return
    }
    changed("pinnedURL")
  }

  static func isPinnable(_ url: String) -> Bool {
    guard let scheme = URLComponents(string: url)?.scheme?.lowercased() else { return false }
    return ["http", "https", "chrome", "about"].contains(scheme)
  }

  func pressMenuItem(_ path: String, for entry: SidebarEntry) -> Bool { sidebar.debugPressMenuItem(path, for: entry) }

  // MARK: Tab sound

  func tabDidChangeAudio(_ tab: RayCoreTab) {
    guard !closing, let entry = state.entry(for: tab) else { return }
    sidebar.refresh(entry)
    logState("audio")
  }

  func pressSound(of id: UUID) -> Bool { sidebar.pressSound(of: id) }
  func pressClose(of id: UUID) -> String? { sidebar.pressClose(of: id) }

  // MARK: Sidebar drops

  /// ⌥-drag: a copy, with the tab's history, goes where the tab was dropped; the tab stays where it was. The target was
  /// measured without the dragged tab in its list, so a place below it in the same list moves one on.
  func sidebar(_ sidebar: SidebarView, duplicate entry: SidebarEntry, to target: SidebarDropTarget) {
    func after(_ list: [SidebarEntry], _ index: Int) -> Int {
      (list.firstIndex { $0 === entry }).map { $0 < index ? index + 1 : index } ?? index
    }
    var adjusted = target
    switch target {
    case .today(let index, let parent): adjusted = .today(after(state.today, index), parent: parent)
    case .pinned(let index, let parent): adjusted = .pinned(after(state.pinned, index), parent: parent)
    case .favorites(let index): adjusted = .favorites(after(state.favorites, index))
    case .folder: break
    }
    sidebar.animateNextChange()
    guard let copy = duplicate(entry, select: false) else { return }
    move(copy, to: adjusted)
    logState("dropCopy")
  }

  /// Links, files and text dropped on the sidebar: each a tab where it landed, the first one shown. Links only http(s)
  /// (`AddressInput.link(fromOtherApp:)`), files only the documents Ray opens from Finder, text as typed in the command
  /// bar but only an http(s) page or a search: never `javascript:`, `data:` or `file:`.
  func sidebar(_ sidebar: SidebarView, drop items: [SidebarDroppedItem], to target: SidebarDropTarget) -> Bool {
    let urls: [String] = items.compactMap { item in
      switch item {
      case .link(let text): return URL(string: text).flatMap(AddressInput.link(fromOtherApp:))
      case .file(let url): return AddressInput.document(fromOtherApp: url)
      case .text(let text):
        guard let url = AddressInput.url(for: text), let scheme = URLComponents(string: url)?.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        return url
      }
    }
    guard !urls.isEmpty else { return false }
    sidebar.animateNextChange()
    var placed: [SidebarEntry] = []
    for url in urls.reversed() {
      // Each one in at the same place, last first, so they end up in the order dropped.
      let entry = SidebarEntry(kind: .today, url: url)
      state.today.insert(entry, at: 0)
      move(entry, to: target)
      if state.entry(id: entry.id) !== entry {
        state.remove(entry)
        continue
      }
      placed.insert(entry, at: 0)
    }
    guard let first = placed.first else {
      changed("drop")
      return false
    }
    select(first)
    logState("drop")
    return true
  }

  // MARK: Selection

  func sidebar(_ sidebar: SidebarView, perform action: SidebarRowAction, onAll entries: [SidebarEntry]) {
    let tabs = entries.filter { !$0.isFolder && state.entry(id: $0.id) === $0 }
    guard let first = tabs.first else { return }
    guard let name = Self.undoName(action, first) else { return performNow(action, onAll: tabs) }
    sidebarUndo.edit(tabs.count > 1 ? name.replacingOccurrences(of: " Tab", with: " Tabs") : name, state: state) {
      performNow(action, onAll: tabs)
    }
  }

  private func performNow(_ action: SidebarRowAction, onAll tabs: [SidebarEntry]) {
    guard let first = tabs.first else { return }
    switch action {
    case .newFolder:
      // A folder where the first one is, all of them inside it, ready to name.
      perform(.newFolder, on: first)
      guard let folder = first.parentID else { return }
      sidebar.animateNextChange()
      for tab in tabs.dropFirst() { move(tab, to: .folder(folder)) }
    case .moveToFolder, .pin, .unpin, .moveToPinned:
      sidebar.animateNextChange()
      for tab in tabs { perform(action, on: tab) }
    case .moveToToday:
      // Each goes to Today's top: the last first, so they keep their order.
      sidebar.animateNextChange()
      for tab in tabs.reversed() { perform(action, on: tab) }
    case .duplicate:
      sidebar.animateNextChange()
      for tab in tabs { duplicate(tab, select: tab === tabs.last) }
    case .close:
      // The tab shown after is one that isn't closing with them.
      closingTogether = Set(tabs.map(\.id))
      defer { closingTogether = [] }
      // One batch: ⇧⌘T or ⌘Z brings the whole selection back at once, as a Clear Today.
      let batch = UUID()
      selectionCloseBatches.insert(batch)
      for tab in tabs.reversed() {
        if tab.isLive {
          closeByUser(tab, batch: batch)
        } else if tab.kind == .today {
          rememberClosed(tab, key: nil, favicon: nil, batch: batch)
          state.remove(tab)
        }
      }
      changed("remove")
    case .copyLinks:
      copyLinks(tabs)
    default:
      for tab in tabs { perform(action, on: tab) }
    }
  }

  /// Several selected tabs dragged together: the held one lands at the target, the rest right after it, in order.
  func sidebar(_ sidebar: SidebarView, move entries: [SidebarEntry], to target: SidebarDropTarget) {
    sidebarUndo.edit(entries.count > 1 ? "Move Tabs" : "Move Tab", state: state) { moveTogether(entries, to: target) }
  }

  private func moveTogether(_ entries: [SidebarEntry], to target: SidebarDropTarget) {
    guard let held = entries.first else { return }
    move(held, to: target)
    var previous = held
    for entry in entries.dropFirst() where state.entry(id: entry.id) === entry && !entry.isFolder {
      if case .folder(let id) = target {
        move(entry, to: .folder(id))
      } else if let at = state.favorites.firstIndex(where: { $0 === previous }) {
        let mine = state.favorites.firstIndex { $0 === entry }
        move(entry, to: .favorites(at + 1 - (mine.map { $0 < at ? 1 : 0 } ?? 0)))
      } else if let at = state.pinned.firstIndex(where: { $0 === previous }) {
        let mine = state.pinned.firstIndex { $0 === entry }
        move(entry, to: .pinned(at + 1 - (mine.map { $0 < at ? 1 : 0 } ?? 0), parent: previous.parentID))
      } else if let at = state.today.firstIndex(where: { $0 === previous }) {
        let mine = state.today.firstIndex { $0 === entry }
        move(entry, to: .today(at + 1 - (mine.map { $0 < at ? 1 : 0 } ?? 0), parent: previous.parentID))
      }
      previous = entry
    }
  }

  func sidebarSelectionChanged(_ sidebar: SidebarView) { logState("selection") }

  var selectedEntries: [SidebarEntry] { sidebar.selection }
  func performOnSelection(_ action: SidebarRowAction) {
    let entries = sidebar.selection
    sidebar.clearSelection()
    sidebar(sidebar, perform: action, onAll: entries)
  }

  func clickRow(_ entry: SidebarEntry, flags: NSEvent.ModifierFlags) -> Bool {
    if sidebar.select(entry, with: flags) { return true }
    guard !entry.isFolder else { return false }
    sidebar.clearSelection()
    select(entry)
    return true
  }

  func sidebar(_ sidebar: SidebarView, rename entry: SidebarEntry, to title: String) {
    rename(entry, to: title)
  }

  // MARK: Folder icon

  /// Right-click a folder, tab or favorite › Change Icon…: the icon panel under its icon, over the sidebar and page.
  func showIconPicker(for folder: SidebarEntry) {
    iconPicker?.close()
    guard sidebar.iconFrame(of: folder, in: root) != nil else { return }
    let picker = FolderIconPicker(chosen: folder.icon)
    picker.onPick = { [weak self, weak folder] icon in
      guard let self, let folder else { return }
      self.perform(.setIcon(icon), on: folder)
    }
    // Its leading edge a little left of the icon.
    let anchor = PanelAnchor(rect: { [weak self, weak folder] in
      guard let self, let folder, let frame = self.sidebar.iconFrame(of: folder, in: self.root) else { return .zero }
      return frame.offsetBy(dx: -12, dy: 0)
    }, below: true, align: .leading)
    let handle = panels.open(PanelSpec(
      name: "iconPicker", content: picker, anchor: anchor, overSidebar: true,
      onClose: { [weak self, weak picker] in
        guard let self, self.iconPicker === picker else { return }
        self.iconPicker = nil
        FolderIconPicker.animations += 1
        self.logState("iconPicker")
      }))
    picker.requestClose = { handle.close() }
    iconPicker = picker
    if !Panels.reduceMotion { FolderIconPicker.animations += 1 }
    window.makeFirstResponder(picker)
    logState("iconPicker")
  }

  func sidebarSiteControls(_ sidebar: SidebarView) { toggleSiteControls() }

  func sidebarDownloads(_ sidebar: SidebarView, anchor: NSView) {
    toggleLibrary()
  }

  func sidebarNewTab(_ sidebar: SidebarView) { beginNewTab() }
  func sidebarOpenAddress(_ sidebar: SidebarView) { focusAddress() }
  func sidebarToggle(_ sidebar: SidebarView) { toggleSidebar() }
  func sidebarBack(_ sidebar: SidebarView) { goBack() }
  func sidebarForward(_ sidebar: SidebarView) { goForward() }
  func sidebarHistoryInNewTab(_ sidebar: SidebarView, forward: Bool) { openHistoryInNewTab(forward: forward) }
  func sidebarReload(_ sidebar: SidebarView) { activeTab?.userReload() }

  func sidebarIcon(for entry: SidebarEntry) -> NSImage? {
    // Change Icon…'s pick stands in for the favicon.
    if let icon = FolderLook.tabIcon(entry.icon) { return icon }
    if entry.isLive, let icon = entry.tab?.favicon { return icon }
    let page = entry.pinnedURL ?? entry.url
    if let icon = favicons.image(for: page) ?? favicons.image(for: entry.url) { return icon }
    favicons.load([page, entry.url], profile: profile) { [weak self] in self?.reloadSidebar() }
    return nil
  }
}
