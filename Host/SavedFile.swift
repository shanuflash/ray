import Foundation

/// Sidebar.json and Settings.json: read once at launch, written whole and atomically. A file that won't read is never
/// overwritten: it's kept beside it as `<name>.unreadable-<time>.json` and the last copy that read (`<name>.backup.json`,
/// written at each launch that read it) loads instead.
enum SavedFile {
  /// Reads `url` with `parse`. A missing file is a first run (nil, nothing kept). `writable` is false when an unreadable
  /// file couldn't be moved aside: the caller must not save over it this session.
  static func read<T>(_ url: URL, parse: (Data) -> (value: T, lossy: Bool)?) -> (value: T?, writable: Bool) {
    let files = FileManager.default
    guard files.fileExists(atPath: url.path) else { return (nil, true) }
    let backup = backupURL(of: url)
    if let data = try? Data(contentsOf: url), let read = parse(data) {
      // Something left out (a damaged row, or a kind from a newer version): the whole file stays beside it.
      if read.lossy { try? data.write(to: unreadableURL(of: url), options: .atomic) }
      try? data.write(to: backup, options: .atomic)
      return (read.value, true)
    }
    let aside = unreadableURL(of: url)
    let moved = (try? files.moveItem(at: url, to: aside)) != nil
    NSLog("Ray: %@ couldn't be read; %@", url.lastPathComponent,
          moved ? "kept as \(aside.lastPathComponent)" : "left as it is and not saved over")
    let restored = (try? Data(contentsOf: backup)).flatMap(parse)?.value
    return (restored, moved)
  }

  static func backupURL(of url: URL) -> URL {
    url.deletingPathExtension().appendingPathExtension("backup.json")
  }

  private static func unreadableURL(of url: URL) -> URL {
    let stamp = Int(Date().timeIntervalSince1970)
    return url.deletingPathExtension().appendingPathExtension("unreadable-\(stamp).json")
  }
}

/// A list decoded one element at a time, leaving out elements that don't read (a damaged entry, or a kind a newer
/// version saved), so one bad row never costs the rest. Each one left out is counted in the decoder's `LossyCount`.
struct LossyList<Element: Decodable>: Decodable {
  var items: [Element] = []

  init(from decoder: Decoder) throws {
    var c = try decoder.unkeyedContainer()
    while !c.isAtEnd {
      let index = c.currentIndex
      if let item = try? c.decode(Element.self) {
        items.append(item)
        continue
      }
      (decoder.userInfo[LossyCount.key] as? LossyCount)?.dropped += 1
      // A failed decode doesn't move past the element: skip it explicitly.
      _ = try? c.decode(Skip.self)
      if c.currentIndex == index { break }
    }
  }

  private struct Skip: Decodable { init(from decoder: Decoder) {} }
}

final class LossyCount {
  static let key = CodingUserInfoKey(rawValue: "ray.lossyCount")!
  var dropped = 0
}
