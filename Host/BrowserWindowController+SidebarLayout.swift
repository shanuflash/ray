import AppKit

extension BrowserWindowController {
  // MARK: Page toolbar

  func updateToolbar() {
    let entry = activeEntry
    let level = entry.flatMap { $0.isLive ? $0.tab.flatMap { ConnectionLook.level($0.securityInfo) } : nil }
    toolbar.show(url: entry?.currentURL ?? "", security: level,
                 canGoBack: canGoBack, canGoForward: canGoForward, backToolTip: backToolTip)
    updateToolbarLoading()
  }

  func updateToolbarLoading() {
    let tab = activeTab
    toolbar.showLoading(tab?.loading ?? false, sweep: tab.map { LoadSweeps.shared.sweep(for: $0) } ?? .init(),
                        progress: tab?.progress ?? 0, tab: tab.map { Int($0.tabId) } ?? -1)
  }

  var fullAddressShown: Bool { !RaySettings.shared[.minimalURL] }

  /// View › Show Full Address: the same setting as Settings › Minimal URL in the address bar; the change comes back
  /// through
  /// `observeSettings`, in every window.
  func toggleFullAddress() {
    RaySettings.shared.set(.minimalURL, !RaySettings.shared[.minimalURL])
  }

  /// View › Show Address Bar on Page: the same setting as Settings › Show the address bar above the page, so every
  /// window follows; the change comes back through `observeSettings`.
  func toggleToolbar() {
    RaySettings.shared.set(.pageAddressBar, !toolbarShown)
  }

  func toolbarToggleSidebar(_ toolbar: PageToolbarView) { toggleSidebar() }
  func toolbarBack(_ toolbar: PageToolbarView) { goBack() }
  func toolbarForward(_ toolbar: PageToolbarView) { goForward() }
  func toolbarHistoryInNewTab(_ toolbar: PageToolbarView, forward: Bool) { openHistoryInNewTab(forward: forward) }
  func toolbarReload(_ toolbar: PageToolbarView) { activeTab?.userReload() }
  func toolbarStop(_ toolbar: PageToolbarView) { activeTab?.stop() }
  func toolbarEditAddress(_ toolbar: PageToolbarView) { focusAddress() }
  func toolbarCopyLink(_ toolbar: PageToolbarView) { copyURL() }
  func toolbarSiteControls(_ toolbar: PageToolbarView) { toggleSiteControls() }

  func pressToolbarReload() { toolbar.pressReload() }

  // MARK: Sidebar width

  /// A peeking sidebar stays out while its edge is dragged.
  private var isResizingSidebar: Bool { resizeStart != nil }

  var sidebarWidth: CGFloat {
    let value = widthSpring.value
    if resizeStart != nil || widthSpring.isMoving { return value.rounded() }
    // A narrow window lowers the maximum without changing what's remembered.
    return SidebarWidth.clamp(value, windowWidth: root.bounds.width)
  }

  /// The strip sits on the edge of a docked sidebar or a peeking one (not one sliding in or out), right above it: under
  /// the panels and notes that go over the sidebar.
  func layoutResizeHandle(docked: Bool) {
    if resizeHandle.onBegin == nil { installResizeHandle() }
    let holder: NSView = peeking ? floating : sidebar
    resizeHandle.isHidden = !(peeking || docked)
    guard !resizeHandle.isHidden, holder.superview === root else { return }
    let views = root.subviews
    if let at = views.firstIndex(of: holder), !(at + 1 < views.count && views[at + 1] === resizeHandle) {
      root.addSubview(resizeHandle, positioned: .above, relativeTo: holder)
    }
    resizeHandle.frame = NSRect(x: (holder.frame.maxX - SidebarResizeHandle.inside).rounded(), y: holder.frame.minY,
                                width: SidebarResizeHandle.inside + SidebarResizeHandle.outside, height: holder.frame.height)
  }

  private func installResizeHandle() {
    resizeHandle.onBegin = { [weak self] in self?.beginResize() }
    resizeHandle.onDrag = { [weak self] dx in self?.resize(by: dx) }
    resizeHandle.onEnd = { [weak self] in self?.endResize() }
    resizeHandle.onDoubleClick = { [weak self] in self?.settleWidth(SidebarWidth.standard, remember: true) }
    resizeHandle.onScroll = { [weak self] event in
      // Scrolling over the strip scrolls the list beside it.
      guard let self, let parent = self.sidebar.superview else { return }
      let y = parent.convert(event.locationInWindow, from: nil).y
      let under = self.sidebar.hitTest(NSPoint(x: self.sidebar.frame.maxX - 16, y: y))
      ((under as? NSScrollView) ?? under?.enclosingScrollView)?.scrollWheel(with: event)
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(sidebarWidthChanged(_:)), name: RaySettings.sidebarWidthDidChange, object: nil)
  }

  private func beginResize() {
    guard resizeStart == nil else { return }
    let shown = sidebarWidth
    // A press on an edge still springing back takes it from where it is.
    widthSpring.jump(to: shown)
    resizeStart = SidebarWidth.unstretched(shown, windowWidth: root.bounds.width)
    resizeSteps = 0
    resizeLongestStep = 0
    resizeOffGrid = 0
    logState("sidebarResize")
  }

  private func resize(by dx: CGFloat) {
    guard let start = resizeStart else { return }
    let width = SidebarWidth.stretched(start + dx, windowWidth: root.bounds.width).rounded()
    guard width != widthSpring.value else { return }
    let began = CACurrentMediaTime()
    widthSpring.jump(to: width)
    resizeSteps += 1
    resizeLongestStep = max(resizeLongestStep, (CACurrentMediaTime() - began) * 1000)
  }

  private func endResize() {
    guard resizeStart != nil else { return }
    resizeStart = nil
    settleWidth(widthSpring.value, remember: true)
  }

  /// The width goes to the nearest allowed one, on the sidebar's spring when it has to move, and (unless this is a
  /// private window, which never writes to Settings.json) becomes every window's.
  private func settleWidth(_ width: CGFloat, remember: Bool) {
    let target = SidebarWidth.clamp(width, windowWidth: root.bounds.width)
    if remember, !isPrivate { RaySettings.shared.rememberSidebarWidth(target, from: self) }
    if window.occlusionState.contains(.visible), abs(widthSpring.value - target) >= 0.5 {
      widthSpring.animate(to: target, in: root)
    } else {
      widthSpring.jump(to: target)
    }
    logState("sidebarResize")
  }

  @objc private func sidebarWidthChanged(_ note: Notification) {
    guard note.object as AnyObject? !== self, !closing, resizeStart == nil else { return }
    settleWidth(RaySettings.shared.sidebarWidth, remember: false)
  }

  func noteResizeFrame() {
    let frames = [pages.frame, sidebar.frame, resizeHandle.frame]
    if frames.contains(where: { $0 != $0.integral }) { resizeOffGrid += 1 }
  }

  var sidebarResizeState: [String: Any] {
    let limits = SidebarWidth.limits(windowWidth: root.bounds.width)
    return [
      "width": Double(sidebarWidth), "remembered": Double(RaySettings.shared.sidebarWidth),
      "min": Double(limits.lowerBound), "max": Double(limits.upperBound),
      "dragging": resizeStart != nil, "settling": widthSpring.isMoving,
      "handle": NSStringFromRect(resizeHandle.frame), "handleShown": !resizeHandle.isHidden,
      "handleOnTop": (root.subviews.firstIndex(of: resizeHandle) ?? -1) > (root.subviews.firstIndex(of: pages) ?? 0),
      "sidebarFrame": NSStringFromRect(sidebar.frame),
      "steps": resizeSteps, "longestStepMs": resizeLongestStep, "offGrid": resizeOffGrid,
      "sweep": resizeSweep ?? NSNull(),
    ]
  }

  #if RAY_TEST_HOOKS

  func testResize(_ argument: String) -> String {
    let parts = argument.split(separator: " ").map(String.init)
    guard !resizeHandle.isHidden else { return "no edge" }
    let x = resizeHandle.frame.midX
    switch parts.first {
    case "drag":
      guard parts.count >= 2, let dx = Double(parts[1]) else { return "usage: sidebarwidth drag <dx> [hold]" }
      resizeHandle.press(at: x)
      resizeHandle.drag(to: x + CGFloat(dx))
      if parts.last != "hold" { resizeHandle.release() }
    case "release": resizeHandle.release()
    case "double": resizeHandle.doubleClick()
    case "sweep":
      guard parts.count == 3, let dx = Double(parts[1]), let frames = Int(parts[2]), sweep == nil else {
        return "usage: sidebarwidth sweep <dx> <frames>"
      }
      resizeSweep = nil
      resizeHandle.press(at: x)
      let sweep = SidebarResizeSweep(frames: frames, step: { [weak self] along in
        self?.resizeHandle.drag(to: x + CGFloat(dx) * along)
      }, done: { [weak self] result in
        guard let self else { return }
        self.resizeHandle.release()
        self.sweep = nil
        self.resizeSweep = result
        self.logState("sidebarResize")
      })
      self.sweep = sweep
      sweep.start(in: root)
    default:
      guard parts.count == 1, let width = Double(parts[0]) else {
        return "usage: sidebarwidth <n>|drag <dx> [hold]|release|double|sweep <dx> <frames>"
      }
      resizeHandle.press(at: x)
      resizeHandle.drag(to: x + CGFloat(width) - sidebarWidth)
      resizeHandle.release()
    }
    logState("sidebarResize")
    return "ok"
  }
  #endif

  // MARK: Sidebar visibility

  func finishDockFromPeek() {
    guard dockingFromPeek else { return }
    dockingFromPeek = false
    floating.flatten = 0
    // The card is flat against the window now: the sidebar goes back into the window where it already is.
    peekSpring.jump(to: 0)
    logState("sidebar")
  }

  func toggleSidebar() {
    resizeHandle.release()
    // A second ⌘S on the way: the sidebar is docked from here.
    finishDockFromPeek()
    if state.sidebarHidden, peeking {
      cancelPeekEnd()
      peeking = false
      dockingFromPeek = true
      dockFrames = 0
      dockLeftmost = floating.frame.minX
      // Beside the page's own address bar the sidebar's goes: the rows slide up into its place.
      if toolbarShown, sidebar.showsAddress { sidebar.animateNextChange() }
    } else {
      endPeek(animated: false)
    }
    peekForced = false
    state.sidebarHidden.toggle()
    navigationSteps = 0
    dockSpring.animate(to: state.sidebarHidden ? 0 : 1, in: root)
    layout()
    updateForcedPeek()
    store.save(state)
    logState("sidebar")
  }

  func beginPeek() {
    guard state.sidebarHidden, !peeking, !pageFillsWindow else { return }
    peekEndWork?.cancel()
    peeking = true
    sidebar.removeFromSuperview()
    floating.content = sidebar
    floating.isHidden = false
    // Over the address bar too: a peeking sidebar covers everything at its edge.
    root.addSubview(floating, positioned: .above, relativeTo: toolbar)
    peekSpring.configure(response: Self.peekResponse, dampingRatio: Self.peekDamping)
    peekSpring.animate(to: 1, in: root)
    layout()
    logState("peek")
  }

  func schedulePeekEnd() {
    guard peekEndWork == nil, !forcedOpen, !sidebar.isDragging, !sidebar.isRenaming, !sidebar.hasExternalDrag, !isResizingSidebar, !libraryOpen, !panels.holdsSidebar else { return }
    let work = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.peekEndWork = nil
      if self.sidebar.isDragging || self.sidebar.isRenaming || self.sidebar.hasExternalDrag || self.isResizingSidebar || self.libraryOpen || self.panels.holdsSidebar { return }
      self.endPeek(animated: true)
    }
    peekEndWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.peekHideDelay, execute: work)
  }

  private func cancelPeekEnd() {
    peekEndWork?.cancel()
    peekEndWork = nil
  }

  func installPointerMonitors() {
    guard !launchedInBackground else { return }
    let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
    if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
      self?.pointerMoved(screenPoint: NSEvent.mouseLocation)
      return event
    }) {
      pointerMonitors.append(local)
    }
    if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in
      self?.pointerMoved(screenPoint: NSEvent.mouseLocation)
    }) {
      pointerMonitors.append(global)
    }
  }

  func pointerMoved(screenPoint: NSPoint) {
    guard state.sidebarHidden || peeking, window.isVisible, !window.isMiniaturized else { return }
    let frame = window.frame
    let point = NSPoint(x: screenPoint.x - frame.minX, y: frame.maxY - screenPoint.y)
    if point.x < 0 {
      let under = NSWindow.windowNumber(at: screenPoint, belowWindowWithWindowNumber: 0)
      if under != window.windowNumber, NSApp.window(withWindowNumber: under) != nil { return }
      // Past the edge counts on this window's screen only, not a display beside it.
      guard let screen = window.screen, screenPoint.x >= screen.frame.minX else {
        if peeking { schedulePeekEnd() }
        return
      }
    }
    pointer(at: point, appActive: NSApp.isActive)
  }

  func pointer(at point: NSPoint, appActive: Bool) {
    if TestEnvironment.isTestBuild { testPointer = point }
    let height = root.bounds.height
    guard point.y >= 0, point.y < height else {
      if peeking { schedulePeekEnd() }
      return
    }
    let reach = appActive ? Self.outsideReach : 0
    if peeking {
      let holdRight = Self.peekInset + sidebarWidth + Self.holdSlack
      if point.x >= -reach && point.x < holdRight { cancelPeekEnd() } else { schedulePeekEnd() }
    } else if point.x >= -reach && point.x < Self.revealWidth {
      beginPeek()
    }
  }

  func endPeek(animated: Bool) {
    cancelPeekEnd()
    guard peeking else { return }
    resizeHandle.release()
    peeking = false
    if animated {
      peekSpring.configure(response: 0.15, dampingRatio: 1)
      peekSpring.animate(to: 0, in: root)
    } else {
      peekSpring.jump(to: 0)
    }
    logState("peek")
  }

  func finishPeek() {
    guard !peeking, !dockingFromPeek, sidebar.superview !== root else { return }
    floating.isHidden = true
    sidebar.removeFromSuperview()
    sidebar.layer?.cornerRadius = 0
    sidebar.layer?.masksToBounds = false
    root.addSubview(sidebar, positioned: .above, relativeTo: toolbar)
    layout()
  }

  // MARK: Drag to peek

  static let dropEdgeWidth: CGFloat = 8

  func layoutDropEdge() {
    let shows = state.sidebarHidden && !peeking && !pageFillsWindow && dockSpring.value < 0.001
    if shows, dropEdge.superview !== root { root.addSubview(dropEdge, positioned: .above, relativeTo: toolbar) }
    dropEdge.isHidden = !shows
    dropEdge.frame = NSRect(x: 0, y: 0, width: Self.dropEdgeWidth, height: root.bounds.height)
  }

  func dragReachedEdge() {
    guard state.sidebarHidden, !peeking else { return }
    beginPeek()
    if peeking { dragPeeks += 1 }
  }

  func externalDragChanged(over: Bool) {
    guard peeking else { return }
    if over {
      cancelPeekEnd()
    } else if launchedInBackground {
      schedulePeekEnd()
    } else {
      // Dropped, or the drag left: where the pointer is now decides, as for any peek.
      pointerMoved(screenPoint: NSEvent.mouseLocation)
    }
  }

  func dragDestination(at point: NSPoint) -> String {
    SidebarView.debugDragDestination(in: window, at: point) ?? "none"
  }
  var dragPeekState: [String: Any] {
    ["edgeShown": dropEdge.superview === root && !dropEdge.isHidden, "edge": NSStringFromRect(dropEdge.frame),
     "peeks": dragPeeks, "peeking": peeking, "overSidebar": sidebar.hasExternalDrag]
  }
}
