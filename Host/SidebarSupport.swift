import AppKit

/// The symbols rows and tiles show again on every refresh of the sidebar (each tab switch is one): one image per symbol,
/// and an image view takes an image only when it isn't the one it has. A new `NSImage` each time made AppKit draw every
/// row's symbols again on every switch (3–4 ms of the main thread with 8 tabs).
enum RowSymbols {
  private static var images: [String: NSImage] = [:]
  static var sets = 0

  static func named(_ symbol: String, label: String? = nil) -> NSImage? {
    let key = label.map { "\(symbol)|\($0)" } ?? symbol
    if let image = images[key] { return image }
    let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
    images[key] = image
    return image
  }
}

extension NSImageView {
  func setImage(_ new: NSImage?) {
    guard image !== new else { return }
    RowSymbols.sets += 1
    image = new
  }
}

/// Icons on whole device pixels: a 16 pt favicon at a half point (a 41 pt row's middle) is a whole pixel on a Retina display but straddles
/// two on a 1x monitor, where it drew smeared.
enum PixelGrid {
  static var scaleOverride: CGFloat?

  static func scale(of view: NSView) -> CGFloat {
    if let scale = scaleOverride { return scale }
    return view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
  }

  /// `rect` (in `view`) moved by under a pixel so its corner sits on the window's pixel grid; its size is kept.
  static func align(_ rect: NSRect, in view: NSView) -> NSRect {
    let scale = scale(of: view)
    let corner = view.convert(rect.origin, to: nil)
    let snapped = NSPoint(x: (corner.x * scale).rounded() / scale, y: (corner.y * scale).rounded() / scale)
    // Back through the view so a flipped one moves the right way.
    let origin = view.convert(snapped, from: nil)
    return NSRect(origin: origin, size: rect.size)
  }

  static func offGrid(_ view: NSView) -> CGFloat {
    let scale = scale(of: view)
    let frame = view.convert(view.bounds, to: nil)
    return max(abs(frame.minX * scale - (frame.minX * scale).rounded()), abs(frame.minY * scale - (frame.minY * scale).rounded()))
  }
}

final class DropHintView: NSView {
  private let outline = CAShapeLayer()
  private let label: NSTextField
  private let icon = NSImageView()
  private let inset: CGFloat
  /// Lit while the dragged tab would land here; dim while it's only on offer.
  var active = true {
    didSet { if oldValue != active { needsDisplay = true } }
  }

  init(symbol: String?, title: String, inset: CGFloat = SidebarRowView.fillInset) {
    label = NSTextField(labelWithString: title)
    self.inset = inset
    super.init(frame: .zero)
    wantsLayer = true
    outline.lineWidth = 1
    layer?.addSublayer(outline)
    icon.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
    icon.isHidden = symbol == nil
    icon.symbolConfiguration = .init(pointSize: 12, weight: .medium)
    icon.contentTintColor = .secondaryLabelColor
    label.font = .systemFont(ofSize: 13, weight: .medium)
    label.textColor = .secondaryLabelColor
    addSubview(icon)
    addSubview(label)
  }

  required init?(coder: NSCoder) { fatalError() }

  override var isFlipped: Bool { true }
  override var wantsUpdateLayer: Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  override func updateLayer() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let accent = ProfileColor.accent
    outline.fillColor = accent.withAlphaComponent(active ? 0.22 : 0.1).cgColor
    outline.strokeColor = accent.withAlphaComponent(active ? 0.65 : 0.3).cgColor
    CATransaction.commit()
    label.textColor = active ? .labelColor : .secondaryLabelColor
    icon.contentTintColor = accent
  }

  override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let rect = bounds.insetBy(dx: 0.5, dy: inset + 0.5)
    let radius: CGFloat = inset == 0 ? 10 : SidebarRowView.fillRadius
    outline.frame = bounds
    outline.path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    CATransaction.commit()
    let mid = bounds.height / 2
    if label.stringValue.isEmpty {
      icon.frame = PixelGrid.align(NSRect(x: (bounds.width - 16) / 2, y: mid - 8, width: 16, height: 16), in: self)
    } else if inset == 0 {
      // A tile: icon and title centred together.
      let width = min(ceil(label.intrinsicContentSize.width), bounds.width - 40)
      let x = (bounds.width - width - 22) / 2
      icon.frame = PixelGrid.align(NSRect(x: x, y: mid - 8, width: 16, height: 16), in: self)
      label.frame = NSRect(x: x + 22, y: mid - 10, width: width, height: 20)
    } else {
      icon.frame = PixelGrid.align(NSRect(x: 9, y: mid - 8, width: 16, height: 16), in: self)
      label.frame = NSRect(x: 35, y: mid - 10, width: bounds.width - 45, height: 20)
    }
  }
}

/// Whether a pinned tab or favorite is open: a tiny grey dot, like the Dock's running-app dot, that fades in when the tab
/// opens and out when it closes. Kept quiet on purpose (an accent dot with a glow and a pulse read as too loud). Today's
/// tabs are open by nature and get no dot.
final class TabResidency {
  private var entryID: UUID?
  private var live = false
  private let dot = CALayer()
  private weak var host: NSView?

  var showsDot: Bool { live && !dot.isHidden }

  func show(_ entry: SidebarEntry, in host: NSView) {
    attach(to: host)
    let wanted = entry.kind != .today && entry.isLive
    let woke = entry.id == entryID && !live && wanted
    let slept = entry.id == entryID && live && !wanted
    entryID = entry.id
    live = wanted
    host.effectiveAppearance.performAsCurrentDrawingAppearance {
      dot.backgroundColor = NSColor.secondaryLabelColor.cgColor
    }
    if woke {
      dot.isHidden = false
      fadeDot(to: 1)
    } else if slept {
      fadeDot(to: 0)
    } else {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      dot.isHidden = !wanted
      dot.opacity = 1
      CATransaction.commit()
    }
  }

  func placeDot(at centre: CGPoint) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    dot.position = centre
    CATransaction.commit()
  }

  private func attach(to host: NSView) {
    guard self.host !== host, let layer = host.layer else { return }
    self.host = host
    dot.bounds = CGRect(x: 0, y: 0, width: 3, height: 3)
    dot.cornerRadius = 1.5
    dot.isHidden = true
    dot.zPosition = 5
    layer.addSublayer(dot)
  }

  private func fadeDot(to value: Float) {
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = 1 - value
    fade.toValue = value
    fade.duration = 0.25
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    dot.opacity = value
    CATransaction.commit()
    dot.add(fade, forKey: "fade")
  }
}

final class PrivateBadge: NSView {
  private let icon = NSImageView()
  private let label = NSTextField(labelWithString: "Private")

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.cornerRadius = 11
    layer?.backgroundColor = NSColor(srgbRed: 0.62, green: 0.48, blue: 1, alpha: 0.18).cgColor
    icon.image = NSImage(systemSymbolName: "eyeglasses", accessibilityDescription: nil)
    icon.symbolConfiguration = .init(pointSize: 11, weight: .semibold)
    icon.contentTintColor = NSColor(srgbRed: 0.78, green: 0.7, blue: 1, alpha: 1)
    label.font = .systemFont(ofSize: 12, weight: .semibold)
    label.textColor = NSColor(srgbRed: 0.85, green: 0.8, blue: 1, alpha: 1)
    addSubview(icon)
    addSubview(label)
    setAccessibilityLabel("Private window")
  }

  required init?(coder: NSCoder) { fatalError() }

  override var fittingSize: NSSize { NSSize(width: 8 + 18 + 4 + ceil(label.intrinsicContentSize.width) + 9, height: 22) }

  override func layout() {
    super.layout()
    icon.frame = NSRect(x: 8, y: (bounds.height - 14) / 2, width: 18, height: 14)
    label.frame = NSRect(x: 30, y: (bounds.height - 16) / 2, width: bounds.width - 36, height: 16)
  }
}

/// The sidebar's list: a sideways two-finger swipe that starts on it changes Space (`SidebarView.spaceSwipe`) instead of
/// reaching the scroll view.
final class SpaceSwipeScrollView: NSScrollView {
  var onSwipe: ((NSEvent) -> Bool)?

  override func scrollWheel(with event: NSEvent) {
    if onSwipe?(event) == true { return }
    super.scrollWheel(with: event)
  }
}

extension NSView {
  /// Whether this view is what the pointer is over, not covered by something on top of it (the Library sheet over the tab
  /// list: a tracking area fires by geometry alone, so rows under the sheet lit up).
  func isTopmost(at event: NSEvent) -> Bool {
    guard let window, event.window === window, let root = window.contentView,
          let hit = root.hitTest(root.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow)
    else { return true }
    return hit === self || hit.isDescendant(of: self)
  }
}
