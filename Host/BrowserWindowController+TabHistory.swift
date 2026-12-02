import AppKit

extension BrowserWindowController {
  // MARK: Tab switcher

  /// ⌃Tab and ⌃⇧Tab. With Settings › Switch tabs in recently used order on, the switcher (`TabSwitcher`): the recently used
  /// tabs as cards while Control is held, switching when it's let go. Off, it's the sidebar's order, like ⇧⌘] and ⇧⌘[.
  func cycleTabWithControl(by step: Int) {
    guard RaySettings.shared[.recentTabCycling] else { return cycleTab(by: step) }
    if tabSwitcher.isOpen { return tabSwitcher.step(step, order: [], cards: 0, held: true) }
    let live = state.allEntries.filter { $0.isLive && !$0.isFolder }
    let order = switcherOrder(live)
    tabPictures.keep(Set(live.map(\.id)))
    if let active = activeEntry { tabPictures.capture(active) }
    // From a menu click nothing is held, and the walk switches at once.
    let event = NSApp.currentEvent
    let held = event?.type == .keyDown && event?.modifierFlags.contains(.control) == true
    tabSwitcher.step(step, order: order, cards: TabSwitcherView.cards(fitting: root.bounds.width), held: held)
  }

  /// ⌃Tab's order (Ardia's `recentTabIds`): the current tab, then the tabs used before it, most recent first (ties keep
  /// the sidebar's order). A tab opened behind and never shown comes right after the tab that opened it, newest first,
  /// so one ⌃Tab after a ⌘-click goes to it (a close and the command bar still pass it over); one whose opener is gone
  /// comes after the used tabs.
  func switcherOrder(_ live: [SidebarEntry]) -> [SidebarEntry] {
    let place = Dictionary(live.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
    let newer = { (a: SidebarEntry, b: SidebarEntry) in (a.lastActive, place[a.id] ?? 0) > (b.lastActive, place[b.id] ?? 0) }
    let current = activeEntry.flatMap { active in live.first { $0 === active } }
    var children: [UUID: [SidebarEntry]] = [:]
    var loose: [SidebarEntry] = []
    for entry in live where entry.unseen && entry !== current {
      if let opener = entry.openerID, opener != entry.id, place[opener] != nil {
        children[opener, default: []].append(entry)
      } else {
        loose.append(entry)
      }
    }
    for key in children.keys { children[key]?.sort(by: newer) }
    loose.sort(by: newer)
    let recent = live.enumerated().filter { !$0.element.unseen && $0.element !== current }
      .sorted { ($0.element.lastActive, $1.offset) > ($1.element.lastActive, $0.offset) }.map(\.element)
    var order: [SidebarEntry] = []
    var added = Set<UUID>()
    func append(_ root: SidebarEntry) {
      var stack = [root]
      while let entry = stack.popLast() {
        guard added.insert(entry.id).inserted else { continue }
        order.append(entry)
        stack.append(contentsOf: (children[entry.id] ?? []).reversed())
      }
    }
    if let current { append(current) }
    recent.forEach(append)
    loose.forEach(append)
    live.sorted(by: newer).forEach(append)
    return order
  }

  func endTabCycle() { tabSwitcher.commit("release") }

  @objc func windowResignedKey() { tabSwitcher.cancel("resigned") }

  func makeTabSwitcher() -> TabSwitcher {
    let switcher = TabSwitcher()
    switcher.describe = { [weak self] entry in
      TabSwitcherView.Card(title: entry.displayTitle, icon: self?.sidebarIcon(for: entry),
                           picture: self?.tabPictures.picture(of: entry))
    }
    switcher.onShow = { [weak self, weak switcher] in
      guard let self, let view = switcher?.view else { return }
      // Over the page and the docked sidebar, under a peeking one, centred on the whole window.
      self.root.addSubview(view, positioned: .below, relativeTo: self.floating)
      self.layoutTabSwitcher()
    }
    switcher.onHide = { [weak switcher] in switcher?.view.removeFromSuperview() }
    switcher.onChange = { [weak self] in self?.logState("tabSwitcher") }
    switcher.onCommit = { [weak self] entry in
      guard let self else { return }
      self.switcherChoosing = true
      self.select(entry)
      self.switcherChoosing = false
    }
    switcher.onClose = { [weak self] entry in
      guard let self else { return }
      // Closing the active tab shows the one used before it; that switch is the walk's own, not another.
      self.switcherChoosing = true
      self.closeByUser(entry)
      self.switcherChoosing = false
    }
    tabPictures.onChange = { [weak switcher] id in switcher?.pictureChanged(id) }
    return switcher
  }

  func layoutTabSwitcher() {
    let view = tabSwitcher.view
    guard view.superview === root else { return }
    let size = view.frame.size
    view.setFrameOrigin(NSPoint(x: ((root.bounds.width - size.width) / 2).rounded(.down),
                                y: ((root.bounds.height - size.height) / 2).rounded(.down)))
  }

  // MARK: Sidebar undo

  /// Edit › Undo's name for a row action that reorganises the sidebar; nil for one that doesn't (closed tabs come back
  /// through Recently Closed).
  static func undoName(_ action: SidebarRowAction, _ entry: SidebarEntry) -> String? {
    let thing = entry.isFolder ? "Folder" : "Tab"
    switch action {
    case .pin, .pinFolder: return "Pin " + thing
    case .unpin, .unpinFolder: return "Unpin " + thing
    case .moveToPinned, .moveToToday, .moveToFolder, .removeFromFolder, .moveToSpace: return "Move " + thing
    case .newFolder, .newNestedFolder: return "New Folder"
    case .deleteFolder: return "Delete Folder"
    case .addToFavorites: return "Add to Favorites"
    case .removeFromFavorites: return "Remove from Favorites"
    case .removePinned: return "Remove Pinned Tab"
    case .setColor: return "Change Colour"
    case .setIcon: return "Change Icon"
    default: return nil
    }
  }

  /// What ⌘Z undoes outside text: the newest of the last sidebar edit, a Clear Today and (with Reopen closed tabs with
  /// ⌘Z on) any closed tab.
  enum UndoStep { case edit(String), reopen(String) }

  func nextUndo(reopeningClosedTabs: Bool) -> UndoStep? {
    let edit = sidebarUndo.nextUndo
    if let closed = closedTabs.items.last, reopeningClosedTabs || closed.batch != nil,
       closed.closedAt > edit?.at ?? -.infinity {
      return .reopen(closed.batch.map { selectionCloseBatches.contains($0) ? "Close Tabs" : "Clear Today" } ?? "Close Tab")
    }
    return edit.map { .edit($0.name) }
  }

  var nextRedoName: String? { sidebarUndo.nextRedo?.name }

  @discardableResult
  func undoSidebarEdit() -> Bool {
    guard let edit = sidebarUndo.takeUndo() else { return false }
    restoreSidebar(edit.before, leaving: edit.after)
    return true
  }

  @discardableResult
  func redoSidebarEdit() -> Bool {
    guard let edit = sidebarUndo.takeRedo() else { return false }
    restoreSidebar(edit.after, leaving: edit.before)
    return true
  }

  private func restoreSidebar(_ shape: SidebarSnapshot, leaving other: SidebarSnapshot) {
    iconPicker?.close()
    sidebar.animateNextChange()
    let batch = UUID()
    shape.restore(into: state, leaving: other, leavingToday: { self.groups.release($0) },
                  revived: { self.closedTabs.forget(entry: $0) },
                  dropped: { self.rememberClosed($0, key: nil, favicon: nil, batch: batch) })
    if let active = state.activeEntryID, state.entry(id: active) == nil { state.activeEntryID = nil }
    changed("undo")
  }

  // MARK: Recently closed

  /// The user closes a live tab. In a normal window its back/forward list goes to the engine's tab restore service
  /// under a key of its own, so ⇧⌘T can ask for exactly that tab back; it's remembered once the engine has removed it
  /// (`window(_:didRemove:)`), at the place it had then.
  func closeByUser(_ entry: SidebarEntry, batch: UUID? = nil) {
    guard let tab = entry.tab, !tab.closed else { return }
    // The tab to show is picked and shown first: closed while active, Chrome would show its own pick (the opener or the
    // next tab in its strip) before Ray hears of the close.
    if entry.id == state.activeEntryID, let next = successor(closing: entry) { select(next) }
    var key: String?
    if !isPrivate, Self.isReopenable(entry.currentURL) {
      let tag = "ray-closed-" + UUID().uuidString
      EngineCalls.call("ac_tab_restore_tag", profile: coreProfile(for: entry), args: ["tab": Int(tab.tabId), "key": tag]) { _ in }
      key = tag
    }
    // Its history now goes with ⇧⌘T: a pinned row that stays mustn't wake up on it after a relaunch.
    forgetSavedHistory(of: entry)
    userClosing[entry.id] = (key, tab.favicon, batch)
    tab.close()
  }

  /// A blank tab leaves nothing to reopen (Chrome keeps no entry for one either). The address is the engine's own for
  /// the tab (never one a page reported); `javascript:` can't be one.
  private static func isReopenable(_ url: String) -> Bool {
    !url.isEmpty && url != "about:blank" && !url.lowercased().hasPrefix("javascript:")
  }

  /// Remembers a closed entry with its place in its section, before it leaves the sidebar (Today) or goes back to its
  /// pinned address (pinned and favorites).
  func rememberClosed(_ entry: SidebarEntry, key: String?, favicon: NSImage?, batch: UUID? = nil) {
    let url = entry.currentURL
    let space = state.space(of: entry) ?? state.current
    let section = entry.kind == .today ? space.today
      : entry.kind == .favorite ? state.favorites(profile: state.profileDirectory(of: entry)) : space.pinned
    guard Self.isReopenable(url), !entry.isFolder, let index = section.firstIndex(where: { $0 === entry }) else { return }
    closedTabs.add(ClosedTab(
      entryID: entry.id, kind: entry.kind, index: index, parentID: entry.parentID, pinnedURL: entry.pinnedURL,
      url: url, title: entry.title, customTitle: entry.customTitle, favicon: favicon ?? favicons.image(for: url),
      restoreKey: key, batch: batch, spaceID: entry.kind == .favorite ? nil : space.id))
  }

  /// Settings › General › When Ray quits › Start fresh, as the launch's first window opens: last time's Today tabs
  /// close as if closed by hand (⇧⌘T and Recently Closed bring them back, on their last page), pinned tabs and
  /// favorites stay, and nothing is active.
  func startFresh() {
    let closing = state.allToday.filter { !$0.isFolder }
    guard !closing.isEmpty || state.spaces.contains(where: { $0.activeEntryID != nil }) else { return }
    // The last Today tab first, so ⇧⌘T brings back the top one first, each to its old place (every Space's).
    for entry in closing.reversed() { rememberClosed(entry, key: nil, favicon: nil) }
    for entry in closing { state.remove(entry) }
    state.normalizeToday()
    for space in state.spaces { space.activeEntryID = nil }
    store.saveNow(state)
  }

  /// ⇧⌘T, or a History › Recently Closed item: the newest closed tab (or that one) back where it was, with its
  /// back/forward list, and active. A pinned or favorite row that's open again by now has nothing to bring back, so ⇧⌘T
  /// goes on to the tab closed before it.
  func reopenClosedTab(_ id: UUID? = nil) {
    while let closed = closedTabs.take(id) {
      // A whole Clear Today comes back at once, each tab to its place, behind the tab you're on (which it kept).
      if id == nil, let batch = closed.batch {
        var reopened = reopen(closed, shows: false)
        while let next = closedTabs.takeNext(inBatch: batch) { reopened = reopen(next, shows: false) || reopened }
        if reopened { return }
        continue
      }
      if reopen(closed) || id != nil { return }
    }
  }

  private func reopen(_ closed: ClosedTab, shows: Bool = true) -> Bool {
    let entry: SidebarEntry
    if let existing = state.entry(id: closed.entryID) {
      // A pinned or favorite row (closing only unloaded it): the same row comes back to life.
      guard !existing.isLive, !existing.isFolder else { return false }
      entry = existing
    } else {
      // A Today tab, or a row deleted since: a new entry in the same place.
      entry = SidebarEntry(kind: closed.kind, url: closed.url, title: closed.title)
      entry.customTitle = closed.customTitle
      // Back into the Space it closed in, while that Space is still there.
      let space = closed.spaceID.flatMap(state.space(id:)) ?? state.current
      switch closed.kind {
      case .today:
        // Back into its folder while that folder is still there.
        if let parent = closed.parentID, space.today.contains(where: { $0.id == parent && $0.isFolder }) {
          entry.parentID = parent
        }
        space.today.insert(entry, at: min(closed.index, space.today.count))
      case .favorite:
        entry.pinnedURL = closed.pinnedURL ?? closed.url
        state.favorites.insert(entry, at: min(closed.index, state.favorites.count))
      case .pinned:
        entry.pinnedURL = closed.pinnedURL ?? closed.url
        entry.parentID = closed.parentID
        space.pinned.insert(entry, at: min(closed.index, space.pinned.count))
        state.normalizePinned()
      case .folder:
        return false
      }
    }
    entry.url = closed.url
    if !closed.title.isEmpty { entry.title = closed.title }
    guard let key = closed.restoreKey else {
      if shows { select(entry) }
      changed("reopen")
      return true
    }
    changed("reopen")
    EngineCalls.call("ac_tab_restore_take", profile: coreProfile(for: entry), args: ["key": key]) { [weak self] reply in
      guard let self, !self.closing, self.state.entry(id: entry.id) === entry, !entry.isLive else { return }
      if let saved = reply?["state"] as? String, !saved.isEmpty {
        self.loadingEntry = entry
        let tab = self.coreWindow.restoreTab(saved, profile: self.coreProfile(for: entry), foreground: shows)
        self.loadingEntry = nil
        if let tab, entry.tab !== tab { self.bind(entry, tab) }
      }
      // Without its history (the engine no longer had it), the tab opens on the page it was on.
      if shows { self.select(entry) } else { self.load(entry, foreground: false) }
      self.logState("reopen")
    }
    return true
  }

  // MARK: Saved history

  /// Every tab of a normal window keeps its back/forward list on disk under its sidebar row's id: the engine saves it a
  /// moment after each navigation and at quit (`<profile>/Ray Tab History`, Ardia's), so a relaunch, an update or a
  /// crash brings it back (`savedHistory`). A private window keeps nothing.
  func keepHistory(of entry: SidebarEntry, tab: RayCoreTab) {
    guard !isPrivate, !entry.isFolder else { return }
    EngineCalls.call(
      "ac_tab_restore_tag", profile: coreProfile(for: entry), args: ["tab": Int(tab.tabId), "key": entry.id.uuidString]
    ) { _ in }
  }

  /// The engine's saved navigation state for a sleeping row, when it was saved on the page the row will load and since
  /// history was last cleared (the engine's generation marker).
  func savedHistory(of entry: SidebarEntry) -> String? {
    guard !isPrivate, !entry.isFolder, !entry.url.isEmpty, let file = savedHistoryFile(of: entry),
          let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
          let size = attributes[.size] as? Int, size > 0, size <= 32 << 20,
          let data = try? Data(contentsOf: file),
          let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          saved["version"] as? Int == 1, let state = saved["state"] as? String, !state.isEmpty else { return nil }
    let page = Self.withoutFragment(entry.url)
    guard [saved["url"], saved["virtualUrl"]].contains(where: { ($0 as? String).map(Self.withoutFragment) == page }) else {
      return nil
    }
    let profilePath = coreProfile(for: entry).path
    let marker = (try? String(contentsOfFile: profilePath + "/Ray Tab History Cleared", encoding: .utf8)) ?? ""
    guard saved["generation"] as? String == marker.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
    return state
  }

  func forgetSavedHistory(of entry: SidebarEntry) {
    guard let file = savedHistoryFile(of: entry) else { return }
    try? FileManager.default.removeItem(at: file)
  }

  private func savedHistoryFile(of entry: SidebarEntry) -> URL? {
    let profilePath = coreProfile(for: entry).path
    guard !profilePath.isEmpty else { return nil }
    // The engine names each file by its key's bytes in uppercase hex.
    let name = entry.id.uuidString.utf8.map { String(format: "%02X", $0) }.joined()
    return URL(fileURLWithPath: profilePath).appendingPathComponent("Ray Tab History").appendingPathComponent(name)
  }

  private static func withoutFragment(_ url: String) -> String {
    url.firstIndex(of: "#").map { String(url[..<$0]) } ?? url
  }

  // MARK: Back and forward

  /// The tab Back closes and goes back to: on a Today tab a page opened, with no history of its own, the tab that opened
  /// it, while that is still in this window.
  private func backCloses(_ entry: SidebarEntry?) -> SidebarEntry? {
    guard let entry, entry.kind == .today, entry.isLive, entry.tab?.canGoBack == false, let id = entry.openerID,
          let opener = state.entry(id: id), opener !== entry, !opener.isFolder else { return nil }
    return opener
  }

  var canGoBack: Bool { activeTab?.canGoBack == true || backCloses(activeEntry) != nil }
  var canGoForward: Bool { activeTab?.canGoForward == true }

  /// Back (⌘[, both Back buttons): the page before; on a tab a link opened that has none, the tab closes and the one
  /// that opened it shows.
  func goBack() {
    guard let tab = activeTab else { return }
    if tab.canGoBack { return tab.userGoBack() }
    guard let entry = activeEntry, let opener = backCloses(entry) else { return }
    closingTo = opener
    closeByUser(entry)
    logState("closeAndGoBack")
  }

  func goForward() { activeTab?.userGoForward() }

  /// ⌘-click or a middle click on Back or Forward: that page in a new tab behind this one (http(s) pages only).
  func openHistoryInNewTab(forward: Bool) {
    guard let entry = activeEntry, let tab = activeTab,
          let item = HistoryList.items(tab.navigationEntries, forward: forward).first,
          let url = URL(string: item.url).flatMap(AddressInput.link(fromOtherApp:)) else { return }
    let opened = openToday(url, after: entry, foreground: false)
    opened.unseen = true
    notes.show(Note("Opened in Background Tab", icon: .symbol("plus.square.on.square"), key: "backgroundTab"))
    logState("historyInNewTab")
  }

  var backToolTip: String { activeTab?.canGoBack == false && backCloses(activeEntry) != nil ? "Close Tab and Go Back" : "Back" }

  // MARK: History list

  func toolbarHistory(_ toolbar: PageToolbarView, forward: Bool, from button: HistoryButton) {
    toggleHistoryList(forward: forward, from: button, inSidebar: false)
  }

  func sidebarHistory(_ sidebar: SidebarView, forward: Bool, from button: HistoryButton) {
    toggleHistoryList(forward: forward, from: button, inSidebar: true)
  }

  /// Back's or forward's history list under its button, or closed when it's already open from that button.
  func toggleHistoryList(forward: Bool, from button: HistoryButton, inSidebar: Bool) {
    if historyList != nil, historyButton === button {
      historyPanel?.close()
      return
    }
    guard let entry = activeEntry, entry.isLive, let tab = entry.tab, !tab.closed else { return }
    let items = HistoryList.items(tab.navigationEntries, forward: forward)
    guard !items.isEmpty else { return }
    let key = Self.menuItem(for: #selector(AppController.showHistory(_:))).flatMap(KeyCombo.init(item:))?.display
    let list = HistoryListView(items: items, fullHistoryKey: key, showsFullHistory: !isPrivate)
    list.onChoose = { [weak self, weak tab, weak entry] choice in
      guard let self, let tab, let entry else { return }
      self.historyPanel?.close()
      self.chooseHistory(choice, tab: tab, entry: entry)
    }
    let anchor = PanelAnchor(rect: { [weak self, weak button] in
      guard let self, let button else { return .zero }
      return button.convert(button.bounds, to: self.root)
    }, below: true, align: .leading, button: button, hold: { [weak button] held in button?.isHeld = held })
    historyList = list
    historyButton = button
    historyForward = forward
    historyPanel = panels.open(PanelSpec(
      name: forward ? "forwardHistory" : "backHistory", content: list, anchor: anchor,
      closesOn: [.outsideClick, .escape, .tabSwitch, .windowInactive], overSidebar: inSidebar,
      onReturn: { [weak list] in list?.returnPressed() },
      onClose: { [weak self, weak list] in
        list?.stop()
        guard let self, self.historyList === list else { return }
        self.historyList = nil
        self.historyPanel = nil
        self.historyButton = nil
        self.logState("historyList")
      }))
    HistoryList.favicons.load(items.map(\.url), profile: profile) { [weak self, weak list] in
      list?.reloadIcons()
      self?.logState("historyList")
    }
    logState("historyList")
  }

  private func chooseHistory(_ choice: HistoryListView.Choice, tab: RayCoreTab, entry: SidebarEntry) {
    switch choice {
    case .fullHistory:
      AppController.shared.showHistory(nil)
    case let .item(item, newTab):
      // The tab's history may have moved on since the list opened: only the page it showed.
      let entries = tab.navigationEntries
      guard !tab.closed, let current = entries.firstIndex(where: { $0["current"] as? Bool == true }),
            entries.indices.contains(current + item.offset),
            entries[current + item.offset]["url"] as? String == item.url else { return }
      if newTab, let url = URL(string: item.url).flatMap(AddressInput.link(fromOtherApp:)) {
        openToday(url, after: entry, foreground: false)
      } else {
        tab.userGoToOffset(item.offset)
      }
    }
    logState("historyList")
  }

  private static func menuItem(for action: Selector, in menu: NSMenu? = NSApp.mainMenu) -> NSMenuItem? {
    for item in menu?.items ?? [] {
      if item.action == action { return item }
      if let found = menuItem(for: action, in: item.submenu) { return found }
    }
    return nil
  }

  func openHistoryList(forward: Bool, inSidebar: Bool) -> Bool {
    guard let button = inSidebar ? sidebar.historyButton(forward: forward) : toolbar.historyButton(forward: forward) else { return false }
    toggleHistoryList(forward: forward, from: button, inSidebar: inSidebar)
    return historyList != nil
  }

  func pressHistoryButton(forward: Bool, inSidebar: Bool, how: String) -> Bool {
    guard let button = inSidebar ? sidebar.historyButton(forward: forward) : toolbar.historyButton(forward: forward) else { return false }
    return button.simulatePress(how)
  }

  func historyListAction(_ action: String, index: Int = 0, newTab: Bool = false) -> Bool {
    guard let list = historyList else { return false }
    switch action {
    case "pick": list.choose(index, newTab: newTab)
    case "up": list.move(-1)
    case "down": list.move(1)
    case "return": list.returnPressed()
    default: return false
    }
    logState("historyList")
    return true
  }

  var historyListState: [String: Any] {
    var state: [String: Any] = ["open": historyList != nil, "lastPress": HistoryButton.lastPress]
    guard let list = historyList else { return state }
    state["forward"] = historyForward
    state["inSidebar"] = historyButton.map { $0.isDescendant(of: sidebar) } ?? false
    state["items"] = list.items.map { ["title": $0.title, "url": $0.url, "offset": $0.offset] }
    state["highlighted"] = list.highlighted ?? -1
    state["icons"] = list.iconsShown
    state["fullHistory"] = list.subviews.contains { ($0 as? HistoryRowView)?.accessibilityLabel() == "Show Full History" }
    return state
  }
}
