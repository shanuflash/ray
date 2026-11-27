import AppKit

/// The sidebar footer's Library (owner's picks 2026-11-27/28: it comes up out of the bottom of the sidebar, a fixed
/// size, and look B, part of the sidebar). The sheet is the sidebar's own colour (the Space's tint) from edge to edge,
/// a hairline and rounded corners on top, sliding up from behind the footer (`SidebarView` clips it there) on the
/// sidebar's spring. Its top row is "Downloads" and "Bookmarks" as words (the chosen one in the label colour) with the
/// tab's own button at the right (the downloads folder, Bookmarks' +); below it the tab's list (`DownloadsListView` in
/// a scroll view, `BookmarksPanelView` in `inSheet`). Switching tabs crossfades the list; the sheet never changes size.
final class LibrarySheetView: NSView {
  enum Tab: String { case downloads, bookmarks }

  static let bar: CGFloat = 42
  static let radius: CGFloat = 12
  private(set) var tab: Tab = .downloads
  private(set) var content: NSView?
  private let downloadsTab = LibraryTabButton(title: "Downloads")
  private let bookmarksTab = LibraryTabButton(title: "Bookmarks")
  private let accessory = HoverIconButton.make("folder", label: "Open Downloads Folder", size: 13)
  private let edge = LibraryTopEdge()
  private let body = NSView()
  private var observer: NSObjectProtocol?
  var onSwitch: ((Tab) -> Void)?
  var onAccessory: ((Tab, NSView) -> Void)?
  /// Switches it has crossfaded (state log).
  private(set) var switches = 0

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.cornerRadius = Self.radius
    layer?.cornerCurve = .continuous
    layer?.masksToBounds = true

    downloadsTab.onClick = { [weak self] in self?.pick(.downloads) }
    bookmarksTab.onClick = { [weak self] in self?.pick(.bookmarks) }
    accessory.target = self
    accessory.action = #selector(accessoryPressed)
    body.wantsLayer = true
    body.layer?.masksToBounds = true
    [edge, downloadsTab, bookmarksTab, accessory, body].forEach(addSubview)
    observer = NotificationCenter.default.addObserver(forName: SpaceLook.didChange, object: nil, queue: .main) { [weak self] _ in
      self?.needsDisplay = true
    }
  }

  required init?(coder: NSCoder) { fatalError() }

  deinit { observer.map(NotificationCenter.default.removeObserver) }

  override var isFlipped: Bool { true }
  override var wantsUpdateLayer: Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }

  override func updateLayer() {
    guard let layer else { return }
    layer.backgroundColor = SpaceLook.background.cgColor
  }

  /// The list's area (what a tab's content is sized to). The sheet runs `radius` past the footer's top, so its bottom
  /// corners stay hidden behind it (`SidebarView` clips there) and only the top ones show rounded.
  var bodySize: NSSize { NSSize(width: bounds.width, height: max(0, bounds.height - Self.bar - Self.radius)) }

  private func pick(_ chosen: Tab) {
    if chosen != tab { onSwitch?(chosen) }
  }

  /// Shows a tab's list: the first one at once, another crossfading over the last (110 ms out, 170 ms in).
  func show(_ tab: Tab, content view: NSView) {
    let old = content
    let switching = old != nil && self.tab != tab
    self.tab = tab
    content = view
    downloadsTab.chosen = tab == .downloads
    bookmarksTab.chosen = tab == .bookmarks
    let downloads = tab == .downloads
    accessory.image = NSImage(systemSymbolName: downloads ? "folder" : "plus", accessibilityDescription: nil)?
      .withSymbolConfiguration(.init(pointSize: 13, weight: .regular))
    accessory.toolTip = downloads ? "Open Downloads Folder" : "Add"
    accessory.setAccessibilityLabel(accessory.toolTip)
    body.addSubview(view)
    view.frame = NSRect(origin: .zero, size: bodySize)
    guard old !== view else { return }
    if switching { switches += 1 }
    if switching, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, let old {
      view.alphaValue = 0
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.11
        old.animator().alphaValue = 0
      } completionHandler: {
        old.removeFromSuperview()
      }
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.17
        view.animator().alphaValue = 1
      }
    } else {
      old?.removeFromSuperview()
    }
  }

  @objc private func accessoryPressed() { onAccessory?(tab, accessory) }

  override func layout() {
    super.layout()
    edge.frame = NSRect(x: 0, y: 0, width: bounds.width, height: Self.radius + 2)
    let first = downloadsTab.fittingSize, second = bookmarksTab.fittingSize
    downloadsTab.frame = NSRect(x: 12, y: (Self.bar - first.height) / 2, width: first.width, height: first.height).integral
    bookmarksTab.frame = NSRect(x: downloadsTab.frame.maxX + 4, y: (Self.bar - second.height) / 2, width: second.width,
                                height: second.height).integral
    accessory.frame = NSRect(x: bounds.width - 12 - 28, y: (Self.bar - 28) / 2, width: 28, height: 28)
    body.frame = NSRect(x: 0, y: Self.bar, width: bounds.width, height: bodySize.height)
    content?.frame = NSRect(origin: .zero, size: bodySize)
  }

  /// For tests: the other tab, as a click on its word.
  func choose(_ tab: Tab) { pick(tab) }

  var debug: [String: Any] {
    ["tab": tab.rawValue, "frame": NSStringFromRect(frame), "body": NSStringFromSize(bodySize), "switches": switches,
     "accessory": accessory.toolTip ?? "", "background": ProfileColor.hex(of: SpaceLook.background)]
  }
}

/// A Library tab's name: 13 pt, the chosen one semibold in the label colour, the other medium and grey, a sidebar
/// hover wash under the pointer.
final class LibraryTabButton: NSView {
  var onClick: (() -> Void)?
  var chosen = false { didSet { refresh() } }
  private let label: NSTextField
  private var hovered = false
  private var tracking: NSTrackingArea?

  init(title: String) {
    label = NSTextField(labelWithString: title)
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = 7
    layer?.cornerCurve = .continuous
    addSubview(label)
    setAccessibilityElement(true)
    setAccessibilityRole(.radioButton)
    setAccessibilityLabel(title)
    refresh()
  }

  required init?(coder: NSCoder) { fatalError() }

  override var isFlipped: Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override var fittingSize: NSSize {
    let size = label.intrinsicContentSize
    return NSSize(width: ceil(size.width) + 20, height: 26)
  }

  private func refresh() {
    label.font = .systemFont(ofSize: 13, weight: chosen ? .semibold : .medium)
    label.textColor = chosen ? .labelColor : .tertiaryLabelColor
    layer?.backgroundColor = (hovered && !chosen ? SidebarColors.hover : .clear).cgColor
    setAccessibilityValue(chosen)
    needsLayout = true
  }

  override func layout() {
    super.layout()
    let height = ceil(label.intrinsicContentSize.height)
    label.frame = NSRect(x: 8, y: ((bounds.height - height) / 2).rounded(), width: bounds.width - 12, height: height)
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let tracking { removeTrackingArea(tracking) }
    let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
    addTrackingArea(area)
    tracking = area
  }

  override func mouseEntered(with event: NSEvent) { hovered = true; refresh() }
  override func mouseExited(with event: NSEvent) { hovered = false; refresh() }
  override func mouseDown(with event: NSEvent) {}
  override func mouseUp(with event: NSEvent) {
    if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
  }
  override func accessibilityPerformPress() -> Bool {
    onClick?()
    return true
  }
}

/// Where the sheet slides: the sidebar's bottom up to the sheet's height, clipping it so it comes out of the footer.
final class LibraryClipView: NSView {
  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.masksToBounds = true
  }

  required init?(coder: NSCoder) { fatalError() }

  override var isFlipped: Bool { true }

  /// Clicks on the clipped-off part (nothing shown there) pass to the list behind.
  override func hitTest(_ point: NSPoint) -> NSView? {
    let hit = super.hitTest(point)
    return hit === self ? nil : hit
  }
}

/// The sheet's top edge: a hairline along its top and round its top corners, where it meets the tab list.
final class LibraryTopEdge: NSView {
  override var isFlipped: Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  override func draw(_ dirtyRect: NSRect) {
    let r = LibrarySheetView.radius, w = bounds.width, inset: CGFloat = 0.25
    let path = NSBezierPath()
    path.move(to: NSPoint(x: inset, y: r + 2))
    path.line(to: NSPoint(x: inset, y: r))
    path.appendArc(withCenter: NSPoint(x: r, y: r), radius: r - inset, startAngle: 180, endAngle: 270)
    path.line(to: NSPoint(x: w - r, y: inset))
    path.appendArc(withCenter: NSPoint(x: w - r, y: r), radius: r - inset, startAngle: 270, endAngle: 360)
    path.line(to: NSPoint(x: w - inset, y: r + 2))
    path.lineWidth = 0.5
    NSColor.labelColor.withAlphaComponent(0.14).setStroke()
    path.stroke()
  }
}
