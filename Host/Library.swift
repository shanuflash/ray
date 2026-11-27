import AppKit

/// The sidebar footer's Library (owner's pick A of the footer mock, 2026-11-27; Arc keeps its Library there): one
/// button whose panel is Downloads or Bookmarks, a segmented control on top switching between them. Each tab is the
/// panel it was before (`DownloadsListView`, `BookmarksPanelView`, panels named "downloads" and "bookmarks"); this
/// view puts the control above it and sizes to it.
final class LibraryTabsView: NSView {
  enum Tab: String { case downloads, bookmarks }

  static let bar: CGFloat = 42
  let tab: Tab
  let content: NSView
  private let segment = RaySegmentedControl(titles: ["Downloads", "Bookmarks"])
  var onSwitch: ((Tab) -> Void)?

  init(tab: Tab, content: NSView) {
    self.tab = tab
    self.content = content
    super.init(frame: .zero)
    segment.selectedIndex = tab == .downloads ? 0 : 1
    segment.onChoose = { [weak self] index in
      guard let self else { return }
      let chosen: Tab = index == 0 ? .downloads : .bookmarks
      if chosen != self.tab { self.onSwitch?(chosen) }
    }
    segment.setAccessibilityLabel("Library")
    addSubview(segment)
    addSubview(content)
    fit()
  }

  required init?(coder: NSCoder) { fatalError() }

  override var isFlipped: Bool { true }

  /// Takes the tab's size, plus the control above it.
  func fit() {
    let size = content.frame.size
    setFrameSize(NSSize(width: size.width, height: size.height + Self.bar))
    needsLayout = true
  }

  override func layout() {
    super.layout()
    segment.frame = NSRect(x: 12, y: 12, width: bounds.width - 24, height: 26)
    content.setFrameOrigin(NSPoint(x: 0, y: Self.bar))
  }

  /// For tests: the other tab, as a click on it.
  func choose(_ tab: Tab) {
    guard tab != self.tab else { return }
    segment.selectedIndex = tab == .downloads ? 0 : 1
    onSwitch?(tab)
  }
}
