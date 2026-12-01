import AppKit

/// What New Space and Edit Space… change, before it's saved.
struct SpaceDraft: Equatable {
  static let newProfile = "new"
  var name: String
  var icon: String?
  var color: String?
  var accent: String?
  /// nil: the default profile; "new": a new one made on Create; else a profile directory another Space uses.
  var profile: String?
  var mode: String? = nil
  var strength: Double? = nil
}

/// A profile the editor offers: its directory and the Spaces on it.
struct SpaceProfileChoice {
  let directory: String?
  let title: String
}
