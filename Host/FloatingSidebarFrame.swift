import AppKit

final class FloatingSidebarFrame: NSView {
  private static let radius: CGFloat = 12
  var flatten: CGFloat = 0 {
    didSet {
      guard oldValue != flatten else { return }
      let radius = Self.radius * (1 - flatten)
      layer?.cornerRadius = radius
      content?.layer?.cornerRadius = radius
      layer?.borderWidth = 1 - flatten
      needsDisplay = true
      needsLayout = true
    }
  }

  var content: NSView? {
    didSet {
      oldValue?.removeFromSuperview()
      if let content {
        content.frame = bounds
        content.autoresizingMask = [.width, .height]
        content.wantsLayer = true
        content.layer?.cornerRadius = Self.radius * (1 - flatten)
        content.layer?.cornerCurve = .continuous
        content.layer?.masksToBounds = true
        addSubview(content)
      }
    }
  }

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.cornerRadius = Self.radius
    layer?.cornerCurve = .continuous
    layer?.masksToBounds = false
    layer?.borderWidth = 1
    // About 9 % darker at the panel's edge, gone within about 8 pt, a little deeper below (measured from a recording of
    // Arc's peek; Ardia's black 0.5, radius 20 read as too heavy).
    layer?.shadowColor = NSColor.black.cgColor
    layer?.shadowRadius = 8
    layer?.shadowOffset = CGSize(width: 0, height: -2)
  }

  required init?(coder: NSCoder) { fatalError() }

  override var wantsUpdateLayer: Bool { true }

  var isPrivate = false {
    didSet { needsDisplay = true }
  }

  override func updateLayer() {
    let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    layer?.backgroundColor = (isPrivate ? SidebarColors.privateBackground : SpaceLook.background).cgColor
    layer?.borderColor = (dark ? NSColor(white: 1, alpha: 0.1) : NSColor(white: 0, alpha: 0.1)).cgColor
    layer?.shadowOpacity = (dark ? 0.18 : 0.12) * Float(1 - flatten)
  }

  override func layout() {
    super.layout()
    let radius = min(Self.radius * (1 - flatten), bounds.width / 2, bounds.height / 2)
    layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }
}
