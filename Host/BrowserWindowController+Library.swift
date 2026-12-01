import AppKit

extension BrowserWindowController {
  // MARK: Extensions and downloads

  func downloadsChanged(newlyWaiting: Bool) {
    let items = downloads.items
    let active = items.filter { $0.active && !$0.waiting }
    let progress = active.isEmpty ? nil : active.map(\.fraction).reduce(0, +) / Double(active.count)
    lastDownloadProgress = progress
    sidebar.setDownloads(progress: progress)
    if let downloadsList {
      downloadsList.show(items)
      sizeDownloadsList()
    }
    if newlyWaiting {
      showDownloads()
    } else if let started = items.first, started.active, !downloadsOpen, started.received == 0,
              notedDownload != started.id {
      notedDownload = started.id
      notes.show(downloadNote(started))
    }
    updateDownloadNote(items)
    logState("downloads")
  }

  private static let byteCount: ByteCountFormatter = {
    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    return formatter
  }()

  private func downloadNote(_ item: DownloadsController.Item) -> Note {
    let show = NoteAction("Show") { [weak self] in self?.showDownloads() }
    if item.state == "finished" {
      return Note(item.filename, detail: "Downloaded", icon: .done, actions: [show], spot: .bottomLeading, key: "download")
    }
    let detail = item.total > 0
      ? "\(Self.byteCount.string(fromByteCount: Int64(item.received))) of \(Self.byteCount.string(fromByteCount: Int64(item.total)))"
      : "Downloading"
    return Note(item.filename, detail: detail, icon: .progress(item.fraction), actions: [show], spot: .bottomLeading,
                lasts: .held, key: "download")
  }

  private func updateDownloadNote(_ items: [DownloadsController.Item]) {
    guard let id = notedDownload else { return }
    guard let item = items.first(where: { $0.id == id }), item.active || item.state == "finished" else {
      notedDownload = nil
      return notes.dismiss(key: "download")
    }
    if !item.active { notedDownload = nil }
    notes.update(key: "download") { $0 = downloadNote(item) }
  }

  /// The downloads list in the Library sheet, which rises out of the sidebar's footer (`// MARK: Library`); with the
  /// sidebar hidden, it comes out first and stays out while the sheet is open.
  var downloadsOpen: Bool { librarySheet?.tab == .downloads && downloadsList != nil }

  func showDownloads() {
    guard !downloadsOpen else { return }
    notes.dismiss(key: "download")
    downloads.loadHistory()
    let sheet = openLibrarySheet()
    bookmarksList?.endRename(commit: true)
    bookmarksList = nil
    let list = DownloadsListView(frame: .zero)
    list.width = sheet.bodySize.width
    list.showsHeader = false
    list.controller = downloads
    list.onClose = { [weak self] in self?.closeLibrary() }
    list.show(downloads.items)
    downloadsList = list
    libraryTab = .downloads
    sheet.show(.downloads, content: downloadsScroll(list, in: sheet))
    sizeDownloadsList()
    logState("downloads")
  }

  private func downloadsScroll(_ list: DownloadsListView, in sheet: LibrarySheetView) -> NSView {
    let scroll = NSScrollView(frame: NSRect(origin: .zero, size: sheet.bodySize))
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.scrollerStyle = .overlay
    scroll.autoresizingMask = [.width, .height]
    let document = FlippedView()
    document.addSubview(list)
    scroll.documentView = document
    return scroll
  }

  private func sizeDownloadsList() {
    guard let list = downloadsList, let sheet = librarySheet else { return }
    let height = list.fittingSize.height
    list.frame = NSRect(x: 0, y: 0, width: sheet.bodySize.width, height: height)
    list.superview?.setFrameSize(NSSize(width: sheet.bodySize.width, height: max(height, sheet.bodySize.height)))
  }

  // MARK: Library

  var libraryOpen: Bool { librarySheet != nil }

  private var librarySheet: LibrarySheetView? { sidebar.librarySheet }

  /// The sheet, made and risen if it isn't open. Panels close (the sheet takes the sidebar's bottom); a hidden sidebar
  /// peeks and stays out.
  private func openLibrarySheet() -> LibrarySheetView {
    if let sheet = librarySheet { return sheet }
    panels.close()
    if state.sidebarHidden && !peeking { beginPeek() }
    sidebar.layoutSubtreeIfNeeded()
    var frame = sidebar.libraryFrame
    frame.size.height += LibrarySheetView.radius
    let sheet = LibrarySheetView(frame: frame)
    sheet.onSwitch = { [weak self] tab in tab == .downloads ? self?.showDownloads() : self?.showBookmarks() }
    sheet.onAccessory = { [weak self] tab, button in
      if tab == .downloads { self?.downloadsList?.openFolder() } else { self?.bookmarksList?.showAddMenu(under: button) }
    }
    sidebar.librarySheet = sheet
    sheet.layoutSubtreeIfNeeded()
    (sidebar.downloadsAnchor as? HoverIconButton)?.isHeld = true
    libraryMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { [weak self] event in
      guard let self, event.window === self.window, let sheet = self.librarySheet else { return event }
      if event.type == .keyDown {
        if event.keyCode == 53, !(self.window.firstResponder is NSTextView) {
          self.closeLibrary()
          return nil
        }
        return event
      }
      let point = self.sidebar.convert(event.locationInWindow, from: nil)
      if !self.sidebar.bounds.contains(point) || (!sheet.frame.contains(point) && point.y < sheet.frame.minY - 1
        && !self.sidebar.downloadsAnchor.frame.contains(point)) {
        self.closeLibrary()
      }
      return event
    }
    return sheet
  }

  func closeLibrary() {
    guard let sheet = librarySheet else { return }
    if let libraryMonitor { NSEvent.removeMonitor(libraryMonitor) }
    libraryMonitor = nil
    bookmarksList?.endRename(commit: true)
    bookmarksList = nil
    downloadsList = nil
    sidebar.librarySheet = nil
    (sidebar.downloadsAnchor as? HoverIconButton)?.isHeld = false
    _ = sheet
    if let tab = activeTab, window.firstResponder === window || window.firstResponder == nil { focusPage(tab) }
    logState("downloads")
    logState("bookmarks")
    // A peeking sidebar stays out while the pointer is on it (closing from the Library's own button closed it too); away
    // from it, it goes as any peek does.
    if state.sidebarHidden, peeking, !pointerHoldsPeek { schedulePeekEnd() }
  }

  /// The footer's Library button: closes it when open, else opens Downloads while a file comes in or one waits for an
  /// answer, else the tab it was on last.
  func toggleLibrary() {
    if librarySheet != nil { return closeLibrary() }
    if downloads.items.contains(where: { $0.active || $0.waiting }) || libraryTab == .downloads {
      showDownloads()
    } else {
      showBookmarks()
    }
  }

  func chooseLibraryTab(_ tab: LibrarySheetView.Tab) -> Bool {
    guard let sheet = librarySheet else { return false }
    sheet.choose(tab)
    return true
  }

  var libraryDebug: [String: Any] {
    ["open": librarySheet.map { $0.tab.rawValue as Any } ?? NSNull(), "last": libraryTab.rawValue,
     "button": sidebar.downloadsAnchor.accessibilityLabel() ?? "", "dockOffset": sidebar.spaceDockOffset,
     "sheet": librarySheet?.debug ?? NSNull(), "progress": sidebar.libraryProgress]
  }

  func toggleDownloads() {
    downloadsOpen ? closeLibrary() : showDownloads()
  }

  // MARK: Bookmarks

  var bookmarksOpen: Bool { librarySheet?.tab == .bookmarks && bookmarksList != nil }

  func showBookmarks(reveal id: String? = nil, rename: Bool = false) {
    Bookmarks.shared.start()
    if let list = bookmarksList, bookmarksOpen {
      if let id { list.reveal(id, rename: rename) }
      return
    }
    let sheet = openLibrarySheet()
    downloadsList = nil
    let list = BookmarksPanelView(frame: .zero)
    list.width = sheet.bodySize.width
    list.maxHeight = sheet.bodySize.height
    list.inSheet = true
    list.canPin = !isPrivate
    list.canBookmarkTab = { [weak self] in self?.bookmarkableURL != nil }
    list.onOpen = { [weak self] node, foreground in
      guard let self, let url = node.url else { return }
      if foreground { self.closeBookmarks() }
      self.openBookmark(url, foreground: foreground)
    }
    list.onOpenAll = { [weak self] folder in
      self?.closeBookmarks()
      self?.openBookmarks(folder)
    }
    list.onPin = { [weak self] node in
      self?.closeBookmarks()
      self?.pinBookmark(node)
    }
    list.onCopy = { [weak self] url in
      let pasteboard = Self.pasteboard
      pasteboard.clearContents()
      pasteboard.setString(url, forType: .string)
      self?.notes.show(.copied("Copied Link") { button in
        guard let link = URL(string: url) else { return }
        NSSharingServicePicker(items: [link]).show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
      })
    }
    list.onDelete = { [weak self] removed in
      self?.notes.show(Note("Deleted “\(BookmarksMenu.menuTitle(removed.title))”", icon: .symbol("trash"),
                            actions: [NoteAction("Undo") { Bookmarks.shared.restore(removed) }], key: "bookmarkDeleted"))
    }
    list.onBookmarkTab = { [weak self] in self?.bookmarkTab() }
    list.onManager = { [weak self] in
      self?.closeBookmarks()
      AppController.shared.openPage("ray://bookmarks")
    }
    list.onClose = { [weak self] in self?.closeLibrary() }
    list.onChange = { [weak self] in self?.logState("bookmarks") }
    bookmarksList = list
    libraryTab = .bookmarks
    sheet.show(.bookmarks, content: list)
    window.makeFirstResponder(list.field)
    if let id { list.reveal(id, rename: rename) }
    logState("bookmarks")
  }

  func closeBookmarks() { if bookmarksOpen { closeLibrary() } }

  func toggleBookmarks() { bookmarksOpen ? closeBookmarks() : showBookmarks() }

  func pressBookmarksButton() -> Bool {
    guard let button = sidebar.bookmarksAnchor as? NSButton, !button.isHiddenOrHasHiddenAncestor else { return false }
    if bookmarksOpen {
      button.performClick(nil)
    } else {
      showBookmarks()
    }
    return true
  }

  var bookmarkableURL: String? {
    guard let url = activeEntry?.currentURL, !url.isEmpty, Self.isPinnable(url) else { return nil }
    return url
  }

  /// Bookmarks › Bookmark This Tab…: at the end of the bookmarks bar, its name ready to type, in the panel; a page
  /// already bookmarked is shown there instead.
  func bookmarkTab() {
    guard let url = bookmarkableURL, let entry = activeEntry else { return }
    Bookmarks.shared.start()
    if let existing = Bookmarks.shared.bookmark(for: url) { return showBookmarks(reveal: existing.id) }
    let title = entry.isLive ? (entry.tab?.title ?? entry.displayTitle) : entry.displayTitle
    Bookmarks.shared.add(url: url, title: title) { [weak self] id in self?.showBookmarks(reveal: id, rename: true) }
  }

  func bookmarkAllTabs() {
    let links = state.today.filter { !$0.isFolder && Self.isPinnable($0.currentURL) }
      .map { (url: $0.currentURL, title: $0.displayTitle) }
    guard !links.isEmpty else { return }
    Bookmarks.shared.start()
    Bookmarks.shared.addFolder("Saved Tabs", links: links) { [weak self] id in self?.showBookmarks(reveal: id, rename: true) }
  }

  func openBookmark(_ url: String, foreground: Bool) {
    guard Self.isPinnable(url) else { return }
    lastBookmarkOpened = ["url": url, "foreground": foreground]
    if showNativeSettings(for: url) { return }
    _ = openToday(url, after: nil, foreground: foreground)
  }

  static let openAllWithoutAsking = 15

  func openBookmarks(_ folder: Bookmark, confirmed: Bool = false) {
    let links = folder.links.filter(\.opens).compactMap(\.url)
    guard !links.isEmpty else { return }
    if links.count > Self.openAllWithoutAsking, !confirmed {
      openAllAsked = links.count
      var close: (() -> Void)?
      let question = PanelQuestion(
        title: "Open \(links.count) tabs?", message: "", answers: [("Cancel", false, false), ("Open", true, false)]
      ) { [weak self] index in
        close?()
        if index == 1 { self?.openBookmarks(folder, confirmed: true) }
      }
      let handle = panels.open(PanelSpec(
        name: "openAllBookmarks", content: question, anchor: questionAnchor, closesOn: [.escape, .windowInactive],
        asks: true, onReturn: { [weak self] in
          close?()
          self?.openBookmarks(folder, confirmed: true)
        }))
      close = { handle.close() }
      openAllQuestion = question
      logState("bookmarks")
      return
    }
    lastBookmarkOpened = ["folder": folder.id, "count": links.count]
    let entries = links.map { openToday($0, after: nil, foreground: false) }
    if let first = entries.first { select(first) }
  }

  /// Add to Pinned: the bookmark, or the folder with what's in it (closed), at the end of Pinned, asleep until opened. A page
  /// already pinned or a favorite isn't added twice (one open in Today is); only pages Ray opens. The bookmarks stay.
  func pinBookmark(_ node: Bookmark) {
    guard !isPrivate else { return }
    var known = Set((state.favorites + state.pinned).filter { !$0.isFolder }.map { $0.pinnedURL ?? $0.url })
    var added: [SidebarEntry] = []
    func add(_ node: Bookmark, in parent: UUID?) {
      if let url = node.url {
        guard node.opens, known.insert(url).inserted else { return }
        let entry = SidebarEntry(kind: .pinned, url: url, title: node.title)
        entry.parentID = parent
        added.append(entry)
        return
      }
      let folder = SidebarEntry.folder(BookmarkRowView.title(of: node), in: parent)
      folder.isOpen = false
      added.append(folder)
      let before = added.count
      node.children.forEach { add($0, in: folder.id) }
      if added.count == before { added.removeLast() }
    }
    add(node, in: nil)
    guard !added.isEmpty else {
      notes.show(Note("Already in Pinned", icon: .symbol("pin"), key: "bookmarkPinned"))
      return
    }
    state.pinned += added
    state.normalizePinned()
    changed("pinBookmark")
  }

  var bookmarksState: [String: Any] {
    [
      "open": bookmarksOpen, "panel": bookmarksList?.debug ?? NSNull(), "loaded": Bookmarks.shared.loaded,
      "count": Bookmarks.shared.allLinks.count, "lastOpened": lastBookmarkOpened ?? NSNull(),
      "openAllAsked": openAllAsked ?? NSNull(),
      "button": {
        let button = sidebar.bookmarksAnchor
        guard !button.isHidden, let height = window.contentView?.bounds.height else { return "" }
        let frame = button.convert(button.bounds, to: nil)
        return String(format: "%.1f,%.1f,%.1f,%.1f", frame.minX, height - frame.maxY, frame.width, frame.height)
      }(),
    ]
  }
}
