import AppKit

final class FavoriteTileView: NSView, Liftable {
  // Moved to a display of another scale: the icon goes back on its pixels.
  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    needsLayout = true
  }
  var onClick: (() -> Void)?
  var onPointer: ((NSEvent) -> Void)?
  var menuProvider: (() -> NSMenu?)?
  private let icon = NSImageView()
  var iconView: NSView { icon }
  var iconFaded: Bool { icon.alphaValue < 1 }
  private var selected = false
  private var lifted = false
  private(set) var hovered = false
  /// The hover brightening: a layer over the tile's fill whose opacity fades (0.12 s) with the pointer.
  private let hoverFill = CALayer()
  static let hoverFade: CFTimeInterval = 0.12
  static var fadesStarted = 0
  /// Selected: a ring and wash from the tile's own favicon (none for the globe).
  private let selection = TileSelectionLayer()
  private var favicon: NSImage?
  var ringShown: Bool { !selection.isHidden }
  /// A sound mark on a favorite: an 8 pt filled speaker in the tile's bottom right (3 pt up, 4 pt in). The row menu mutes;
  /// the mark takes no click.
  private let soundBadge = NSImageView()
  private(set) var soundShown: SidebarView.Sound?
  /// The share mark on a favorite: an 8 pt filled screen (shared, in the profile's colour) or a red dot (sharing) in the
  /// tile's bottom left. The row menu has nothing for it; it takes no click.
  private let shareBadge = NSImageView()
  private(set) var shareShown: ShareMark?

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.cornerRadius = 10
    layer?.cornerCurve = .continuous
    layer?.addSublayer(selection)
    hoverFill.cornerRadius = 10
    hoverFill.cornerCurve = .continuous
    hoverFill.opacity = 0
    layer?.addSublayer(hoverFill)
    icon.imageScaling = .scaleProportionallyUpOrDown
    addSubview(icon)
    soundBadge.symbolConfiguration = .init(pointSize: 8, weight: .regular)
    soundBadge.contentTintColor = .secondaryLabelColor
    soundBadge.isHidden = true
    addSubview(soundBadge)
    shareBadge.symbolConfiguration = .init(pointSize: 8, weight: .regular)
    shareBadge.isHidden = true
    addSubview(shareBadge)
    addTrackingArea(NSTrackingArea(
      rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
  }

  required init?(coder: NSCoder) { fatalError() }

  override var wantsUpdateLayer: Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }

  override func updateLayer() {
    let ringed = updateSelection()
    layer?.backgroundColor = ringed ? NSColor.clear.cgColor
      : (lifted ? SidebarColors.lifted : selected ? SidebarColors.selected : SidebarColors.fill).cgColor
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    hoverFill.backgroundColor = SidebarColors.tileHover.cgColor
    CATransaction.commit()
    Lift.shadow(layer, lifted, radius: 10)
  }

  override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    hoverFill.frame = bounds
    selection.frame = bounds
    CATransaction.commit()
    updateSelection()
    // 16 pt favicon.
    icon.frame = PixelGrid.align(NSRect(x: (bounds.width - 16) / 2, y: (bounds.height - 16) / 2, width: 16, height: 16), in: self)
    soundBadge.frame = NSRect(x: bounds.width - 4 - 12, y: 3, width: 12, height: 10)
    shareBadge.frame = NSRect(x: 4, y: 3, width: 12, height: 10)
    residency.placeDot(at: CGPoint(x: bounds.midX, y: 6))
  }

  @discardableResult private func updateSelection() -> Bool {
    let blurred = selected && !lifted ? favicon.flatMap(BlurredIcon.of) : nil
    let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    selection.show(blurred, dark: dark, radius: 10, scale: window?.backingScaleFactor ?? 2)
    return blurred != nil
  }

  var hoverShown: Bool { hoverFill.opacity > 0.5 }

  func setHovered(_ on: Bool) {
    hovered = on
    updateHover()
  }

  private func updateHover() {
    let target: Float = hovered && !selected && !lifted ? 1 : 0
    guard hoverFill.opacity != target else { return }
    let from = hoverFill.presentation()?.opacity ?? hoverFill.opacity
    hoverFill.opacity = target
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = from
    fade.toValue = target
    fade.duration = Self.hoverFade
    fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
    hoverFill.add(fade, forKey: "hover")
    Self.fadesStarted += 1
  }

  override func mouseEntered(with event: NSEvent) { setHovered(isTopmost(at: event)) }
  override func mouseExited(with event: NSEvent) { setHovered(false) }

  func setLifted(_ lifted: Bool) {
    self.lifted = lifted
    needsDisplay = true
    updateHover()
  }

  // The icon would take the press and keep the drag for itself.
  override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func mouseDown(with event: NSEvent) {
    onPointer?(event)
    onClick?()
  }

  override func mouseDragged(with event: NSEvent) { onPointer?(event) }
  override func mouseUp(with event: NSEvent) { onPointer?(event) }
  override func menu(for event: NSEvent) -> NSMenu? { menuProvider?() ?? super.menu(for: event) }

  let residency = TabResidency()

  func show(_ entry: SidebarEntry, icon image: NSImage?, selected: Bool) {
    self.selected = selected
    favicon = image
    icon.setImage(image ?? RowSymbols.named("globe"))
    icon.contentTintColor = image == nil ? .secondaryLabelColor : nil
    icon.alphaValue = SidebarView.iconAlpha(for: entry)
    residency.show(entry, in: self)
    let sound = SidebarView.sound(for: entry)
    if sound != soundShown {
      soundShown = sound
      soundBadge.isHidden = sound == nil
      soundBadge.image = sound.flatMap {
        NSImage(systemSymbolName: $0 == .muted ? "speaker.slash.fill" : "speaker.wave.2.fill", accessibilityDescription: nil)
      }
    }
    let share = SidebarView.share(for: entry)
    if share != shareShown {
      shareShown = share
      shareBadge.isHidden = share == nil
      shareBadge.image = share.flatMap {
        NSImage(systemSymbolName: $0 == .shared ? "rectangle.inset.filled" : "circle.fill", accessibilityDescription: nil)
      }
      shareBadge.contentTintColor = share == .shared ? ProfileColor.accent : .systemRed
    }
    toolTip = entry.displayTitle
    needsDisplay = true
    updateHover()
  }
}
