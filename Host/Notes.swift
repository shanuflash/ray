import AppKit
import QuartzCore

// Short messages at one of six spots on the page, one per spot: a new note in a taken spot reshapes the one there,
// notes in different spots show together. Motion is the sidebar's spring (0.26 s, damping 0.86) in, reshaping and
// making way; 160 ms out; Reduce Motion keeps only the fades.
// Copy: a label for what just happened is Title Case ("Copied Current URL"); anything longer is one sentence in
// sentence case with no full stop.

enum NoteSpot: String, CaseIterable {
  case topLeading, top, topTrailing, bottomLeading, bottom, bottomTrailing

  var isTop: Bool { self == .topLeading || self == .top || self == .topTrailing }
  var isCenter: Bool { self == .top || self == .bottom }
  var isLeading: Bool { self == .topLeading || self == .bottomLeading }
}

enum NoteIcon: Equatable {
  case symbol(String)
  case spinner
  case progress(Double)
  case done
  case warning
}

/// A button on a note. The last one of a note that asks is the primary (filled in the profile's colour).
struct NoteAction {
  let title: String?
  let symbol: String?
  let label: String
  /// Whether pressing it closes the note (Share leaves it open for its share menu).
  let closesNote: Bool
  var destructive = false
  let run: (NSView) -> Void

  init(_ title: String, destructive: Bool = false, run: @escaping () -> Void) {
    self.title = title
    symbol = nil
    label = title
    closesNote = true
    self.destructive = destructive
    self.run = { _ in run() }
  }

  init(symbol: String, label: String, closesNote: Bool = true, run: @escaping (NSView) -> Void) {
    title = nil
    self.symbol = symbol
    self.label = label
    self.closesNote = closesNote
    self.run = run
  }
}

enum NoteLasting: Equatable {
  /// 2.4 s, longer for longer text (up to 6 s); 6 s with a button; 1.4 s for a figure.
  case auto
  case seconds(TimeInterval)
  case held
}

struct Note {
  var text: String
  var detail: String?
  var icon: NoteIcon?
  var figure: Bool
  var actions: [NoteAction]
  var spot: NoteSpot
  var lasts: NoteLasting
  var key: String?
  /// A question: its buttons ignore clicks for its first 0.5 s, and ignoring it is "no".
  var asks: Bool

  init(_ text: String, detail: String? = nil, icon: NoteIcon? = nil, figure: Bool = false, actions: [NoteAction] = [],
       spot: NoteSpot = .topTrailing, lasts: NoteLasting = .auto, key: String? = nil, asks: Bool = false) {
    self.text = text
    self.detail = detail
    self.icon = icon
    self.figure = figure
    self.actions = actions
    self.spot = spot
    self.lasts = lasts
    self.key = key
    self.asks = asks
  }

  var lifetime: TimeInterval? {
    switch lasts {
    case .held: return nil
    case .seconds(let seconds): return seconds
    case .auto: break
    }
    if figure { return 1.4 }
    let reading = min(max(2.4, Double(text.count + (detail?.count ?? 0)) * 0.055), 6)
    return actions.isEmpty ? reading : max(reading, 6)
  }

  static func copied(_ text: String, share: @escaping (NSView) -> Void) -> Note {
    Note(text, icon: .symbol("link"),
         actions: [NoteAction(symbol: "square.and.arrow.up", label: "Share", closesNote: false, run: share)],
         lasts: .seconds(3))
  }

  static func zoom(_ factor: Double) -> Note {
    Note("\(Int((factor * 100).rounded()))%", figure: true, key: "zoom")
  }
}

struct NoteHandle {
  weak var notes: Notes?
  let serial: Int

  var isShown: Bool { notes?.view(serial: serial) != nil }

  func update(_ change: (inout Note) -> Void) {
    guard let notes, let view = notes.view(serial: serial) else { return }
    var note = view.note
    change(&note)
    notes.show(note, replacing: view)
  }

  func dismiss() { notes?.view(serial: serial)?.leave() }
}

// MARK: Notes

final class Notes {
  static let inset: CGFloat = 10
  static let gap: CGFloat = 8

  private weak var host: NSView?
  private var views: [NoteSpot: NoteView] = [:]
  private var page: NSRect = .zero
  private var topTrailingClearance: CGFloat = 0
  private var serial = 0
  private var shifts: [NoteSpot: Spring] = [:]
  private var observation: SettingsObservation?
  private(set) var steps: [String: Int] = ["entered": 0, "reshaped": 0, "rolled": 0, "madeWay": 0, "left": 0]
  private(set) var pressed = 0
  private(set) var tooEarly = 0
  var onChange: (() -> Void)?

  init(host: NSView) {
    self.host = host
    observation = RaySettings.shared.observe(.surfaceStyle) { [weak self] _ in
      self?.views.values.forEach { $0.applyStyle() }
      self?.onChange?()
    }
    NotificationCenter.default.addObserver(forName: ProfileColor.didChange, object: nil, queue: .main) { [weak self] _ in
      self?.views.values.forEach { $0.refreshColors() }
    }
  }

  static var style: String { SurfaceBackdrop.style }
  static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

  @discardableResult
  func show(_ note: Note) -> NoteHandle { show(note, replacing: nil) }

  @discardableResult
  func show(_ note: Note, replacing: NoteView?) -> NoteHandle {
    guard let host else { return NoteHandle(notes: nil, serial: 0) }
    // A key lives in one spot: moving it closes it where it was.
    if let key = note.key {
      for (spot, view) in views where spot != note.spot && view.note.key == key && !view.leaving { view.leave() }
    }
    if let replacing, replacing.spot != note.spot { replacing.leave() }
    serial += 1
    if let view = views[note.spot], !view.leaving {
      view.replace(with: note, serial: serial)
    } else {
      views[note.spot]?.removeNow()
      let view = NoteView(note: note, serial: serial, notes: self)
      views[note.spot] = view
      host.addSubview(view, positioned: .above, relativeTo: nil)
      view.enter()
    }
    resolve()
    views[note.spot]?.isNew = false
    onChange?()
    return NoteHandle(notes: self, serial: serial)
  }

  func dismiss(spot: NoteSpot) { views[spot]?.leave() }
  func dismiss(key: String) { views.values.filter { $0.note.key == key }.forEach { $0.leave() } }
  /// Notes a panel is opening over leave (a panel the user opened beats a passing note).
  func dismiss(overlapping frame: NSRect) {
    views.values.filter { !$0.leaving && $0.frame.intersects(frame.insetBy(dx: -4, dy: -4)) }.forEach { $0.leave() }
  }

  @discardableResult
  func update(key: String, _ change: (inout Note) -> Void) -> Bool {
    guard let view = views.values.first(where: { $0.note.key == key && !$0.leaving }) else { return false }
    var note = view.note
    change(&note)
    show(note, replacing: view)
    return true
  }

  func view(serial: Int) -> NoteView? { views.values.first { $0.serial == serial && !$0.leaving } }

  func view(at spot: NoteSpot) -> NSView? { views[spot].flatMap { $0.leaving ? nil : $0 } }

  /// Where the bottom corner note in `spot` settles (not where its entrance has it this frame), for things that keep
  /// clear of it (the link preview).
  func settledFrame(at spot: NoteSpot) -> NSRect? {
    guard !spot.isTop, !spot.isCenter, let view = views[spot], !view.leaving else { return nil }
    let size = view.targetSize
    let x = spot.isLeading ? page.minX + Self.inset : page.maxX - Self.inset - size.width
    return NSRect(x: x.rounded(), y: (page.minY + Self.inset).rounded(), width: size.width.rounded(), height: size.height.rounded())
  }

  /// The page's frame in `host`, and how far below the page's top the top-right note keeps (the find bar).
  func layout(in page: NSRect, topTrailingClearance: CGFloat) {
    let changed = page != self.page || topTrailingClearance != self.topTrailingClearance
    self.page = page
    self.topTrailingClearance = topTrailingClearance
    guard changed else { return }
    views.values.forEach { $0.contentLimitChanged() }
    resolve(animated: false)
    views.values.forEach(place)
  }

  var maxWidth: CGFloat { max(120, page.width - Self.inset * 2) }

  func place(_ view: NoteView) {
    let size = view.currentSize
    let spot = view.spot
    let x: CGFloat
    if spot.isLeading { x = page.minX + Self.inset }
    else if spot.isCenter { x = page.midX - size.width / 2 }
    else { x = page.maxX - Self.inset - size.width }
    let shift = shifts[spot]?.value ?? 0
    let y: CGFloat
    if spot.isTop {
      let clearance = spot == .topTrailing ? topTrailingClearance : 0
      y = page.maxY - Self.inset - clearance - shift - size.height
    } else {
      y = page.minY + Self.inset + shift
    }
    // Whole points, as the sidebar's frames are: no blurry text mid-move.
    view.frame = NSRect(x: x.rounded(), y: y.rounded(), width: size.width.rounded(), height: size.height.rounded())
  }

  /// A centre note never covers a corner note: when they'd meet, it moves one row in (down at the top, up at the
  /// bottom), on the same spring.
  private func resolve(animated: Bool = true) {
    for (center, sides) in [(NoteSpot.top, [NoteSpot.topLeading, .topTrailing]), (.bottom, [.bottomLeading, .bottomTrailing])] {
      var target: CGFloat = 0
      if let mid = views[center], !mid.leaving {
        let width = mid.targetSize.width
        let left = page.midX - width / 2, right = page.midX + width / 2
        for side in sides {
          guard let corner = views[side], !corner.leaving else { continue }
          let size = corner.targetSize
          let clearance = side == .topTrailing ? topTrailingClearance : 0
          let meets = side.isLeading
            ? page.minX + Self.inset + size.width + Self.gap > left
            : page.maxX - Self.inset - size.width - Self.gap < right
          if meets { target = max(target, size.height + clearance + Self.gap) }
        }
      }
      let spring = shifts[center] ?? Spring(value: 0, response: Spring.response, dampingRatio: Spring.dampingRatio) {
        [weak self] _ in
        guard let self, let view = self.views[center] else { return }
        self.place(view)
      }
      shifts[center] = spring
      guard abs(spring.target - target) > 0.5 || (!animated && abs(spring.value - target) > 0.5) else { continue }
      if target != spring.target && target > 0 { steps["madeWay", default: 0] += 1 }
      if animated, !Self.reduceMotion, let host, let mid = views[center], !mid.isNew {
        spring.animate(to: target, in: host)
      } else {
        spring.jump(to: target)
      }
    }
  }

  func gone(_ view: NoteView) {
    if views[view.spot] === view { views[view.spot] = nil }
    resolve()
    onChange?()
  }

  func step(_ name: String) { steps[name, default: 0] += 1 }
  func notePressed(early: Bool) { if early { tooEarly += 1 } else { pressed += 1 }; onChange?() }
  func changed() { onChange?() }

  // MARK: Notes state

  var state: [String: Any] {
    var spots: [String: Any] = [:]
    for (spot, view) in views where !view.leaving {
      let note = view.note
      spots[spot.rawValue] = [
        "text": note.text, "detail": note.detail ?? NSNull(), "figure": note.figure, "key": note.key ?? NSNull(),
        "icon": note.icon.map { "\($0)" } ?? NSNull(), "actions": note.actions.map(\.label), "asks": note.asks,
        "held": note.lifetime == nil, "truncated": view.truncated, "style": view.style,
        "frame": "\(Int(view.frame.minX)),\(Int(view.frame.minY)),\(Int(view.frame.width)),\(Int(view.frame.height))",
        "target": "\(Int(view.targetSize.width)),\(Int(view.targetSize.height))",
      ]
    }
    return [
      "spots": spots, "style": Self.style, "steps": steps, "pressed": pressed, "tooEarly": tooEarly,
      "shift": ["top": shifts[.top]?.target ?? 0, "bottom": shifts[.bottom]?.target ?? 0],
    ]
  }

  var text: String {
    NoteSpot.allCases.compactMap { spot in views[spot].flatMap { $0.leaving ? nil : $0.note.text } }.joined(separator: " | ")
  }

  // MARK: Notes test commands

  func test(_ argument: String) -> String? {
    let words = argument.split(separator: " ", maxSplits: 2).map(String.init)
    guard words.count >= 2, let spot = NoteSpot(rawValue: words[1]) else { return "usage: note show|ask|press|dismiss|hover|progress <spot> …" }
    let rest = words.count > 2 ? words[2] : ""
    switch words[0] {
    case "show":
      show(Note(rest, icon: .symbol("info.circle"), spot: spot))
    case "ask":
      show(Note(rest, detail: "example.test", icon: .symbol("questionmark.circle"),
                actions: [NoteAction("Don't Allow") {}, NoteAction("Allow") {}], spot: spot, lasts: .held, asks: true))
    case "press":
      guard let view = views[spot], !view.leaving else { return "no note" }
      return view.press(Int(rest) ?? view.note.actions.count) ? nil : "no such button"
    case "dismiss":
      dismiss(spot: spot)
    case "hover":
      views[spot]?.hover(rest == "on")
    case "progress":
      guard let value = Double(rest) else { return "usage: note progress <spot> <0…1>" }
      show(Note("Downloading", detail: "\(Int(value * 100))%", icon: .progress(value), spot: spot, lasts: .held, key: "test.progress"))
    default:
      return "usage: note show|ask|press|dismiss|hover|progress <spot> …"
    }
    return nil
  }
}
