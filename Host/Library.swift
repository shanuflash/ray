import AppKit

/// The sidebar footer's Library (owner, 2026-11-28: it grows up out of the bottom of the sidebar, fixed in size, not
/// a popup): a sheet as wide as the sidebar's list, a fixed height, rising from just above the footer over the tab list
/// on the sidebar's spring. Its top bar is Downloads | Bookmarks with the tab's own button at the right (the downloads
/// folder, Bookmarks' +); below it the tab's list (`DownloadsListView` in a scroll view, `BookmarksPanelView` in
/// `inSheet`). Switching tabs crossfades the list only: the sheet never changes size.
final class LibrarySheetView: NSView {
  enum Tab: String { case downloads, bookmarks }

  static let bar: CGFloat = 44
  static let radius: CGFloat = 12
  private(set) var tab: Tab = .downloads
  private(set) var content: NSView?
  private let segment = RaySegmentedControl(titles: ["Downloads", "Bookmarks"])
  private let accessory = HoverIconButton.make("folder", label: "Open Downloads Folder", size: 13)
  private let line = NSBox()
  private let body = NSView()
  var onSwitch: ((Tab) -> Void)?
  var onAccessory: ((Tab, NSView) -> Void)?
  /// Switches it has crossfaded (state log).
  private(set) var switches = 0

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.cornerRadius = Self.radius
    layer?.cornerCurve = .continuous
    layer?.borderWidth = 0.5
    shadow = NSShadow()
    layer?.shadowOpacity = 0.08
    layer?.shadowRadius = 10
    layer?.shadowOffset = CGSize(width: 0, height: 4)
    segment.onChoose = { [weak self] index in
      guard let self else { return }
      let chosen: Tab = index == 0 ? .downloads : .bookmarks
      if chosen != self.tab { self.onSwitch?(chosen) }
    }
    segment.setAccessibilityLabel("Library")
    accessory.target = self
    accessory.action = #selector(accessoryPressed)
    line.boxType = .separator
    body.wantsLayer = true
    body.layer?.masksToBounds = true
    [segment, accessory, line, body].forEach(addSubview)
  }

  required init?(coder: NSCoder) { fatalError() }

  override var isFlipped: Bool { true }
  override var wantsUpdateLayer: Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }

  override func updateLayer() {
    layer?.backgroundColor = SurfaceBackdrop.solidFill.cgColor
    layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.1).cgColor
    layer?.shadowColor = NSColor.black.cgColor
  }

  /// The list's area (what a tab's content is sized to).
  var bodySize: NSSize { NSSize(width: bounds.width, height: max(0, bounds.height - Self.bar)) }

  /// Shows a tab's list: the first one at once, another crossfading over the last (120 ms out, 170 ms in).
  func show(_ tab: Tab, content view: NSView) {
    let old = content
    let switching = old != nil && self.tab != tab
    self.tab = tab
    content = view
    segment.selectedIndex = tab == .downloads ? 0 : 1
    let downloads = tab == .downloads
    accessory.image = NSImage(systemSymbolName: downloads ? "folder" : "plus", accessibilityDescription: nil)?
      .withSymbolConfiguration(.init(pointSize: 13, weight: .regular))
    accessory.toolTip = downloads ? "Open Downloads Folder" : "Add"
    accessory.setAccessibilityLabel(accessory.toolTip)
    body.addSubview(view)
    view.frame = NSRect(origin: .zero, size: bodySize)
    guard old !== view else { return }
    if switching, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, let old {
      switches += 1
      view.alphaValue = 0
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.12
        old.animator().alphaValue = 0
      } completionHandler: {
        old.removeFromSuperview()
      }
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.17
        view.animator().alphaValue = 1
      }
    } else {
      if switching { switches += 1 }
      old?.removeFromSuperview()
    }
  }

  @objc private func accessoryPressed() { onAccessory?(tab, accessory) }

  override func layout() {
    super.layout()
    segment.frame = NSRect(x: 10, y: 10, width: bounds.width - 20 - 34, height: 26)
    accessory.frame = NSRect(x: bounds.width - 10 - 28, y: 9, width: 28, height: 28)
    line.frame = NSRect(x: 0, y: Self.bar - 1, width: bounds.width, height: 1)
    body.frame = NSRect(x: 0, y: Self.bar, width: bounds.width, height: bodySize.height)
    content?.frame = NSRect(origin: .zero, size: bodySize)
  }

  /// Rises out of the footer: up 18 pt and in from 96 % on the sidebar's spring, fading in over 140 ms; going, the
  /// reverse in 140 ms. Reduce Motion fades only.
  func animate(in appearing: Bool, done: (() -> Void)? = nil) {
    guard let layer else { done?(); return }
    let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    CATransaction.begin()
    CATransaction.setCompletionBlock { done?() }
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = appearing ? 0 : 1
    fade.toValue = appearing ? 1 : 0
    fade.duration = 0.14
    fade.fillMode = .forwards
    fade.isRemovedOnCompletion = appearing
    layer.add(fade, forKey: "libraryFade")
    if !still {
      let from = CATransform3DTranslate(CATransform3DMakeScale(0.96, 0.96, 1), 0, -18, 0)
      let move: CAAnimation
      if appearing {
        move = Spring.caAnimation(keyPath: "transform", from: NSValue(caTransform3D: from),
                                  to: NSValue(caTransform3D: CATransform3DIdentity))
      } else {
        let basic = CABasicAnimation(keyPath: "transform")
        basic.fromValue = NSValue(caTransform3D: CATransform3DIdentity)
        basic.toValue = NSValue(caTransform3D: from)
        basic.duration = 0.14
        basic.fillMode = .forwards
        basic.isRemovedOnCompletion = false
        move = basic
      }
      layer.add(move, forKey: "libraryMove")
    }
    CATransaction.commit()
  }

  /// For tests: the other tab, as a click on it.
  func choose(_ tab: Tab) {
    guard tab != self.tab else { return }
    onSwitch?(tab)
  }

  var debug: [String: Any] {
    ["tab": tab.rawValue, "frame": NSStringFromRect(frame), "body": NSStringFromSize(bodySize), "switches": switches,
     "accessory": accessory.toolTip ?? ""]
  }
}
