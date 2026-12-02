import AppKit

extension SidebarView {
  // MARK: Spaces

  var isSliding: Bool { !slideView.isHidden }
  var spaceHeaderTitle: String { spaceHeader.isHidden ? "" : spaceHeader.title }
  var spaceDockShown: Bool { !spaceDock.isHidden }
  func pressSpaceCell(_ index: Int) -> Bool { spaceDock.press(index) }

  func currentShot() -> SpaceSlide.Shot? {
    layoutSubtreeIfNeeded()
    // Rows made or changed for this list haven't drawn yet: a picture of their layers would be blank.
    content.layoutSubtreeIfNeeded()
    content.displayIfNeeded()
    // AppKit draws a layer-backed view's layer at the next commit, not in displayIfNeeded: ask each layer now.
    func draw(_ layer: CALayer) {
      layer.layoutIfNeeded()
      layer.displayIfNeeded()
      layer.sublayers?.forEach(draw)
    }
    content.layer.map(draw)
    // The whole page: the favorites and the list's visible part, as they are on screen.
    let region = pageRegion
    var parts: [(view: NSView, at: NSPoint, visible: NSRect)] = []
    if !tilesView.isHidden, tilesView.frame.height > 0 {
      parts.append((tilesView, NSPoint(x: tilesView.frame.minX, y: tilesView.frame.minY - region.minY), tilesView.bounds))
    }
    parts.append((content, NSPoint(x: scrollView.frame.minX, y: scrollView.frame.minY - region.minY),
                  scrollView.documentVisibleRect))
    let shot = SpaceSlide.page(parts, size: region.size, scale: PixelGrid.scale(of: self))
    if let shot { lastBlankBands = shot.blankBands }
    return shot
  }


  func slide(from old: SpaceSlide.Shot, forward: Bool) {
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return }
    startSlide(old, incoming: true, direction: forward ? 1 : -1)
    slideTarget = nil
    slideSpring.jump(to: 0)
    slideRunning = true
    slideSpring.animate(to: 1, in: self)
  }


  /// `incoming`: the list now laid out comes in as itself, each row's frame moved per frame (AppKit's own geometry; a
  /// picture of rows made for the switch came out blank, and AppKit undoes layer transforms on a view's layer). A rubber
  /// band has none: the picture alone moves.
  private func startSlide(_ old: SpaceSlide.Shot, incoming: Bool, direction: CGFloat) {
    restoreIncoming()
    slideCount += 1
    slideView.frame = pageRegion
    slideView.isHidden = false
    slideView.begin(from: old, to: nil, direction: direction)
    scrollView.alphaValue = incoming ? 1 : 0
    tilesView.alphaValue = incoming ? 1 : 0
    guard incoming else { return }
    layoutSubtreeIfNeeded()
    let visible = scrollView.documentVisibleRect
    var index = 0
    incomingRows = content.subviews
      .filter { !$0.isHidden && $0.alphaValue > 0.01 && $0.frame.intersects(visible) }
      .sorted { $0.frame.minY < $1.frame.minY }
      .map { view in
        let header = view === spaceHeader
        if !header { index += 1 }
        return (view, view.frame.origin, header ? 0 : index, header)
      }
    incomingTiles = tilesView.isHidden ? nil : tilesView.frame.origin
    moveIncoming(progress: 0)
  }


  var pageRegion: NSRect {
    NSRect(x: 0, y: contentTop, width: bounds.width, height: max(0, scrollView.frame.maxY - contentTop))
  }

  func moveIncoming(progress value: CGFloat) {
    guard !incomingRows.isEmpty || incomingTiles != nil else { return }
    let width = slideView.bounds.width
    let distance = (1 - value) * slideView.direction
    if let home = incomingTiles {
      tilesView.setFrameOrigin(NSPoint(x: (home.x + distance * width).rounded(), y: home.y))
    }
    for row in incomingRows {
      let x = row.header ? distance * width * SpaceSlide.headerSpeed
        : distance * width + distance * CGFloat(row.index) * SpaceSlide.trail
      row.view.setFrameOrigin(NSPoint(x: (row.home.x + x).rounded(), y: row.home.y))

    }
  }

  private func restoreIncoming() {
    if let home = incomingTiles { tilesView.setFrameOrigin(home) }
    incomingTiles = nil
    for row in incomingRows {
      row.view.setFrameOrigin(row.home)
      if row.header { row.view.alphaValue = 1 }
    }
    incomingRows = []
  }

  func slideMoved(_ value: CGFloat) {
    slideView.set(progress: value)
    moveIncoming(progress: value)
    if let target = slideTarget { delegate?.sidebar(self, slideFrom: target.from, to: target.to, progress: value) }
    guard slideRunning, !slideSpring.isMoving, swipe == nil else { return }
    endSlide(landed: value >= 0.5)
  }

  /// A running slide (not a swipe under the fingers) jumps to its end and cleans up.
  func settleSlideNow() {
    guard !slideView.isHidden, swipe == nil else { return }
    settledEarly += 1
    slideSpring.jump(to: slideSpring.target)
    if !slideView.isHidden { endSlide(landed: slideSpring.value >= 0.5) }
    layoutSubtreeIfNeeded()
  }


  private func endSlide(landed: Bool) {
    slideRunning = false
    restoreIncoming()
    slideView.isHidden = true
    slideView.clear()
    tilesView.alphaValue = 1
    scrollView.alphaValue = 1
    let done = slideDone
    slideDone = nil
    slideTarget = nil
    done?(landed)
  }


  override func scrollWheel(with event: NSEvent) {
    if spaceSwipe(event) { return }
    super.scrollWheel(with: event)
  }

  func spaceSwipe(_ event: NSEvent) -> Bool {
    guard !isPrivate, spaces.count > 1, event.hasPreciseScrollingDeltas else { return false }
    if !event.momentumPhase.isEmpty { return swipeOwnsMomentum }
    let fingers = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
    switch event.phase {
    case .began, .changed:
      if event.phase == .began {
        swipeOwnsMomentum = false
        probe = isDragging || slideSpring.isMoving || swipe != nil ? nil : (0, 0, 0)
      }
      if swipe != nil {
        updateSwipe(by: fingers, at: event.timestamp)
        return true
      }
      guard var seen = probe else { return false }
      seen.dx += abs(event.scrollingDeltaX)
      seen.dy += abs(event.scrollingDeltaY)
      seen.fingers += fingers
      if seen.dy >= 12 || seen.dy > seen.dx && seen.dy >= 4 {
        probe = nil
        return false
      }
      probe = seen
      guard seen.dx >= Self.swipeProbe, seen.dx >= seen.dy * 1.3 else { return false }
      probe = nil
      swipeOwnsMomentum = true
      beginSwipe()
      updateSwipe(by: seen.fingers, at: event.timestamp)
      return true
    case .ended, .cancelled:
      probe = nil
      guard swipe != nil else { return false }
      finishSwipe(cancelled: event.phase == .cancelled, at: event.timestamp)
      return true
    default:
      return swipe != nil
    }
  }

  private func beginSwipe() {
    swipe = Swipe(from: spaceIndex, saved: (favorites, pinned, today, active))
  }

  private func swipeSpeed(_ swipe: Swipe) -> CGFloat {
    guard let first = swipe.samples.first, let last = swipe.samples.last, last.time - first.time > 0.005 else { return 0 }
    return (last.travel - first.travel) / CGFloat(last.time - first.time)
  }

  private func updateSwipe(by fingers: CGFloat, at time: TimeInterval) {
    guard var swipe else { return }
    swipe.travel += fingers
    swipe.samples.append((time, swipe.travel))
    swipe.samples.removeAll { time - $0.time > 0.1 }
    // Fingers moving left bring in the Space to the right, as pages turn.
    let wanted = swipe.travel < 0 ? swipe.from + 1 : swipe.from - 1
    if swipe.to == nil, !swipe.edge, abs(swipe.travel) > 2 {
      swipe.old = currentShot()
      if spaces.indices.contains(wanted), let lists = delegate?.sidebarSpaceLists(self, index: wanted) {
        saveScroll(of: shownSpace)
        shownSpace = lists.space
        spaceHeader.show(lists.space)
        showLists(favorites: lists.favorites, pinned: lists.pinned, today: lists.today, active: lists.active)
        restoreScroll(of: lists.space)
        if let old = swipe.old {
          swipe.to = wanted
          startSlide(old, incoming: true, direction: wanted > swipe.from ? 1 : -1)
          slideTarget = (swipe.from, wanted)
        }
      } else if let old = swipe.old {
        swipe.edge = true
        startSlide(old, incoming: false, direction: swipe.travel < 0 ? 1 : -1)
      }
    }
    self.swipe = swipe
    let width = max(bounds.width, 1)
    if swipe.edge {
      // Stretches less the further it goes, and never past the way it started.
      let along = max(0, -swipe.travel * slideView.direction)
      slideSpring.jump(to: along / (1 + along / (0.18 * width)) / width)
    } else if let to = swipe.to {
      slideSpring.jump(to: min(max(-swipe.travel * (to > swipe.from ? 1 : -1) / width, 0), 1))
    }
  }

  private func finishSwipe(cancelled: Bool, at time: TimeInterval) {
    guard let swipe else { return }
    self.swipe = nil
    let width = max(bounds.width, 1)
    let sign: CGFloat = swipe.edge ? slideView.direction : swipe.to.map { $0 > swipe.from ? 1 : -1 } ?? 1
    // Speed towards the target: fingers left (negative travel) move towards a Space on the right.
    let speed = time - (swipe.samples.last?.time ?? time) > 0.1 ? 0 : -swipeSpeed(swipe) * sign
    let progress = slideSpring.value
    var lands = false
    if let to = swipe.to, !swipe.edge, !cancelled {
      _ = to
      if speed <= -Self.swipeReverse {
        lands = false
      } else if speed >= Self.swipeFlick && abs(swipe.travel) >= 12 {
        lands = true
      } else {
        lands = progress > 0.5
      }
    }
    guard swipe.to != nil || swipe.edge else { return }
    let to = swipe.to
    slideDone = { [weak self] landed in
      guard let self, !swipe.edge, let to else { return }
      if landed {
        self.swipeCommits += 1
        self.swipeLanded = true
        self.delegate?.sidebar(self, selectSpace: to)
        self.swipeLanded = false
      } else {
        self.swipeCancels += 1
        if let space = self.spaces.indices.contains(swipe.from) ? self.spaces[swipe.from] : nil {
          self.shownSpace = space
          self.spaceHeader.show(space)
        }
        let saved = swipe.saved
        self.showLists(favorites: saved.favorites, pinned: saved.pinned, today: saved.today, active: saved.active)
        self.restoreScroll(of: self.shownSpace)
        self.delegate?.sidebar(self, slideFrom: swipe.from, to: to, progress: 0)
      }
    }
    slideRunning = true
    // The spring goes on at the speed the fingers let go at.
    slideSpring.animate(to: lands ? 1 : 0, in: self, velocity: swipe.edge ? 0 : speed / width)
    if !slideSpring.isMoving { endSlide(landed: lands) }
  }

  func debugSwipe(by distance: CGFloat, steps: Int, release: Bool) {
    var time = debugSwipeTime ?? ProcessInfo.processInfo.systemUptime
    if swipe == nil { beginSwipe() }
    let count = max(1, steps)
    for _ in 0..<count {
      time += 1.0 / 60
      updateSwipe(by: distance / CGFloat(count), at: time)
    }
    debugSwipeTime = time
    if release {
      debugSwipeTime = nil
      finishSwipe(cancelled: false, at: time)
    }
  }


  /// Move to ›'s Spaces: every other Space, for tabs and folders (favorites are every Space's).
  func spaceChoices(_ item: (String, SidebarRowAction) -> NSMenuItem, for entries: [SidebarEntry]) -> [NSMenuItem] {
    guard spaces.count > 1, !entries.contains(where: { $0.kind == .favorite }) else { return [] }
    return spaces.enumerated().compactMap { index, space in
      guard index != spaceIndex else { return nil }
      let made = item(space.name, .moveToSpace(space.id))
      made.image = space.icon
      return made
    }
  }

  func reuse<V: NSView>(_ views: [V], count: Int, in parent: NSView, make: () -> V) -> [V] {
    var views = views
    while views.count > count { views.removeLast().removeFromSuperview() }
    while views.count < count {
      let view = make()
      parent.addSubview(view)
      views.append(view)
    }
    return views
  }

}

// MARK: Scroll per Space

extension SidebarView {
  /// Each Space keeps its place in the list, as Arc's: leaving one remembers how far down it was.
  func saveScroll(of space: SidebarSpace?) {
    guard let space else { return }
    spaceScroll[space.id] = scrollView.contentView.bounds.minY
  }

  func restoreScroll(of space: SidebarSpace?) {
    layoutSubtreeIfNeeded()
    let clip = scrollView.contentView
    let y = space.flatMap { spaceScroll[$0.id] } ?? 0
    clip.scroll(to: NSPoint(x: 0, y: min(max(y, 0), max(0, content.frame.height - clip.bounds.height))))
    scrollView.reflectScrolledClipView(clip)
  }
}
