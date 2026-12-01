import AppKit

final class WindowLights: NSView {
  static let width: CGFloat = 12 * 3 + 11 * 2
  private let buttons: [WindowLightButton] = [
    WindowLightButton(kind: .close), WindowLightButton(kind: .minimize), WindowLightButton(kind: .zoom),
  ]

  override init(frame: NSRect) {
    super.init(frame: frame)
    buttons.forEach(addSubview)
    addTrackingArea(NSTrackingArea(
      rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
  }

  required init?(coder: NSCoder) { fatalError() }

  override var mouseDownCanMoveWindow: Bool { false }

  override func layout() {
    super.layout()
    for (index, button) in buttons.enumerated() {
      button.frame = NSRect(x: CGFloat(index) * 23 + 2, y: (bounds.height - 12) / 2, width: 12, height: 12)
    }
  }

  override func mouseEntered(with event: NSEvent) { buttons.forEach { $0.lit = true } }
  override func mouseExited(with event: NSEvent) { buttons.forEach { $0.lit = false } }
}

final class WindowLightButton: NSView {
  enum Kind { case close, minimize, zoom }

  let kind: Kind
  private let glyph = NSImageView()
  var lit = false {
    didSet { needsDisplay = true }
  }

  init(kind: Kind) {
    self.kind = kind
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = 6
    let symbol: String
    switch kind {
    case .close: symbol = "xmark"
    case .minimize: symbol = "minus"
    case .zoom: symbol = "arrow.up.left.and.arrow.down.right"
    }
    glyph.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
    glyph.symbolConfiguration = .init(pointSize: kind == .zoom ? 6 : 7, weight: .bold)
    glyph.contentTintColor = NSColor.black.withAlphaComponent(0.55)
    addSubview(glyph)
    setAccessibilityRole(.button)
    setAccessibilityLabel(kind == .close ? "Close" : kind == .minimize ? "Minimize" : "Full Screen")
  }

  required init?(coder: NSCoder) { fatalError() }

  override var wantsUpdateLayer: Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }

  override func layout() {
    super.layout()
    glyph.frame = bounds
  }

  override func updateLayer() {
    let colour: NSColor
    if lit {
      switch kind {
      case .close: colour = NSColor(srgbRed: 1, green: 0.373, blue: 0.341, alpha: 1)
      case .minimize: colour = NSColor(srgbRed: 0.996, green: 0.737, blue: 0.180, alpha: 1)
      case .zoom: colour = NSColor(srgbRed: 0.157, green: 0.784, blue: 0.251, alpha: 1)
      }
    } else {
      colour = SidebarColors.lightsIdle
    }
    layer?.backgroundColor = colour.cgColor
    glyph.isHidden = !lit
  }

  override func mouseUp(with event: NSEvent) {
    guard let window, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
    switch kind {
    case .close: window.performClose(nil)
    case .minimize: window.performMiniaturize(nil)
    case .zoom:
      if event.modifierFlags.contains(.option) { window.performZoom(nil) } else { window.toggleFullScreen(nil) }
    }
  }

  override func mouseDown(with event: NSEvent) {}

  override func accessibilityPerformPress() -> Bool {
    guard let window else { return false }
    switch kind {
    case .close: window.performClose(nil)
    case .minimize: window.performMiniaturize(nil)
    case .zoom: window.toggleFullScreen(nil)
    }
    return true
  }
}

/// An icon button of Ray's chrome (the sidebar, the page's toolbar, the find bar, downloads): a grey SF Symbol, a fill under
/// the pointer, and its name for VoiceOver and as its tooltip.
class HoverIconButton: NSButton {
  static func make(_ symbol: String, label: String, size: CGFloat, weight: NSFont.Weight = .medium,
                   history: Bool = false) -> HoverIconButton {
    let button = history ? HistoryButton() : HoverIconButton()
    button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
    button.symbolConfiguration = .init(pointSize: size, weight: weight)
    button.isBordered = false
    button.bezelStyle = .regularSquare
    button.imagePosition = .imageOnly
    button.contentTintColor = .secondaryLabelColor
    button.refusesFirstResponder = true
    button.toolTip = label
    return button
  }

  private var hovered = false
  /// Keeps the hover fill while what the button opens is showing.
  var isHeld = false { didSet { needsDisplay = true } }
  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.cornerRadius = 8
    layer?.cornerCurve = .continuous
    addTrackingArea(NSTrackingArea(
      rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
  }

  required init?(coder: NSCoder) { fatalError() }

  override var wantsUpdateLayer: Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }

  override func updateLayer() {
    layer?.backgroundColor = ((hovered || isHeld) && isEnabled ? SidebarColors.fill : .clear).cgColor
  }

  override func mouseEntered(with event: NSEvent) {
    hovered = true
    needsDisplay = true
  }

  override func mouseExited(with event: NSEvent) {
    hovered = false
    needsDisplay = true
  }
}

/// Back and forward (page bar and sidebar): a right-click, ⌃-click, a press held 0.5 s (Chrome's `toolbar_button.cc`) or a
/// drag down past 5 pt opens their history list instead of going; a quick click still goes. Its own class: overriding
/// `mouseDown` changes how AppKit tracks every button's press.
final class HistoryButton: HoverIconButton {
  var onHistory: (() -> Void)?
  /// ⌘-click or a middle click: the page back (or forward) in a new tab.
  var onNewTab: (() -> Void)?
  static let holdDelay: TimeInterval = 0.5
  static var lastPress = ""

  override func mouseDown(with event: NSEvent) {
    guard let onHistory, isEnabled, let window else { return super.mouseDown(with: event) }
    if event.modifierFlags.contains(.command), let onNewTab {
      Self.lastPress = "command"
      return onNewTab()
    }
    if event.modifierFlags.contains(.control) {
      Self.lastPress = "control"
      return onHistory()
    }
    isHighlighted = true
    let start = event.locationInWindow
    let deadline = Date().addingTimeInterval(Self.holdDelay)
    while true {
      guard let next = window.nextEvent(matching: [.leftMouseUp, .leftMouseDragged], until: deadline,
                                        inMode: .eventTracking, dequeue: true) else {
        isHighlighted = false
        Self.lastPress = "hold"
        return onHistory()
      }
      if next.type == .leftMouseUp {
        isHighlighted = false
        Self.lastPress = "click"
        if bounds.contains(convert(next.locationInWindow, from: nil)) { sendAction(action, to: target) }
        return
      }
      // Window coordinates run up: a drag down lowers y.
      if start.y - next.locationInWindow.y > 5 {
        isHighlighted = false
        Self.lastPress = "drag"
        return onHistory()
      }
    }
  }

  override func rightMouseDown(with event: NSEvent) {
    guard let onHistory, isEnabled else { return super.rightMouseDown(with: event) }
    Self.lastPress = "right"
    onHistory()
  }

  override func otherMouseDown(with event: NSEvent) {
    guard event.buttonNumber == 2, middleClick() else { return super.otherMouseDown(with: event) }
  }

  @discardableResult
  private func middleClick() -> Bool {
    guard isEnabled, let onNewTab else { return false }
    Self.lastPress = "middle"
    onNewTab()
    return true
  }

  /// A press as the pointer would make it, at the button's middle: `click`, `hold` (never released), `drag` (moved down
  /// 20 pt), `right` or `control`.
  func simulatePress(_ how: String) -> Bool {
    guard let window else { return false }
    let point = convert(NSPoint(x: bounds.midX, y: bounds.midY), to: nil)
    func event(_ type: NSEvent.EventType, _ at: NSPoint, _ flags: NSEvent.ModifierFlags = []) -> NSEvent? {
      NSEvent.mouseEvent(with: type, location: at, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                         windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
    }
    switch how {
    case "click", "hold", "drag":
      if how == "click", let up = event(.leftMouseUp, point) { NSApp.postEvent(up, atStart: false) }
      if how == "drag", let drag = event(.leftMouseDragged, NSPoint(x: point.x, y: point.y - 20)) { NSApp.postEvent(drag, atStart: false) }
      guard let down = event(.leftMouseDown, point) else { return false }
      mouseDown(with: down)
    case "right":
      guard let down = event(.rightMouseDown, point) else { return false }
      rightMouseDown(with: down)
    case "control":
      guard let down = event(.leftMouseDown, point, .control) else { return false }
      mouseDown(with: down)
    case "command":
      guard let down = event(.leftMouseDown, point, .command) else { return false }
      mouseDown(with: down)
    case "middle":
      return middleClick()
    default:
      return false
    }
    return true
  }
}

final class AddressPill: NSView {
  var onClick: (() -> Void)?
  private let label = NSTextField(labelWithString: "")
  private let securityIcon = NSImageView()
  private let searchIcon = NSImageView()
  /// Site controls (extensions, permissions, the site's actions) at the end of the address field; shown while there's a page.
  let siteButton = HoverIconButton.make("slider.horizontal.3", label: "Site Controls", size: 13)
  var onSiteControls: (() -> Void)?
  private(set) var text = ""
  private(set) var look = ConnectionLook.quiet

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.cornerRadius = 10
    layer?.cornerCurve = .continuous
    label.font = .systemFont(ofSize: 13)
    label.textColor = .secondaryLabelColor
    label.lineBreakMode = .byTruncatingHead
    securityIcon.symbolConfiguration = .init(pointSize: 12, weight: .medium)
    searchIcon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
    searchIcon.symbolConfiguration = .init(pointSize: 12, weight: .semibold)
    searchIcon.contentTintColor = .tertiaryLabelColor
    siteButton.isHidden = true
    siteButton.target = self
    siteButton.action = #selector(showSiteControls)
    addSubview(siteButton)
    addSubview(searchIcon)
    addSubview(securityIcon)
    addSubview(label)
  }

  required init?(coder: NSCoder) { fatalError() }

  override var isFlipped: Bool { true }
  override var wantsUpdateLayer: Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }

  override func updateLayer() {
    layer?.backgroundColor = SidebarColors.fill.cgColor
  }

  override func mouseDown(with event: NSEvent) { onClick?() }

  @objc private func showSiteControls() { onSiteControls?() }

  private var empty = true
  var showsSiteButton = true {
    didSet {
      guard oldValue != showsSiteButton else { return }
      siteButton.isHidden = empty || !showsSiteButton
      needsLayout = true
    }
  }

  var debug: [String: Any] {
    layoutSubtreeIfNeeded()
    return ["look": "\(look)", "icon": !securityIcon.isHidden, "textOffset": label.frame.midY - bounds.midY]
  }

  func show(url: String, security: String?) {
    // A view-source: address's host is its inner URL's: a long one loses its start there too.
    let components = URLComponents(string: AddressInput.innerURL(of: url))
    let hasHost = !(components?.host ?? "").isEmpty
    text = AddressInput.pillText(for: url)
    let empty = text.isEmpty
    label.stringValue = empty ? "Search or Enter URL…" : text
    label.lineBreakMode = hasHost ? .byTruncatingHead : .byTruncatingTail
    label.textColor = empty ? .tertiaryLabelColor : .secondaryLabelColor
    searchIcon.isHidden = !empty
    self.empty = empty
    siteButton.isHidden = empty || !showsSiteButton
    let look = ConnectionLook.of(level: security, url: url)
    securityIcon.image = look.symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: look.label) }
    securityIcon.contentTintColor = look.tint
    securityIcon.isHidden = empty || look.symbol == nil
    self.look = look
    needsLayout = true
  }

  override func layout() {
    super.layout()
    let mid = bounds.height / 2
    securityIcon.frame = NSRect(x: 12, y: mid - 8, width: 16, height: 16)
    searchIcon.frame = securityIcon.frame
    let x: CGFloat = securityIcon.isHidden && searchIcon.isHidden ? 12 : 34
    siteButton.frame = NSRect(x: bounds.width - 32, y: mid - 13, width: 26, height: 26)
    let right: CGFloat = siteButton.isHidden ? 12 : 36
    // The label draws from its frame's top, so a frame of exactly one line keeps the text on the field's middle.
    let line = ceil(label.intrinsicContentSize.height)
    label.frame = NSRect(x: x, y: (mid - line / 2).rounded(), width: bounds.width - x - right, height: line)
  }
}


/// A button that shows the pointing hand, as links and web buttons do.
final class PointingButton: NSButton {
  override func resetCursorRects() {
    addCursorRect(bounds, cursor: .pointingHand)
  }
}
