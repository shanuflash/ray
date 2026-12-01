import AppKit
import QuartzCore

// MARK: Note icon

final class NoteIconView: NSView {
  private let kind: NoteIcon
  private let image = NSImageView()
  private let track = CAShapeLayer()
  private let arc = CAShapeLayer()

  var progress: Double = 0 {
    didSet { arc.strokeEnd = CGFloat(min(1, max(0, progress))) }
  }

  init(_ kind: NoteIcon) {
    self.kind = kind
    super.init(frame: NSRect(x: 0, y: 0, width: 18, height: 18))
    wantsLayer = true
    switch kind {
    case .symbol(let name):
      symbol(name, weight: .medium)
    case .done:
      symbol("checkmark.circle.fill", weight: .regular)
    case .warning:
      symbol("exclamationmark.triangle.fill", weight: .regular)
    case .spinner, .progress:
      // From twelve o'clock, clockwise (the view's layer is y-up).
      let path = CGMutablePath()
      path.addArc(center: CGPoint(x: 9, y: 9), radius: 7, startAngle: .pi / 2, endAngle: .pi / 2 - 2 * .pi, clockwise: true)
      for shape in [track, arc] {
        shape.path = path
        shape.fillColor = nil
        shape.lineWidth = 2
        shape.lineCap = .round
        shape.frame = bounds
        layer?.addSublayer(shape)
      }
      if case .progress(let value) = kind {
        arc.strokeEnd = CGFloat(value)
      } else {
        arc.strokeEnd = 0.26
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0
        spin.toValue = -2 * Double.pi
        spin.duration = 0.8
        spin.repeatCount = .infinity
        arc.add(spin, forKey: "spin")
      }
    }
    refreshColors()
  }

  required init?(coder: NSCoder) { fatalError() }

  private func symbol(_ name: String, weight: NSFont.Weight) {
    image.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
    image.symbolConfiguration = .init(pointSize: 14, weight: weight)
    image.frame = bounds
    image.imageScaling = .scaleProportionallyDown
    addSubview(image)
  }

  /// The profile's colour, moved just far enough to read on the note (a warning stays grey).
  static var accent: NSColor { ProfileColor.visible(on: SurfaceBackdrop.solidFill, minimum: 3) }

  func refreshColors() {
    image.contentTintColor = kind == .warning ? .secondaryLabelColor : Self.accent
    effectiveAppearance.performAsCurrentDrawingAppearance {
      track.strokeColor = Self.accent.withAlphaComponent(0.2).cgColor
      arc.strokeColor = Self.accent.cgColor
    }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshColors()
  }
}

// MARK: Note figure

/// Bold monospaced digits; a new value rolls only the characters that changed, up for a bigger number, down for a
/// smaller one, on the sidebar's spring.
final class NoteFigureView: NSView {
  private static let font = NSFont.monospacedDigitSystemFont(ofSize: 14.5, weight: .semibold)
  private var text: String
  private var cells: [CALayer] = []
  let lineHeight: CGFloat = ceil(NoteFigureView.font.ascender - NoteFigureView.font.descender + NoteFigureView.font.leading)

  init(text: String) {
    self.text = text
    super.init(frame: .zero)
    wantsLayer = true
    rebuild(rolling: nil)
  }

  required init?(coder: NSCoder) { fatalError() }

  override var isFlipped: Bool { false }

  var naturalWidth: CGFloat { ceil(text.map(Self.width).reduce(0, +)) }

  private static func width(_ character: Character) -> CGFloat {
    (String(character) as NSString).size(withAttributes: [.font: font]).width
  }

  private static func number(_ text: String) -> Double { Double(text.filter { $0.isNumber || $0 == "." }) ?? 0 }

  func set(_ new: String) {
    guard new != text else { return }
    let old = text
    text = new
    rebuild(rolling: (old, Self.number(new) >= Self.number(old)))
  }

  private var ink: CGColor {
    var color = NSColor.labelColor.cgColor
    effectiveAppearance.performAsCurrentDrawingAppearance { color = NSColor.labelColor.cgColor }
    return color
  }

  private func textLayer(_ character: String) -> CATextLayer {
    let layer = CATextLayer()
    layer.string = character
    layer.font = Self.font
    layer.fontSize = Self.font.pointSize
    layer.foregroundColor = ink
    layer.contentsScale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    layer.alignmentMode = .center
    return layer
  }

  /// Characters are laid out right-aligned (units stay put; "90%" to "100%" adds a digit on the left).
  private func rebuild(rolling: (old: String, up: Bool)?) {
    cells.forEach { $0.removeFromSuperlayer() }
    cells = []
    let characters = Array(text)
    let old = rolling.map { Array($0.old) } ?? []
    let reduce = Notes.reduceMotion
    var x = max(0, bounds.width - naturalWidth)
    for (index, character) in characters.enumerated() {
      let width = Self.width(character)
      let cell = CALayer()
      cell.masksToBounds = true
      cell.frame = CGRect(x: x, y: 0, width: width, height: lineHeight)
      layer?.addSublayer(cell)
      cells.append(cell)
      x += width
      let fromEnd = characters.count - index
      let previous = old.count >= fromEnd ? old[old.count - fromEnd] : nil
      let incoming = textLayer(String(character))
      incoming.frame = cell.bounds
      cell.addSublayer(incoming)
      guard let rolling, previous != character, !reduce else { continue }
      // Up: the old character leaves through the top and the new one comes from below; down, the other way.
      let travel = rolling.up ? lineHeight : -lineHeight
      let delay = Double(fromEnd - 1) * 0.018
      roll(incoming, from: -travel, to: 0, delay: delay)
      if let previous {
        let outgoing = textLayer(String(previous))
        outgoing.frame = cell.bounds.offsetBy(dx: 0, dy: travel)
        cell.addSublayer(outgoing)
        roll(outgoing, from: 0, to: travel, delay: delay)
      } else {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.16
        incoming.add(fade, forKey: "fade")
      }
    }
  }

  private func roll(_ layer: CALayer, from: CGFloat, to: CGFloat, delay: Double) {
    let spring = Spring.caAnimation(keyPath: "transform.translation.y", from: from, to: to)
    spring.beginTime = CACurrentMediaTime() + delay
    spring.fillMode = .backwards
    layer.add(spring, forKey: "roll")
  }

  override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    var x = max(0, bounds.width - naturalWidth)
    for (cell, character) in zip(cells, text) {
      let width = Self.width(character)
      cell.frame = CGRect(x: x, y: 0, width: width, height: lineHeight)
      x += width
    }
    CATransaction.commit()
  }

  func refreshColors() {
    let ink = self.ink
    for cell in cells { for case let text as CATextLayer in cell.sublayers ?? [] { text.foregroundColor = ink } }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshColors()
  }

  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    let scale = window?.backingScaleFactor ?? 2
    cells.forEach { $0.sublayers?.forEach { $0.contentsScale = scale } }
  }
}

// MARK: Note button

/// A 28 pt button on a note, in `ButtonLook` (as panels' buttons): a grey wash, or the profile's colour for a question's
/// primary answer; a title or an icon.
final class NoteButton: NSView {
  let action: NoteAction
  private let primary: Bool
  private let label = NSTextField(labelWithString: "")
  private let image = NSImageView()
  private var hovered = false
  private var down = false
  var onClick: (() -> Void)?
  private static let font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
  private static let boldFont = NSFont.systemFont(ofSize: 12.5, weight: .semibold)

  init(_ action: NoteAction, primary: Bool) {
    self.action = action
    self.primary = primary
    super.init(frame: .zero)
    wantsLayer = true
    ButtonLook.shape(layer)
    if let title = action.title {
      label.stringValue = title
      label.font = primary || action.destructive ? Self.boldFont : Self.font
      label.alignment = .center
      addSubview(label)
    } else if let symbol = action.symbol {
      image.image = NSImage(systemSymbolName: symbol, accessibilityDescription: action.label)
      image.symbolConfiguration = .init(pointSize: 13, weight: .medium)
      image.contentTintColor = .labelColor
      addSubview(image)
    }
    setAccessibilityElement(true)
    setAccessibilityRole(.button)
    setAccessibilityLabel(action.label)
  }

  required init?(coder: NSCoder) { fatalError() }

  override var isFlipped: Bool { true }
  override var wantsUpdateLayer: Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }

  var width: CGFloat {
    guard let title = action.title else { return 28 }
    return ceil((title as NSString).size(withAttributes: [.font: label.font!]).width) + 4 + 22
  }

  override func updateLayer() {
    let kind: ButtonLook.Kind = action.destructive ? .destructive : primary ? .primary : .plain
    layer?.backgroundColor = ButtonLook.fill(kind, hovered: hovered, pressed: down).cgColor
    label.textColor = ButtonLook.ink(kind)
  }

  override func layout() {
    super.layout()
    let height = ceil(label.intrinsicContentSize.height)
    label.frame = NSRect(x: 0, y: ((bounds.height - height) / 2).rounded(), width: bounds.width, height: height)
    image.frame = bounds.insetBy(dx: 6, dy: 6)
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                   owner: self, userInfo: nil))
  }

  override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
  override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }
  override func mouseDown(with event: NSEvent) { down = true; needsDisplay = true }

  override func mouseUp(with event: NSEvent) {
    down = false
    needsDisplay = true
    if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
  }

  override func accessibilityPerformPress() -> Bool {
    onClick?()
    return true
  }
}
