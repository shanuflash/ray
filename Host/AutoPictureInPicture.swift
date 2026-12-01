import AppKit

/// Settings › Tabs › Automatic Picture in Picture: Chrome's own automatic picture in picture
/// (`AutoPictureInPictureTabHelper`). Ray tells the engine which pages the user sees (`noteShown(byHost:)` and window
/// sight); this turns it on or off for every profile. With `BrowserInitiatedAutomaticPictureInPicture` (main.swift) any
/// page's one playing video qualifies. Chrome's rules stand: https (or a file), playing with sound, or a call using the
/// camera or microphone.
enum AutoPictureInPicture {
  private static var observation: SettingsObservation?

  static func start() {
    guard observation == nil else { return }
    RayCoreEngine.setAutoPictureInPicture(RaySettings.shared[.autoPictureInPicture])
    observation = RaySettings.shared.observe(.autoPictureInPicture) { on in
      RayCoreEngine.setAutoPictureInPicture(on)
    }
  }
}
