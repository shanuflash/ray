import AppKit

/// Neighbours make room and the dropped item settles on a critically damped spring (ω 90 rad/s, about 70 ms), after
/// Ardia's measurements of Dia's sidebar.
enum Slide {
  /// A folder opening or closing: a softer spring with a little give (ω ≈ 20 rad/s, ζ ≈ 0.9, about 0.35 s), so the rows
  /// below are seen gliding to their places.
  static let foldStiffness: CGFloat = 400, foldDamping: CGFloat = 36

  static func isMoving(_ view: NSView) -> Bool { view.layer?.animation(forKey: "slide.position") != nil }

  static func move(_ view: NSView, to frame: NSRect, soft: Bool = false) {
    guard view.frame != frame else { return }
    guard let layer = view.layer else {
      view.frame = frame
      return
    }
    let source = layer.animation(forKey: "slide.position") != nil ? (layer.presentation() ?? layer) : layer
    let fromPosition = source.position, fromBounds = source.bounds
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    view.frame = frame
    CATransaction.commit()
    add("position", from: NSValue(point: fromPosition), to: NSValue(point: layer.position), on: layer, soft: soft)
    add("bounds", from: NSValue(rect: fromBounds), to: NSValue(rect: layer.bounds), on: layer, soft: soft)
  }

  static func stop(_ view: NSView) {
    view.layer?.removeAnimation(forKey: "slide.position")
    view.layer?.removeAnimation(forKey: "slide.bounds")
  }

  private static func add(_ key: String, from: NSValue, to: NSValue, on layer: CALayer, soft: Bool) {
    guard from != to else {
      layer.removeAnimation(forKey: "slide." + key)
      return
    }
    let animation = CASpringAnimation(keyPath: key)
    animation.mass = 1
    animation.stiffness = soft ? foldStiffness : 8100
    animation.damping = soft ? foldDamping : 180
    animation.fromValue = from
    animation.toValue = to
    animation.duration = animation.settlingDuration
    layer.add(animation, forKey: "slide." + key)
  }
}

extension SidebarView {
  // MARK: Folder motion

  /// Before a change that moves rows around (a folder made, a tab put in or out of one, a folder pinned): the next layout
  /// slides every row from where it's drawn now to its new place, as a drop does, and new rows drop in.
  func animateNextChange() {
    guard window != nil, !isDragging, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
    for (view, entry) in shownViews where !view.isHidden {
      guard let parent = view.superview else { continue }
      let frame = view.layer?.animation(forKey: "slide.position") != nil ? view.layer?.presentation()?.frame : nil
      landing[entry.id] = convert(frame ?? view.frame, from: parent)
    }
    moving = true
    Self.changesAnimated += 1
  }

  static var changesAnimated = 0

  /// A row's icon (a folder's, a tab's, a favorite tile's), in `view`'s coordinates (where Change Icon's panel and Share
  /// Folder's picker point), nil when it isn't showing.
  func iconFrame(of entry: SidebarEntry, in view: NSView) -> NSRect? {
    layoutSubtreeIfNeeded()
    if let index = favorites.firstIndex(where: { $0 === entry }), index < tiles.count {
      let tile = tiles[index]
      return tile.isHidden ? nil : tile.iconView.convert(tile.iconView.bounds, to: view)
    }
    guard let row = zip(pinnedRows + todayRows, pinned + today).first(where: { $0.1 === entry })?.0, !row.isHidden else { return nil }
    row.scrollToVisible(row.bounds)
    return row.iconView.convert(row.iconView.bounds, to: view)
  }

  /// Starts renaming a folder or a tab in place. A favorite's name is edited in a lifted row under its tile.
  func beginRename(_ entry: SidebarEntry) {
    beginEditing(entry, text: nil) { [weak self] name in
      guard let self else { return }
      if entry.isFolder {
        self.delegate?.sidebar(self, rename: entry, to: name)
      } else {
        self.delegate?.sidebar(self, name: entry, as: name)
      }
    }
  }

  /// Edit Pinned Page › Edit…: the pinned address in the same inline field rename uses.
  func beginEditPinnedURL(_ entry: SidebarEntry) {
    guard let pinnedURL = entry.pinnedURL else { return }
    beginEditing(entry, text: pinnedURL) { [weak self] text in
      guard let self else { return }
      self.delegate?.sidebar(self, perform: .setPinnedURL(text), on: entry)
    }
  }

  /// The row's (or a favorite's lifted row's) field, starting on `text` (nil: the title), committing what's typed.
  private func beginEditing(_ entry: SidebarEntry, text: String?, _ done: @escaping (String) -> Void) {
    pendingRename = entry.id
    DispatchQueue.main.async { [weak self] in
      guard let self, self.pendingRename == entry.id else { return }
      self.pendingRename = nil
      self.layoutSubtreeIfNeeded()
      let commit: (String?) -> Void = { name in
        if let name { done(name) }
      }
      if let index = self.favorites.firstIndex(where: { $0 === entry }), index < self.tiles.count {
        self.beginTileRename(entry, under: self.tiles[index], text: text, commit)
        return
      }
      guard let row = zip(self.pinnedRows + self.todayRows, self.pinned + self.today).first(where: { $0.1 === entry })?.0,
            !row.isHidden else { return }
      row.scrollToVisible(row.bounds)
      row.beginRename(text: text, commit)
    }
  }

  private func beginTileRename(_ entry: SidebarEntry, under tile: FavoriteTileView, text: String?,
                               _ commit: @escaping (String?) -> Void) {
    tileEditor?.row.removeFromSuperview()
    let row = SidebarRowView()
    row.show(entry, icon: delegate?.sidebarIcon(for: entry), selected: false)
    let below = tile.convert(tile.bounds, to: self)
    row.frame = NSRect(x: Self.inset, y: below.maxY + 4, width: bounds.width - Self.inset * 2, height: Self.rowHeight)
    row.setLifted(true)
    addSubview(row)
    tileEditor = (row, entry)
    row.beginRename(text: text) { [weak self, weak row] name in
      if let self, let row, self.tileEditor?.row === row { self.tileEditor = nil }
      row?.removeFromSuperview()
      commit(name)
    }
  }

  func cancelRename(_ entry: SidebarEntry) {
    renameRows.first { $0.1 === entry && $0.0.isRenaming }?.0.cancelRename()
  }

  var renameRows: [(SidebarRowView, SidebarEntry)] {
    Array(zip(pinnedRows + todayRows, pinned + today)) + (tileEditor.map { [($0.row, $0.entry)] } ?? [])
  }

  func show(_ hint: NSView, at frame: NSRect?) {
    if let frame, hint.isHidden { hint.frame = frame }
    hint.isHidden = frame == nil
    if let frame { place(hint, frame, entry: nil) }
  }

  // MARK: Folder fold

  /// Sets a frame and a fade for one pinned row of a folding layout: from where it is drawn now (or `start`, for a row that
  /// appears from inside its folder), sliding on the soft spring, fading towards `alpha`. A row that fades out is hidden
  /// when it's done, unless it was toggled back by then.
  func foldPlace(_ row: SidebarRowView, _ frame: NSRect, from start: NSRect?, alpha: CGFloat,
                         delay: CFTimeInterval = 0, quick: Bool = false) {
    row.foldToken &+= 1
    let token = row.foldToken
    if alpha > 0 { row.layer?.zPosition = 0 }
    CATransaction.begin()
    CATransaction.setCompletionBlock { [weak row] in
      guard let row, row.foldToken == token, row.collapsing else { return }
      row.collapsing = false
      row.isHidden = true
      row.alphaValue = 1
      row.layer?.zPosition = 0
    }
    if let start {
      Slide.stop(row)
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      row.frame = NSRect(x: frame.minX, y: start.minY, width: frame.width, height: frame.height)
      CATransaction.commit()
    }
    Slide.move(row, to: frame, soft: true)
    row.fade(to: alpha, from: start == nil ? nil : 0, delay: delay, duration: quick ? 0.1 : 0.22)
    CATransaction.commit()
  }

  /// Test builds only: counts the frames in which a pinned row is drawn part-way through a fold (the layers' animations
  /// run on the render server, so nothing else in the app sees them), and says when the last one ends.
  func probeFold() {
    #if RAY_TEST_HOOKS
    guard foldLink == nil else { return }
    let link = displayLink(target: self, selector: #selector(sampleFold(_:)))
    link.add(to: .main, forMode: .common)
    foldLink = link
    #endif
  }

  @objc private func sampleFold(_ link: CADisplayLink) {
    var running = false, between = false
    for row in pinnedRows + todayRows {
      guard let layer = row.layer else { continue }
      if Slide.isMoving(row) || layer.animation(forKey: "fold.opacity") != nil { running = true }
      if let shown = layer.presentation(),
         abs(shown.position.y - layer.position.y) > 0.5 || abs(shown.opacity - layer.opacity) > 0.02 { between = true }
    }
    if between { foldSteps += 1 }
    if !running {
      link.invalidate()
      foldLink = nil
    }
  }

  /// Sets a frame: springs there while a drag is lifted, lands from where a dropped item was, else jumps.
  func place(_ view: NSView, _ frame: NSRect, entry: SidebarEntry?) {
    if let entry, let start = landing[entry.id], let parent = view.superview {
      Slide.stop(view)
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      view.frame = parent.convert(start, from: self)
      CATransaction.commit()
      Slide.move(view, to: frame)
    } else if isDragging {
      Slide.move(view, to: frame)
    } else if foldingNow || Slide.isMoving(view) {
      // A fold in flight keeps going when something else refreshes the layout.
      Slide.move(view, to: frame, soft: true)
    } else if view.frame != frame {
      Slide.stop(view)
      view.frame = frame
    }
  }

}
