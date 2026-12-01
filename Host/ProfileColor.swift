import AppKit

extension NSColor {
  /// One colour for light appearances and another for dark, resolved when drawn.
  static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
    NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light }
  }
}

/// The chosen row of any list of Ray's own: a solid wash of the profile's colour over what the list sits on, 22 % (30 %
/// in dark mode); its text keeps the label colour. A mark drawn on it uses `mark(over:)`, which keeps 3:1 on the wash.
enum SelectedRow {
  static func fill(over background: NSColor) -> NSColor {
    ProfileColor.mix(NSColor(name: nil) { _ in ProfileColor.accent }, over: background, 0.22, dark: 0.30)
  }

  static func mark(over background: NSColor) -> NSColor {
    ProfileColor.legible(NSColor(name: nil) { _ in ProfileColor.accent }, on: fill(over: background), minimum: 3)
  }
}

/// The browser profile's colour, which every accent in Ray's own UI takes. Until the user picks one it is the lavender
/// of Dia's loading wash. Never use `NSColor.controlAccentColor`.
enum ProfileColor {
  /// Posted on the main thread after the colour changed; views that cache it as a layer colour refresh then.
  static let didChange = Notification.Name("RayProfileColorDidChange")

  /// The default colour, a little lighter on dark backgrounds so it reads the same.
  static let lavender = NSColor(name: nil) {
    $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(srgbRed: 0xA4 / 255.0, green: 0x86 / 255.0, blue: 0xF0 / 255.0, alpha: 1)
      : NSColor(srgbRed: 0x82 / 255.0, green: 0x57 / 255.0, blue: 0xE5 / 255.0, alpha: 1)
  }

  /// The swatches Settings offers after the default (`nil` is the lavender), each readable as a fill under white or black
  /// text.
  static let presets: [(name: String, hex: String)] = [
    ("Blue", "#2F6BEA"), ("Teal", "#12A594"), ("Green", "#3EA64A"), ("Amber", "#F2B01E"),
    ("Coral", "#F0654A"), ("Pink", "#E5589D"), ("Graphite", "#6B7280"),
  ]

  private(set) static var customHex: String?
  private static var custom: NSColor?

  static var accent: NSColor { spaceAccent ?? custom ?? lavender }

  /// The shown Space's own accent (`SpaceLook`), over the setting's colour while that Space shows; never saved here.
  private(set) static var spaceAccentHex: String?
  private static var spaceAccent: NSColor?

  static func override(hex: String?) {
    let valid = hex.flatMap { parse($0) != nil ? $0.uppercased() : nil }
    guard valid != spaceAccentHex else { return }
    spaceAccentHex = valid
    spaceAccent = valid.flatMap(parse).map { NSColor(srgbRed: $0.r, green: $0.g, blue: $0.b, alpha: 1) }
    NotificationCenter.default.post(name: didChange, object: nil)
  }

  static var isDefault: Bool { custom == nil }

  static func apply(hex: String?) {
    let valid = hex.flatMap { parse($0) != nil ? $0.uppercased() : nil }
    guard valid != customHex else { return }
    customHex = valid
    custom = valid.flatMap(parse).map { NSColor(srgbRed: $0.r, green: $0.g, blue: $0.b, alpha: 1) }
    NotificationCenter.default.post(name: didChange, object: nil)
  }

  static func parse(_ hex: String) -> (r: CGFloat, g: CGFloat, b: CGFloat)? {
    guard hex.count == 7, hex.hasPrefix("#"), let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
    return (CGFloat((value >> 16) & 0xFF) / 255, CGFloat((value >> 8) & 0xFF) / 255, CGFloat(value & 0xFF) / 255)
  }

  static func hex(of color: NSColor, appearance: NSAppearance.Name = .aqua) -> String {
    let rgb = resolved(color, appearance: appearance)
    func byte(_ v: CGFloat) -> Int { Int((v * 255).rounded()) }
    return String(format: "#%02X%02X%02X", byte(rgb.r), byte(rgb.g), byte(rgb.b))
  }

  private static func resolved(_ color: NSColor, appearance: NSAppearance.Name) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
    var out: (r: CGFloat, g: CGFloat, b: CGFloat) = (0, 0, 0)
    NSAppearance(named: appearance)?.performAsCurrentDrawingAppearance {
      let rgb = color.usingColorSpace(.sRGB) ?? color
      out = (rgb.redComponent, rgb.greenComponent, rgb.blueComponent)
    }
    return out
  }

  // MARK: Contrast

  static func luminance(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGFloat {
    func linear(_ c: CGFloat) -> CGFloat { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
  }

  static func contrast(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
    (max(a, b) + 0.05) / (min(a, b) + 0.05)
  }

  static func prefersWhite(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> Bool {
    let fill = luminance(r, g, b)
    return contrast(1, fill) >= contrast(0, fill)
  }

  /// White or black for something sitting on a fill of this colour, whichever has the higher WCAG contrast. Follows the
  /// appearance.
  static func foreground(on color: NSColor) -> NSColor {
    NSColor(name: nil) { appearance in
      let name = appearance.bestMatch(from: [.darkAqua, .aqua]) ?? .aqua
      let rgb = resolved(color, appearance: name)
      return prefersWhite(rgb.r, rgb.g, rgb.b) ? .white : .black
    }
  }

  /// The accent for a mark (line, dot, tick, tint, text) drawn on `background`: itself with at least `minimum` WCAG
  /// contrast there, else the same hue moved toward white (dark background) or black just far enough. Fills with text on
  /// them keep the exact colour and use `foreground(on:)`.
  static func visible(on background: NSColor, minimum: CGFloat = 3) -> NSColor {
    legible(NSColor(name: nil) { _ in accent }, on: background, minimum: minimum)
  }

  /// The same for any colour (a tint of the accent, say). Both may be dynamic; resolved when drawn.
  static func legible(_ color: NSColor, on background: NSColor, minimum: CGFloat = 4.5) -> NSColor {
    NSColor(name: nil) { appearance in
      let name = appearance.bestMatch(from: [.darkAqua, .aqua]) ?? .aqua
      let rgb = legible(resolved(color, appearance: name), on: resolved(background, appearance: name), minimum: minimum)
      return NSColor(srgbRed: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1)
    }
  }

  static func mix(_ a: NSColor, over b: NSColor, _ light: CGFloat, dark: CGFloat? = nil) -> NSColor {
    NSColor(name: nil) { appearance in
      let name = appearance.bestMatch(from: [.darkAqua, .aqua]) ?? .aqua
      let amount = name == .darkAqua ? dark ?? light : light
      let x = resolved(a, appearance: name), y = resolved(b, appearance: name)
      return NSColor(srgbRed: y.r + (x.r - y.r) * amount, green: y.g + (x.g - y.g) * amount,
                     blue: y.b + (x.b - y.b) * amount, alpha: 1)
    }
  }

  static func contrast(_ a: NSColor, _ b: NSColor, appearance: NSAppearance.Name) -> CGFloat {
    let x = resolved(a, appearance: appearance), y = resolved(b, appearance: appearance)
    return contrast(luminance(x.r, x.g, x.b), luminance(y.r, y.g, y.b))
  }

  private static func legible(_ fg: (r: CGFloat, g: CGFloat, b: CGFloat), on bg: (r: CGFloat, g: CGFloat, b: CGFloat),
                              minimum: CGFloat) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
    let back = luminance(bg.r, bg.g, bg.b)
    func ratio(_ c: (r: CGFloat, g: CGFloat, b: CGFloat)) -> CGFloat { contrast(luminance(c.r, c.g, c.b), back) }
    guard ratio(fg) < minimum else { return fg }
    // Hue, saturation and lightness (HSL), so lightness alone moves.
    let high = max(fg.r, fg.g, fg.b), low = min(fg.r, fg.g, fg.b), lightness = (high + low) / 2
    let chroma = high - low
    let saturation = chroma == 0 ? 0 : chroma / (1 - abs(2 * lightness - 1))
    var hue: CGFloat = 0
    if chroma > 0 {
      if high == fg.r { hue = ((fg.g - fg.b) / chroma).truncatingRemainder(dividingBy: 6) }
      else if high == fg.g { hue = (fg.b - fg.r) / chroma + 2 }
      else { hue = (fg.r - fg.g) / chroma + 4 }
      if hue < 0 { hue += 6 }
    }
    func rgb(_ l: CGFloat) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
      let c = (1 - abs(2 * l - 1)) * saturation, x = c * (1 - abs(hue.truncatingRemainder(dividingBy: 2) - 1)), m = l - c / 2
      let (r, g, b): (CGFloat, CGFloat, CGFloat) = switch Int(hue) {
      case 0: (c, x, 0)
      case 1: (x, c, 0)
      case 2: (0, c, x)
      case 3: (0, x, c)
      case 4: (x, 0, c)
      default: (c, 0, x)
      }
      return (min(1, max(0, r + m)), min(1, max(0, g + m)), min(1, max(0, b + m)))
    }
    // Toward whichever end the background is farther from; the least change that reaches the contrast.
    let lighter = contrast(1, back) >= contrast(0, back)
    var near = lightness, far: CGFloat = lighter ? 1 : 0
    for _ in 0..<20 {
      let mid = (near + far) / 2
      if ratio(rgb(mid)) >= minimum { far = mid } else { near = mid }
    }
    return rgb(far)
  }

  static func foregroundName(on color: NSColor, appearance: NSAppearance.Name = .aqua) -> String {
    let rgb = resolved(color, appearance: appearance)
    return prefersWhite(rgb.r, rgb.g, rgb.b) ? "white" : "black"
  }
}
