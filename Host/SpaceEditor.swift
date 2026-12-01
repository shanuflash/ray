import AppKit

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

struct SpaceProfileChoice {
  let directory: String?
  let title: String
}
