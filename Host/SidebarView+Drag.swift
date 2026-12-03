import AppKit

final class SidebarDrag {
  let entry: SidebarEntry
  let view: NSView
  let press: NSPoint
  var ghost: NSView?
  var pointer: NSPoint
  var grab = NSPoint.zero
  var lifted = false
  var target: SidebarDropTarget?
  var placed = false
  /// The other selected tabs, dragged with the held one: their rows leave the list while it's lifted, the gap opens for
  /// all of them, and the ghost is a stack with their count (owner's pick 1 of `docs/mocks/pinned-row-button.html`).
  var followers: [SidebarEntry] = []
  var followerIDs: Set<ObjectIdentifier> { Set(followers.map(ObjectIdentifier.init)) }
  /// Rows the gap opens: the held tab and its followers.
  var gapRows: Int { 1 + followers.count }

  init(entry: SidebarEntry, view: NSView, press: NSPoint) {
    self.entry = entry
    self.view = view
    self.press = press
    pointer = press
  }
}

/// The lifted ghost of several selected tabs, Phi's look (owner's pick 1): the held row on top, up to two of the others
/// as cards 4 pt apart behind it, and how many there are in the profile's colour at its top right. Its frame is the held
/// row's (drop targets measure it as one row); the cards and the count reach past it.
final class DragStack: NSView {
  static let step: CGFloat = 4
  let count: Int
  let cards: Int
  private let badge = DragCountBadge()

  init(top: NSView, behind: [NSView], count: Int, frame: NSRect, isTile: Bool) {
    self.count = count
    cards = isTile ? 0 : behind.count
    super.init(frame: frame)
    wantsLayer = true
    layer?.masksToBounds = false
    let size = frame.size
    if !isTile {
      // The farthest card first, so the nearer ones sit over it.
      for (index, card) in behind.enumerated().reversed() {
        let offset = Self.step * CGFloat(index + 1)
        card.frame = NSRect(x: offset, y: offset, width: size.width, height: size.height)
        addSubview(card)
      }
    }
    top.frame = NSRect(origin: .zero, size: size)
    addSubview(top)
    badge.text = "\(count)"
    let badgeSize = badge.fittingSize
    badge.frame = NSRect(x: size.width - badgeSize.width + 6, y: -7, width: badgeSize.width, height: badgeSize.height)
    addSubview(badge)
  }

  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The stack's count: white or black (whichever reads) on the profile's colour, a 20 pt capsule.
final class DragCountBadge: NSView {
  private let label = NSTextField(labelWithString: "")
  var text: String {
    get { label.stringValue }
    set { label.stringValue = newValue; needsLayout = true }
  }

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    label.font = .systemFont(ofSize: 12, weight: .semibold)
    label.alignment = .center
    addSubview(label)
  }

  required init?(coder: NSCoder) { nil }
  override var wantsUpdateLayer: Bool { true }
  override var fittingSize: NSSize {
    NSSize(width: max(20, ceil(label.intrinsicContentSize.width) + 12), height: 20)
  }

  override func updateLayer() {
    layer?.backgroundColor = ProfileColor.accent.cgColor
    layer?.cornerRadius = bounds.height / 2
    layer?.shadowOpacity = 0.25
    layer?.shadowRadius = 1.5
    layer?.shadowOffset = CGSize(width: 0, height: -1)
    label.textColor = ProfileColor.foreground(on: ProfileColor.accent)
  }

  override func layout() {
    super.layout()
    let height = ceil(label.intrinsicContentSize.height)
    label.frame = NSRect(x: 0, y: (bounds.height - height) / 2, width: bounds.width, height: height)
  }
}

extension SidebarView {
  // MARK: Drag and drop

  func pointer(_ event: NSEvent, on view: NSView & Liftable, entry: SidebarEntry) {
    let point = convert(event.locationInWindow, from: nil)
    switch event.type {
    case .leftMouseDown:
      guard drag == nil else { return }
      drag = SidebarDrag(entry: entry, view: view, press: point)
    case .leftMouseDragged:
      guard let drag, drag.view === view else { return }
      drag.pointer = point
      if !drag.lifted {
        guard hypot(point.x - drag.press.x, point.y - drag.press.y) >= Self.liftDistance, lift(drag) else { return }
      }
      follow(drag)
    case .leftMouseUp:
      guard let drag, drag.view === view else { return }
      drag.pointer = point
      if !drag.lifted, drag.entry.isFolder {
        self.drag = nil
        delegate?.sidebar(self, perform: .toggleFolder, on: drag.entry)
        return
      }
      if !drag.lifted, pendingClear === drag.entry { clearSelection() }
      pendingClear = nil
      drop(drag, copying: event.modifierFlags.contains(.option))
    default:
      break
    }
  }

  private func lift(_ drag: SidebarDrag) -> Bool {
    // The press may have changed the lists (selecting reloads them); only lift what the view still shows.
    guard shownViews.contains(where: { $0.0 === drag.view && $0.1 === drag.entry }) else {
      self.drag = nil
      return false
    }
    // The pressed view keeps getting the mouse events (AppKit stops sending them to a view that leaves its superview), so
    // it stays put, invisible, and a lifted copy follows the pointer above everything.
    let frame = drag.view.convert(drag.view.bounds, to: self)
    drag.grab = NSPoint(x: drag.press.x - frame.minX, y: drag.press.y - frame.minY)
    drag.lifted = true
    let icon = delegate?.sidebarIcon(for: drag.entry)
    let ghost: NSView & Liftable
    if drag.view is FavoriteTileView {
      let tile = FavoriteTileView()
      tile.show(drag.entry, icon: icon, selected: drag.entry === active)
      ghost = tile
    } else {
      let row = SidebarRowView()
      row.show(drag.entry, icon: icon, selected: drag.entry === active)
      ghost = row
    }
    if selection.count > 1, selection.contains(where: { $0 === drag.entry }), !drag.entry.isFolder {
      drag.followers = selection.filter { $0 !== drag.entry && !$0.isFolder }
    }
    ghost.frame = frame
    ghost.setLifted(true)
    let lifted: NSView = drag.followers.isEmpty ? ghost : DragStack(top: ghost, behind: drag.followers.prefix(2).map { entry in
      let card = SidebarRowView()
      card.show(entry, icon: delegate?.sidebarIcon(for: entry), selected: false)
      card.setLifted(true)
      return card
    }, count: 1 + drag.followers.count, frame: frame, isTile: drag.view is FavoriteTileView)
    addSubview(lifted)
    drag.ghost = lifted
    drag.view.alphaValue = 0
    let link = displayLink(target: self, selector: #selector(autoscrollStep(_:)))
    link.add(to: .main, forMode: .common)
    autoscroll = link
    return true
  }

  private func follow(_ drag: SidebarDrag) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    drag.ghost?.setFrameOrigin(NSPoint(x: drag.pointer.x - drag.grab.x, y: drag.pointer.y - drag.grab.y))
    CATransaction.commit()
    retarget(drag)
  }

  private static func folderBand(_ folder: SidebarEntry) -> CGFloat {
    (folder.isOpen ?? true) ? rowHeight / 4 : rowHeight * 0.42
  }

  static let springDelay: TimeInterval = 0.6

  private func retarget(_ drag: SidebarDrag) {
    let target = dropTarget(for: drag)
    guard target != drag.target else { return }
    springOpen?.cancel()
    springOpen = nil
    if case .folder(let id)? = target, let folder = (pinned + today).first(where: { $0.id == id }), !(folder.isOpen ?? true) {
      let work = DispatchWorkItem { [weak self, weak drag] in
        guard let self, let drag, self.drag === drag, drag.target == .folder(id), !(folder.isOpen ?? true) else { return }
        self.delegate?.sidebar(self, perform: .toggleFolder, on: folder)
        drag.target = nil
        self.retarget(drag)
      }
      springOpen = work
      DispatchQueue.main.asyncAfter(deadline: .now() + Self.springDelay, execute: work)
    }
    // A tick each time the tab finds a new place (not on lifting it, nor when it leaves every place).
    if drag.placed, target != nil, RaySettings.shared[.tabReorderHaptics] {
      NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
      Self.hapticTicks += 1
    }
    drag.placed = true
    drag.target = target
    needsLayout = true
    layoutSubtreeIfNeeded()
  }

  private func dropTarget(for drag: SidebarDrag) -> SidebarDropTarget? {
    let point = drag.pointer
    guard point.x > -40, point.x < bounds.width + 40 else { return nil }
    let inset = Self.inset
    if point.y < scrollView.frame.minY {
      if drag.entry.isFolder { return nil }
      let others = favorites.filter { $0 !== drag.entry }.count
      let count = others + 1
      let columns = min(count, 4)
      let rows = Int(ceil(Double(count) / Double(columns)))
      // A sidebar narrower than its tiles' gaps would divide by nothing: Int(inf) traps.
      let tileWidth = max(1, (bounds.width - inset * 2 - CGFloat(columns - 1) * 8) / CGFloat(columns))
      let column = min(max(Int((point.x - inset) / (tileWidth + 8)), 0), columns - 1)
      let row = min(max(Int((point.y - tilesView.frame.minY) / (Self.tileHeight + 8)), 0), rows - 1)
      // Into favorites from elsewhere, they light up as a whole and the tab goes at the end.
      if drag.entry.kind != .favorite { return .favorites(others) }
      return .favorites(min(row * columns + column, others))
    }
    // With no favorites, the Space's name above the list is the way up to them: a tab over it opens the Add to
    // Favorites slot (the strip above the list was all that was left once the name came in).
    if !drag.entry.isFolder, drag.entry.kind != .favorite, !spaceHeader.isHidden,
       !favorites.contains(where: { $0 !== drag.entry }), convert(point, to: content).y < listTop {
      return .favorites(0)
    }
    let height = Self.rowHeight
    // Measured from the list's first row (the Space's name sits above it).
    let centre = convert(point, to: content).y - listTop - drag.grab.y + (drag.ghost?.frame.height ?? height) / 2
    let top = centre - height / 2
    let rest = visibleTree(pinned, without: drag.entry, hiding: drag.followerIDs)
    let pinnedCount = rest.count
    let restCount = pinned.count - (pinned.filter { $0 === drag.entry }.count
      + pinned.filter { drag.entry.isFolder && isInside($0, drag.entry) }.count)
    // With nothing pinned, the pinned gap opens once the tab reaches the top half of New Tab; while it's open, all of it
    // down to the divider pins (no flicker at the edge). While a gap is open in the pinned rows, the divider sits a row
    // lower; measure against where it shows.
    let pinning: Bool, gapOpen: Bool
    switch drag.target {
    case .pinned: (pinning, gapOpen) = (true, true)
    case .folder: (pinning, gapOpen) = (true, false)
    default: (pinning, gapOpen) = (false, false)
    }
    let slots = pinnedCount + (gapOpen ? drag.gapRows : 0)
    let lineY = CGFloat(slots) * height + 12
    let newTabY = slots > 0 ? lineY + 30 - height / 2 : 0
    func index(_ value: CGFloat, _ count: Int) -> Int { min(max(Int((value / height).rounded()), 0), count) }
    let pinLimit = pinnedCount > 0 ? newTabY + height / 2 : pinning ? lineY : height / 2
    if centre < pinLimit {
      // The middle half of an open folder's row drops into it (Crest's band; Ardia uses the middle two thirds); a closed
      // folder's takes nearly all of it, since nothing shows below it to aim between.
      let over = Int(floor(centre / height))
      if over >= 0, over < rest.count, rest[over].entry.isFolder,
         abs(centre - (CGFloat(over) + 0.5) * height) < Self.folderBand(rest[over].entry) {
        return .folder(rest[over].entry.id)
      }
      let gap = index(top, pinnedCount)
      let above = gap > 0 ? rest[gap - 1] : nil
      let below = gap < rest.count ? rest[gap] : nil
      // Between rows the gap can sit at any level the neighbours allow; how far right the tab is picks it.
      let deepest = above.map { $0.entry.isFolder && ($0.entry.isOpen ?? true) ? $0.depth + 1 : $0.depth } ?? 0
      let shallowest = min(below?.depth ?? 0, deepest)
      let wanted = Int((((drag.ghost?.frame.minX ?? 0) - Self.inset) / Self.folderIndent).rounded())
      let depth = min(max(wanted, shallowest), deepest)
      var parent: UUID?
      if depth > 0, let above {
        if above.entry.isFolder && depth == above.depth + 1 {
          parent = above.entry.id
        } else {
          var node: SidebarEntry? = above.entry
          var level = above.depth
          while let current = node, level >= depth {
            node = current.parentID.flatMap { id in pinned.first { $0.id == id } }
            level -= 1
          }
          parent = node?.id
        }
      }
      return .pinned(below?.index ?? restCount, parent: parent)
    }
    return todayTarget(for: drag, at: centre - newTabY - height)
  }

  /// Where a drag lands in Today, `centre` measured from the top of its first row. Today folders are one level: a tab
  /// drops into one (its row's middle half, or between its tabs, as far right as they sit), a folder only between the
  /// top-level rows.
  private func todayTarget(for drag: SidebarDrag, at centre: CGFloat) -> SidebarDropTarget {
    let height = Self.rowHeight
    let rest = visibleTree(today, without: drag.entry, hiding: drag.followerIDs)
    let dragged = today.contains { $0 === drag.entry } ? (drag.entry.isFolder ? today.filter { $0 === drag.entry || $0.parentID == drag.entry.id }.count : 1) : 0
    let restCount = today.count - dragged
    let over = Int(floor(centre / height))
    if !drag.entry.isFolder, over >= 0, over < rest.count, rest[over].entry.isFolder,
       abs(centre - (CGFloat(over) + 0.5) * height) < Self.folderBand(rest[over].entry) {
      return .folder(rest[over].entry.id)
    }
    var gap = min(max(Int(((centre - height / 2) / height).rounded()), 0), rest.count)
    if drag.entry.isFolder {
      // Past the tabs of the folder it would land in.
      while gap < rest.count, rest[gap].depth > 0 { gap += 1 }
      return .today(gap < rest.count ? rest[gap].index : restCount, parent: nil)
    }
    let above = gap > 0 ? rest[gap - 1] : nil
    let below = gap < rest.count ? rest[gap] : nil
    let deepest = above.map { $0.entry.isFolder && ($0.entry.isOpen ?? true) ? 1 : $0.depth } ?? 0
    let shallowest = min(below?.depth ?? 0, deepest)
    let wanted = Int((((drag.ghost?.frame.minX ?? 0) - Self.inset) / Self.folderIndent).rounded())
    let depth = min(max(wanted, shallowest), deepest)
    let parent = depth > 0 ? above.flatMap { $0.entry.isFolder ? $0.entry.id : $0.entry.parentID } : nil
    return .today(below?.index ?? restCount, parent: parent)
  }

  @objc private func autoscrollStep(_ link: CADisplayLink) {
    guard let drag, drag.lifted else { return }
    let frame = scrollView.frame
    let y = drag.pointer.y
    guard y >= frame.minY else { return }
    let speed: CGFloat
    if y < frame.minY + Self.scrollEdge {
      speed = -ceil((frame.minY + Self.scrollEdge - y) / 4)
    } else if y > frame.maxY - Self.scrollEdge {
      speed = ceil((y - (frame.maxY - Self.scrollEdge)) / 4)
    } else {
      return
    }
    let clip = scrollView.contentView
    let limit = max(0, content.frame.height - clip.bounds.height)
    let next = min(max(clip.bounds.origin.y + speed, 0), limit)
    guard next != clip.bounds.origin.y else { return }
    clip.scroll(to: NSPoint(x: 0, y: next))
    scrollView.reflectScrolledClipView(clip)
    retarget(drag)
  }

  private func drop(_ drag: SidebarDrag, copying: Bool = false) {
    self.drag = nil
    springOpen?.cancel()
    springOpen = nil
    guard drag.lifted else { return }
    autoscroll?.invalidate()
    autoscroll = nil
    let target = dropTarget(for: drag)
    var frames: [UUID: NSRect] = [:]
    for (view, entry) in shownViews where view !== drag.view {
      guard let parent = view.superview else { continue }
      let frame = view.layer?.animation(forKey: "slide.position") != nil ? view.layer?.presentation()?.frame : nil
      frames[entry.id] = convert(frame ?? view.frame, from: parent)
    }
    frames[drag.entry.id] = drag.ghost?.frame
    // The followers come out of the stack, not from the rows they left.
    for follower in drag.followers { frames[follower.id] = drag.ghost?.frame }
    drag.ghost?.removeFromSuperview()
    drag.view.alphaValue = 1
    landing = frames
    let together = selection.count > 1 && selection.contains { $0 === drag.entry }
      ? [drag.entry] + selection.filter { $0 !== drag.entry } : []
    if let target {
      if copying, together.isEmpty, !drag.entry.isFolder {
        delegate?.sidebar(self, duplicate: drag.entry, to: target)
      } else if together.isEmpty {
        delegate?.sidebar(self, move: drag.entry, to: target)
      } else {
        clearSelection()
        delegate?.sidebar(self, move: together, to: target)
      }
    }
    pendingShow?()
    needsLayout = true
    layoutSubtreeIfNeeded()
  }

  /// A Space switch while the list is being worked on: a rename keeps what's typed (Done), a dragged row goes back where
  /// it was (nothing moves), so neither lands in the other Space's list.
  func endInteractionsForSpaceSwitch() {
    pendingRename = nil
    for (row, _) in renameRows { row.pressDone() }
    if let drag, drag.entry !== dropPlaceholder {
      self.drag = nil
      springOpen?.cancel()
      springOpen = nil
      autoscroll?.invalidate()
      autoscroll = nil
      drag.ghost?.removeFromSuperview()
      drag.view.alphaValue = 1
      pendingShow?()
      needsLayout = true
    }
  }

  // MARK: Drops from elsewhere

  /// A link dragged from a page, a file from Finder or text from anywhere: the same gap a dragged tab opens shows where it
  /// lands, and it opens there as a tab (text as a search). Never a tab of Ray's own: those drag by hand.
  static let droppedTypes: [NSPasteboard.PasteboardType] = [.URL, .fileURL, .string]
  static let dropLimit = 20
  var hasExternalDrag: Bool { drag?.entry === dropPlaceholder }

  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    onExternalDrag?(true)
    return externalDragMoved(sender)
  }
  override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { externalDragMoved(sender) }
  override func draggingExited(_ sender: NSDraggingInfo?) { endExternalDrag() }
  override func draggingEnded(_ sender: NSDraggingInfo) { endExternalDrag() }

  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    let items = Self.droppedItems(sender.draggingPasteboard)
    return dropItems(items, at: convert(sender.draggingLocation, from: nil))
  }

  private func externalDragMoved(_ sender: NSDraggingInfo) -> NSDragOperation {
    guard !Self.droppedItems(sender.draggingPasteboard).isEmpty else { return [] }
    return showExternalDrag(at: convert(sender.draggingLocation, from: nil)) ? .copy : []
  }

  @discardableResult
  private func showExternalDrag(at point: NSPoint) -> Bool {
    if drag == nil {
      let external = SidebarDrag(entry: dropPlaceholder, view: self, press: point)
      external.lifted = true
      external.grab = NSPoint(x: 0, y: Self.rowHeight / 2)
      drag = external
    }
    guard let drag, drag.entry === dropPlaceholder else { return false }
    drag.pointer = point
    retarget(drag)
    return drag.target != nil
  }

  private func endExternalDrag() {
    guard let drag, drag.entry === dropPlaceholder else { return }
    self.drag = nil
    springOpen?.cancel()
    springOpen = nil
    pendingShow?()
    needsLayout = true
    onExternalDrag?(false)
  }

  func dropItems(_ items: [SidebarDroppedItem], at point: NSPoint) -> Bool {
    showExternalDrag(at: point)
    let target = drag.flatMap { $0.entry === dropPlaceholder ? dropTarget(for: $0) : nil }
    endExternalDrag()
    guard let target, !items.isEmpty else { return false }
    return delegate?.sidebar(self, drop: Array(items.prefix(Self.dropLimit)), to: target) ?? false
  }

  static func droppedItems(_ pasteboard: NSPasteboard) -> [SidebarDroppedItem] {
    let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] ?? []
    if !urls.isEmpty {
      return urls.prefix(dropLimit).map { $0.isFileURL ? .file($0) : .link($0.absoluteString) }
    }
    guard let text = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
          text.count <= 8_192 else { return [] }
    return [.text(text)]
  }

  /// Which view takes a drag at a point in window coordinates with the top left as origin, as AppKit picks it
  /// (`_hitTest:dragTypes:`); nil when none.
  static func debugDragDestination(in window: NSWindow, at point: NSPoint) -> String? {
    #if RAY_TEST_HOOKS
    guard let content = window.contentView else { return nil }
    let location = NSPoint(x: point.x, y: content.bounds.height - point.y)
    let types = Set(droppedTypes)
    // AppKit's choice: the frontmost, deepest shown view under the point registered for one of the drag's types. Its private
    // `_hitTest:dragTypes:` hung the app when called from here.
    func target(_ view: NSView, _ point: NSPoint) -> NSView? {
      guard !view.isHidden, view.alphaValue > 0, view.frame.contains(point) else { return nil }
      let local = view.convert(point, from: view.superview)
      for sub in view.subviews.reversed() { if let hit = target(sub, local) { return hit } }
      return Set(view.registeredDraggedTypes).isDisjoint(with: types) ? nil : view
    }
    return target(content, content.superview.map { content.convert(location, to: $0) } ?? location)
      .map { String(describing: type(of: $0)) }
    #else
    return nil
    #endif
  }

  func debugDrop(_ items: [SidebarDroppedItem], atWindowPoint point: NSPoint) -> Bool {
    guard let height = window?.contentView?.bounds.height else { return false }
    layoutSubtreeIfNeeded()
    return dropItems(items, at: convert(NSPoint(x: point.x, y: height - point.y), from: nil))
  }

  func isInside(_ entry: SidebarEntry, _ folder: SidebarEntry) -> Bool {
    let list = today.contains { $0 === folder } ? today : pinned
    var parent = entry.parentID
    var steps = 0
    while let id = parent, steps < 64 {
      if id == folder.id { return true }
      parent = list.first { $0.id == id }?.parentID
      steps += 1
    }
    return false
  }

  var shownViews: [(NSView, SidebarEntry)] {
    Array(zip(tiles as [NSView], favorites)) + Array(zip(pinnedRows as [NSView], pinned))
      + Array(zip(todayRows as [NSView], today))
  }

  func pressSound(of id: UUID) -> Bool {
    guard let row = shownViews.first(where: { $0.1.id == id })?.0 as? SidebarRowView else { return false }
    return row.pressSound()
  }

  /// For the state log: a lifted drag, its followers and whether any of their rows still shows, the stack's cards and count.
  var debugDrag: [String: Any]? {
    guard let drag, drag.lifted, drag.entry !== dropPlaceholder else { return nil }
    let ids = Set(drag.followers.map(\.id))
    let stack = drag.ghost as? DragStack
    return [
      "held": drag.entry.id.uuidString, "followers": drag.followers.map(\.id.uuidString),
      "followersShown": shownViews.filter { ids.contains($0.1.id) && !$0.0.isHidden }.map(\.1.id.uuidString),
      "cards": stack?.cards ?? 0, "count": stack?.count ?? 1, "gapRows": drag.gapRows,
      "ghost": drag.ghost.map { NSStringFromRect($0.frame) } ?? "",
    ]
  }

  func pressClose(of id: UUID) -> String? {
    guard let row = shownViews.first(where: { $0.1.id == id })?.0 as? SidebarRowView else { return nil }
    return row.pressClose()
  }

  func pressShareMark(of id: UUID) -> Bool {
    guard let row = shownViews.first(where: { $0.1.id == id })?.0 as? SidebarRowView else { return false }
    return row.pressShare()
  }

  var debugFrames: [String: String] {
    guard let window, let height = window.contentView?.bounds.height else { return [:] }
    layoutSubtreeIfNeeded()
    var frames: [String: String] = [:]
    for (view, entry) in shownViews {
      let frame = view.convert(view.bounds, to: nil)
      frames[entry.id.uuidString] = String(format: "%.1f,%.1f,%.1f,%.1f", frame.minX, height - frame.maxY, frame.width, frame.height)
    }
    if !favoriteHint.isHidden {
      let frame = favoriteHint.convert(favoriteHint.bounds, to: nil)
      frames["favoriteHint"] = String(format: "%.1f,%.1f,%.1f,%.1f", frame.minX, height - frame.maxY, frame.width, frame.height)
    }
    for (name, glow) in [("favoritesGlow", favoritesGlow)] where !glow.isHidden {
      let frame = glow.convert(glow.bounds, to: nil)
      frames[name] = String(format: "%.1f,%.1f,%.1f,%.1f", frame.minX, height - frame.maxY, frame.width, frame.height)
    }
    frames["hidden"] = shownViews.filter { view, _ in view.isHidden || (view as? SidebarRowView)?.collapsing == true }.map { $0.1.id.uuidString }.joined(separator: ",")
    frames["litFolder"] = zip(pinnedRows, pinned).first { $0.0.dropTarget }?.1.id.uuidString ?? ""
    frames["renaming"] = renameRows.first { $0.0.isRenaming }?.1.id.uuidString ?? ""
    frames["renameLook"] = renameRows.lazy.compactMap { $0.0.renameLook }.first ?? ""
    if let done = renameRows.lazy.compactMap({ $0.0.doneButtonFrame }).first {
      frames["renameDone"] = String(format: "%.1f,%.1f,%.1f,%.1f", done.minX, height - done.maxY, done.width, done.height)
    }
    frames["hoveredTile"] = zip(tiles, favorites).first { $0.0.hovered }?.1.id.uuidString ?? ""
    frames["hoverShown"] = zip(tiles, favorites).filter { $0.0.hoverShown }.map { $0.1.id.uuidString }.joined(separator: ",")
    frames["tileRing"] = zip(tiles, favorites).filter { $0.0.ringShown }.map { $0.1.id.uuidString }.joined(separator: ",")
    frames["foldSteps"] = String(foldSteps)
    frames["reduceMotion"] = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? "1" : "0"
    frames["collapsing"] = zip(pinnedRows, pinned).filter { $0.0.collapsing }.map { $0.1.id.uuidString }.joined(separator: ",")
    frames["folding"] = foldLink == nil ? "0" : "1"
    frames["toggleShown"] = toggleButton.isHidden ? "0" : "1"
    frames["closeOverTitle"] = zip(pinnedRows + todayRows, pinned + today).filter { $0.0.closeOverlapsTitle }
      .map { $0.1.id.uuidString }.joined(separator: ",")
    frames["rowRadius"] = String(format: "%.0f", SidebarRowView.fillRadius)
    frames["iconsOffGrid"] = shownViews.filter { view, _ in
      guard !view.isHidden else { return false }
      let icon = (view as? SidebarRowView)?.iconView ?? (view as? FavoriteTileView)?.iconView
      return icon.map { PixelGrid.offGrid($0) > 0.01 } ?? false
    }.map { $0.1.id.uuidString }.joined(separator: ",")
    frames["shareMarks"] = shownViews.compactMap { view, entry in
      ((view as? SidebarRowView)?.shareShown ?? (view as? FavoriteTileView)?.shareShown).map { "\(entry.id.uuidString)=\($0.rawValue)" }
    }.sorted().joined(separator: "|")
    frames["sounds"] = shownViews.compactMap { view, entry in
      ((view as? SidebarRowView)?.soundShown ?? (view as? FavoriteTileView)?.soundShown).map { "\(entry.id.uuidString)=\($0.rawValue)" }
    }.sorted().joined(separator: "|")
    frames["fadedIcons"] = shownViews.filter { view, _ in
      (view as? SidebarRowView)?.iconFaded ?? (view as? FavoriteTileView)?.iconFaded ?? false
    }.map { $0.1.id.uuidString }.joined(separator: ",")
    frames["faded"] = zip(pinnedRows, pinned).filter { $0.0.alphaValue < 1 && !$0.0.isHidden && !$0.0.collapsing }
      .map { $0.1.id.uuidString }.joined(separator: ",")
    frames["chevrons"] = zip(pinnedRows, pinned).filter { $0.1.isFolder }
      .map { "\($0.1.id.uuidString)=\($0.0.chevronTip)" }.joined(separator: "|")
    frames["hoverFades"] = String(FavoriteTileView.fadesStarted)
    frames["tilesTracked"] = tiles.allSatisfy { tile in tile.trackingAreas.contains { $0.owner === tile } } ? "1" : "0"
    frames["alive"] = shownViews.filter { view, _ in
      (view as? SidebarRowView)?.residency.showsDot ?? (view as? FavoriteTileView)?.residency.showsDot ?? false
    }.map { $0.1.id.uuidString }.joined(separator: ",")
    frames["newTab"] = {
      let frame = newTabRow.convert(newTabRow.bounds, to: nil)
      return String(format: "%.1f,%.1f,%.1f,%.1f", frame.minX, height - frame.maxY, frame.width, frame.height)
    }()
    return frames
  }

  var debugFolderIcons: [String: Any] {
    var icons: [String: Any] = [:]
    for (row, entry) in zip(pinnedRows + todayRows, pinned + today) where entry.isFolder {
      // How far the icon's body sits from the row's middle, in points (the row is flipped, the icon isn't).
      let body = row.folderIcon.convert(row.folderIcon.bodyCenter, to: row)
      let offset = ((body.y - row.bounds.midY) * 100).rounded() / 100
      icons[entry.id.uuidString] = row.folderIcon.debug.merging(["title": row.debugTitle, "bodyOffset": offset]) { first, _ in first }
    }
    return ["rows": icons, "springs": FolderIconView.springsStarted]
  }

  func debugHover(at point: NSPoint) {
    guard let window, let height = window.contentView?.bounds.height else { return }
    layoutSubtreeIfNeeded()
    for tile in tiles {
      let frame = tile.convert(tile.bounds, to: nil)
      let inside = point.x >= frame.minX && point.x < frame.maxX && point.y >= height - frame.maxY && point.y < height - frame.minY
      tile.setHovered(inside)
    }
    for row in pinnedRows + todayRows where !row.isHidden {
      let frame = row.convert(row.bounds, to: nil)
      row.setHovered(point.x >= frame.minX && point.x < frame.maxX && point.y >= height - frame.maxY && point.y < height - frame.minY)
    }
  }

  func debugPressRenameDone() -> Bool {
    guard let row = renameRows.first(where: { $0.0.isRenaming })?.0 else { return false }
    row.pressDone()
    return true
  }

  func clicked(_ entry: SidebarEntry, part: SidebarRowView.Part) {
    // A folder opens or closes on release, so pressing one to drag it doesn't toggle it.
    if entry.isFolder { return }
    if select(entry, with: NSApp.currentEvent?.modifierFlags ?? []) { return }
    // Pressing one of several selected tabs may start dragging them all: the selection stays until the release.
    if selection.count > 1, selection.contains(where: { $0 === entry }) {
      pendingClear = entry
      delegate?.sidebar(self, select: entry)
      return
    }
    if part == .icon, entry.isAwayFromPinned, entry.isLive {
      delegate?.sidebar(self, perform: .backToPinned, on: entry)
    } else {
      select(entry)
    }
  }

  func select(_ entry: SidebarEntry) {
    clearSelection()
    delegate?.sidebar(self, select: entry)
  }

}

// MARK: Drop edge

/// The hidden sidebar's edge as a drop target: a link, file or text dragged to the window's left edge brings the sidebar
/// out (no pointer moves reach Ray during a drag, so the peek's own watch never sees it), and the drop lands in it.
final class SidebarDropEdge: NSView {
  var onEnter: (() -> Void)?

  override init(frame: NSRect) {
    super.init(frame: frame)
    registerForDraggedTypes(SidebarView.droppedTypes)
  }

  required init?(coder: NSCoder) { nil }

  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    guard !SidebarView.droppedItems(sender.draggingPasteboard).isEmpty else { return [] }
    onEnter?()
    return []
  }

  override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { [] }
}
