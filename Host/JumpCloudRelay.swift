import AppKit
import Security

// JumpCloud Go through Google Chrome (Settings › Passwords, `jumpCloudRelay`, off by default).
// 
// JumpCloud Go's native helper hands its sign-in token only to browsers on its own list, checked by the code signature
// of the process that launched it, so Ray can never get one. Real Google Chrome can. With the setting on, a normal Ray
// tab that lands on JumpCloud's user login page starts Ray's own Chrome instance (its own profile next to Ray's data,
// never the user's Chrome profile), loads the login page there headless (no window, no Dock icon, never activated, so a
// full-screen Ray stays on its Space), waits for the user console, then copies only jumpcloud.com cookies into Ray and
// reloads the tab (or, for an app's sign-in, goes on to the app as the login page would). If headless Chrome hasn't
// signed in within `headlessDeadline`, the relay starts again in a small visible Chrome window (a full-screen Ray only
// gets a note with a button that brings Chrome forward). Chrome is driven over `--remote-debugging-pipe` (fds 3 and 4,
// NUL-separated JSON), never a port, so nothing else on the Mac can reach it. Nothing here reads the Keychain.

// MARK: Host

/// Where a relay runs: a browser window, or a Little Ray panel (whose tab lives in its own hidden engine window).
protocol RelayHost: AnyObject {
  var isPrivate: Bool { get }
  var profile: RayCoreProfile { get }
  var window: NSWindow { get }
  /// Chrome's window must not be brought forward over it: Ray's full-screen window, or a Little Ray over another app.
  var relayCoversSpace: Bool { get }
  func showNote(_ note: Note)
  func bringRelayHostBack()
}

extension BrowserWindowController: RelayHost {
  var relayCoversSpace: Bool { window.styleMask.contains(.fullScreen) }
  func showNote(_ note: Note) { notes.show(note) }
  func bringRelayHostBack() {
    NSApp.activate()
    window.makeKeyAndOrderFront(nil)
  }
}

// MARK: Relay

final class JumpCloudRelay {
  static let shared = JumpCloudRelay()
  static let didChange = Notification.Name("JumpCloudRelay.didChange")
  static let extensionID = "jdoahkhfkeipblhbhppmcbdgapeoaopa"
  static let storeURL = "https://chromewebstore.google.com/detail/\(extensionID)"
  static let windowSize = NSSize(width: 440, height: 620)
  /// A tab that relayed `maxRelays` times within `loopWindow` gets a note on its next login page, not another relay: a
  /// retry relays again, a page that keeps coming back stops.
  static let loopWindow: TimeInterval = 60
  static let maxRelays = 2
  /// How long a remembered app sign-in stays good (Argo CD's own state cookie lasts 5 minutes).
  static let flowLifetime: TimeInterval = 300
  /// How long a JumpCloud login page has to send the tab on by itself before Ray relays: an already signed-in user is sent on
  /// to the console by the page's own script, without a new document. Test builds can change it.
  static let settleDelay: TimeInterval = TestEnvironment["RAY_JUMPCLOUD_RELAY_SETTLE"].flatMap(Double.init) ?? 1.5

  /// Ray's own Chrome profile, next to Settings.json (never the user's Chrome profile).
  let directory = ((dataDirectory as NSString).deletingLastPathComponent as NSString).appendingPathComponent("JumpCloud Relay")

  /// How long the user has to sign in; how long Chrome has to answer at all (twice over when headless Chrome is silent and a
  /// windowed one gets its turn). Test builds can shorten both.
  private let signInDeadline: TimeInterval = TestEnvironment["RAY_JUMPCLOUD_RELAY_DEADLINE"].flatMap(Double.init) ?? 120
  private var answerDeadline: TimeInterval { min(15, signInDeadline / 3) }
  /// How long headless Chrome has to reach the user console before the relay starts again in a visible window (JumpCloud Go
  /// finishes on its own in a second or two when the device passes). Test builds can shorten it.
  static let headlessDeadline: TimeInterval = TestEnvironment["RAY_JUMPCLOUD_RELAY_HEADLESS_DEADLINE"].flatMap(Double.init) ?? 10

  private var chrome: RelayChrome?
  private var relay: Relay?
  private var relays: [Int32: [TimeInterval]] = [:]
  /// The "JumpCloud Go works in Ray" note was shown this launch (with the relay off).
  private var noticeShown = false
  private var notices = 0
  private var continuations = 0
  private var stepUps = 0
  private var backToApp = 0
  private var setupOpen = false
  /// Per tab, the last JumpCloud login address seen while it loaded that carried an app's sign-in (`context` and
  /// `redirectTo`). The login page rewrites its address to a bare `/login` as it starts, which can come before Ray hears of
  /// the commit, so the committed address alone may have lost the sign-in the relay has to go on to.
  private var pendingFlows: [Int32: (url: String, at: TimeInterval)] = [:]
  /// Per tab, where the last sign-in for an app went on to (`ssoRedirectUrl` + `redirectTo`). The app's policy may answer that
  /// with a step-up, whose own address carries nothing, and the page the step-up came from has by then rewritten itself to a
  /// bare `/login`: the step-up's relay goes on to the same place again.
  private var lastContinued: [Int32: (url: String, at: TimeInterval)] = [:]
  /// Per tab, the last page outside JumpCloud that committed: for Argo CD it is Dex's auto-posting SAML page, which Chrome
  /// replaces in the history with JumpCloud's page, so going back skips it for Argo's own login page, where nothing signs in
  /// until the user clicks again. Loading it restarts the app's sign-in.
  private var appPages: [Int32: (url: String, at: TimeInterval)] = [:]
  private var terminating: NSObjectProtocol?

  // For the state log.
  private(set) var launches = 0
  private(set) var lastResult = "none"
  private(set) var cookiesImported = 0
  private(set) var flowReports = 0
  private var lastArguments: [String] = []
  /// Times Ray asked macOS to bring Chrome forward (never for headless Chrome, never for a full-screen Ray by itself).
  private(set) var activations = 0
  private(set) var fallbacks = 0
  private(set) var lastMode = "none"
  /// Test builds: treat Ray's window as full screen, as a hidden instance can't be.
  var simulatesFullScreen = false

  private final class Relay {
    let match: JumpCloudLogin.Match
    /// The login page's address as it committed: signed out, its script may rewrite it and drop the app's `context` and
    /// `redirectTo` before the relay ends.
    let pageURL: String
    weak var tab: RayCoreTab?
    weak var controller: RelayHost?
    var targetID: String?
    var deadline: DispatchWorkItem?
    var importing = false
    /// The relay runs in headless Chrome (until it falls back to a window).
    var headless = false
    /// Between closing headless Chrome and the visible one answering: its going isn't a failure.
    var switching = false
    var headlessDeadline: DispatchWorkItem?
    /// Chrome was brought forward for it, so Ray comes back to the front when it ends.
    var activated = false

    init(match: JumpCloudLogin.Match, pageURL: String, tab: RayCoreTab, controller: RelayHost) {
      self.match = match
      self.pageURL = pageURL
      self.tab = tab
      self.controller = controller
    }
  }

  private init() {
    terminating = NotificationCenter.default.addObserver(
      forName: NSApplication.willTerminateNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.chrome?.terminate() }
  }

  var isSetUp: Bool {
    let path = (directory as NSString).appendingPathComponent("Default/Extensions/\(Self.extensionID)")
    return !((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []).isEmpty
  }

  var status: (text: String, canSetUp: Bool) {
    switch RelayChromeApp.locate() {
    case .missing: return ("Needs Google Chrome, which isn't installed.", false)
    case .unsigned: return ("The Google Chrome on this Mac isn't signed by Google, so Stingray won't open it.", false)
    case .chrome:
      if isSetUp { return ("JumpCloud Go is installed in Stingray's own Chrome profile.", true) }
      return ("Once: install JumpCloud Go in Stingray's own Chrome profile (not your usual Chrome).", true)
    }
  }

  // MARK: Trigger

  /// The page script's report of the address a JumpCloud login page started with, before its own script rewrote it. Trusted
  /// only for what `continuation` accepts: the engine's verified origin, and an address on that same host.
  func flowReported(_ tab: RayCoreTab, json: String, origin: String) {
    guard RaySettings.shared[.jumpCloudRelay], json.utf8.count < 8192,
          let host = URLComponents(string: origin)?.host?.lowercased(), let console = JumpCloudLogin.hosts[host],
          let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
          let href = object["href"] as? String, RayCoreTab.origin(forURL: href) == origin,
          JumpCloudLogin.continuation(of: href, consoleHost: console) != nil else { return }
    let now = ProcessInfo.processInfo.systemUptime
    pendingFlows = pendingFlows.filter { now - $0.value.at < Self.flowLifetime }
    pendingFlows[tab.tabId] = (href, now)
    flowReports += 1
  }

  func documentCommitted(_ tab: RayCoreTab, in controller: RelayHost) {
    if RaySettings.shared[.jumpCloudRelay], !controller.isPrivate, let parts = URLComponents(string: tab.url),
       ["http", "https"].contains(parts.scheme?.lowercased() ?? ""), let host = parts.host, !JumpCloudLogin.isJumpCloudDomain(host) {
      let now = ProcessInfo.processInfo.systemUptime
      appPages = appPages.filter { now - $0.value.at < Self.flowLifetime }
      appPages[tab.tabId] = (tab.url, now)
    }
    guard !controller.isPrivate, tab.profile?.offTheRecord != true,
          RaySettings.shared[.jumpCloudRelay] || !noticeShown,
          let match = JumpCloudLogin.match(committedOrigin: tab.committedOrigin, url: tab.url) else { return }
    let pageURL = tab.url
    // Give the page a moment: signed in already, JumpCloud's script moves the tab on to the console by itself. Signed out,
    // the page may still rewrite its own address (a step, a query), so only reaching the console counts.
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleDelay) { [weak self, weak tab, weak controller] in
      guard let self, let tab, let controller, !tab.closed, tab.committedOrigin == match.origin else { return }
      // Signed in already, the login page sends the tab to the console, not on to the app the sign-in was for: go on to it.
      if JumpCloudLogin.reachedConsole(tab.url) {
        return self.continueSignedIn(match, pageURL: pageURL, tab: tab)
      }
      guard RaySettings.shared[.jumpCloudRelay] else { return self.showNotice(in: controller) }
      // Signed in, the page may have moved on to a step-up by itself: relay that, not a sign-in.
      let now = JumpCloudLogin.match(committedOrigin: tab.committedOrigin, url: tab.url)
      self.trigger(now?.stepUp == true ? now! : match, pageURL: pageURL, tab: tab, controller: controller)
    }
  }

  /// A login page for an app (`context` and `redirectTo`, as it committed or as the page script reported it before the page
  /// rewrote it) that went on to the console by itself: send the tab on to the app's sign-in instead. Once per address within
  /// `loopWindow`, so a sign-in JumpCloud keeps sending back here stops.
  private func continueSignedIn(_ match: JumpCloudLogin.Match, pageURL: String, tab: RayCoreTab) {
    guard RaySettings.shared[.jumpCloudRelay] else { return }
    let now = ProcessInfo.processInfo.systemUptime
    let flow = pendingFlows[tab.tabId].flatMap { now - $0.at < Self.flowLifetime ? $0.url : nil }
    guard let next = JumpCloudLogin.continuation(of: pageURL, consoleHost: match.consoleHost)
      ?? flow.flatMap({ JumpCloudLogin.continuation(of: $0, consoleHost: match.consoleHost) }) else { return }
    pendingFlows[tab.tabId] = nil
    if let last = lastContinued[tab.tabId], last.url == next, now - last.at < Self.loopWindow { return }
    lastContinued[tab.tabId] = (next, now)
    continuations += 1
    tab.loadURL(next, userInitiated: true)
  }

  /// The relay is off and the user is about to sign in to JumpCloud: say once per launch that Ray can do JumpCloud Go, with
  /// a button to the setting.
  private func showNotice(in controller: RelayHost) {
    guard !noticeShown else { return }
    noticeShown = true
    notices += 1
    controller.showNote(Note("JumpCloud Go works in Stingray: turn it on in Settings", icon: .symbol("key.fill"),
                               actions: [NoteAction("Settings") { [weak self] in self?.openSetting() }],
                               spot: .top, lasts: .seconds(8), key: Self.noteKey))
    changed()
  }

  func openSetting() {
    let key = AnySettingKey.jumpCloudRelay
    SettingsWindowController.shared.reveal(SettingsTarget(
      kind: .setting, pane: .passwords, anchor: key.id, title: key.ui.title, caption: "Passwords › Signing in",
      detail: key.ui.detail, keywords: key.ui.keywords, group: SettingGroup.signIn.title ?? ""))
  }

  private func trigger(_ match: JumpCloudLogin.Match, pageURL: String, tab: RayCoreTab, controller: RelayHost) {
    if let relay {
      if relay.tab === tab { return }
      return finish("busy", note: "JumpCloud sign-in is already open in Chrome", in: controller)
    }
    let now = ProcessInfo.processInfo.systemUptime
    let times = (relays[tab.tabId] ?? []).filter { now - $0 < Self.loopWindow }
    relays[tab.tabId] = times
    if times.count >= Self.maxRelays {
      return finish("loopGuard", note: "Still not signed in to JumpCloud. Try again in a moment", in: controller)
    }
    start(match, pageURL: pageURL, tab: tab, controller: controller)
  }

  private func start(_ match: JumpCloudLogin.Match, pageURL: String, tab: RayCoreTab, controller: RelayHost) {
    guard isSetUp else {
      return finish("notSetUp", note: "Set up JumpCloud Go in Chrome first", in: controller,
                    action: NoteAction("Set Up") { [weak self] in self?.setUp() })
    }
    relays[tab.tabId, default: []].append(ProcessInfo.processInfo.systemUptime)
    let relay = Relay(match: match, pageURL: pageURL, tab: tab, controller: controller)
    if match.stepUp { stepUps += 1 }
    self.relay = relay
    // Headless Chrome shows nothing: say it's happening until the relay ends (its result replaces this note).
    controller.showNote(Note("Signing in with JumpCloud Go…", icon: .spinner, spot: .top, lasts: .held, key: Self.noteKey))
    let deadline = DispatchWorkItem { [weak self, weak relay] in
      guard let self, let relay, self.relay === relay, !relay.importing else { return }
      self.fail(relay, "timedOut", note: "JumpCloud sign-in didn't finish")
    }
    relay.deadline = deadline
    DispatchQueue.main.asyncAfter(deadline: .now() + signInDeadline, execute: deadline)
    changed()
    // Headless unless Ray's Chrome is already open with windows (Set Up…): then the relay's window joins it.
    open(relay, headless: !(chrome.map { !$0.gone && !$0.closing && !$0.headless } ?? false))
  }

  /// Opens the console's login page for `relay` in headless Chrome (falling back to a window if it doesn't sign in in time)
  /// or in a visible window.
  private func open(_ relay: Relay, headless: Bool) {
    relay.headless = headless
    withChrome(headless: headless, wanted: { [weak self, weak relay] in relay != nil && self?.relay === relay },
               failing: { [weak self, weak relay] result, note in
      guard let self, let relay, self.relay === relay else { return }
      // A headless Chrome that never answered may be one a policy keeps from running headless: try a window.
      if relay.headless, result == "noAnswer" { return self.fallBack(relay) }
      self.fail(relay, result, note: note)
    }) { [weak self, weak relay] chrome in
      guard let self, let relay, self.relay === relay else { return }
      relay.switching = false
      relay.headless = chrome.headless
      self.lastMode = chrome.headless ? "headless" : "window"
      self.changed()
      guard chrome.headless else { return self.openWindow(relay, in: chrome) }
      let fallback = DispatchWorkItem { [weak self, weak relay] in
        guard let self, let relay else { return }
        self.fallBack(relay)
      }
      relay.headlessDeadline = fallback
      DispatchQueue.main.asyncAfter(deadline: .now() + Self.headlessDeadline, execute: fallback)
      self.openHeadless(relay, in: chrome)
    }
  }

  /// A page with no window: blank first, so the user agent override is in place before JumpCloud's first request.
  private func openHeadless(_ relay: Relay, in chrome: RelayChrome) {
    chrome.send("Target.createTarget", ["url": "about:blank"]) { [weak self, weak relay] result, _ in
      guard let self, let relay, self.relay === relay, relay.headless else { return }
      guard let target = result?["targetId"] as? String else { return self.fallBack(relay) }
      relay.targetID = target
      self.changed()
      chrome.send("Target.attachToTarget", ["targetId": target, "flatten": true]) { [weak self, weak relay] result, _ in
        guard let self, let relay, self.relay === relay, relay.headless, relay.targetID == target else { return }
        guard let session = result?["sessionId"] as? String else { return self.fallBack(relay) }
        let url = relay.match.relayURL
        let navigate = { [weak self, weak relay] in
          chrome.send("Page.navigate", ["url": url], session: session) { _, error in
            guard let self, let relay, self.relay === relay, relay.headless, error != nil else { return }
            self.fallBack(relay)
          }
        }
        // Without the override the page still gets `--user-agent`; only its client hints would name headless Chrome.
        guard let version = self.chromeVersion, let override = RelayUserAgent.override(version: version) else {
          return navigate()
        }
        chrome.send("Emulation.setUserAgentOverride", override, session: session) { _, _ in navigate() }
      }
    }
  }

  /// Today's small window over Ray's. Brought forward unless Ray is in full screen, where macOS would leave Ray's Space for
  /// it: a note's button does that when the user wants it.
  private func openWindow(_ relay: Relay, in chrome: RelayChrome) {
    guard let controller = relay.controller else { return fail(relay, "cancelled", note: "JumpCloud sign-in didn't finish") }
    var params: [String: Any] = ["url": relay.match.relayURL, "newWindow": true]
    let bounds = bounds(over: controller.window)
    for (key, value) in bounds { params[key] = value }
    chrome.send("Target.createTarget", params) { [weak self, weak relay] result, _ in
      guard let self, let relay, self.relay === relay else { return }
      guard let target = result?["targetId"] as? String else {
        return self.fail(relay, "chromeQuit", note: "JumpCloud sign-in didn't finish")
      }
      relay.targetID = target
      self.place(target, bounds: bounds, in: chrome)
      if self.isFullScreen(relay.controller) {
        relay.controller?.showNote(Note(
          "Finish signing in to JumpCloud in Chrome", icon: .symbol("arrow.up.forward.app"),
          actions: [NoteAction("Show Chrome") { [weak self] in self?.showChrome() }], spot: .top, lasts: .seconds(8),
          key: Self.noteKey))
      } else {
        relay.activated = true
        self.bringForward(chrome)
      }
      self.changed()
    }
  }

  /// Headless Chrome didn't sign in (in time, or at all): close it and start again in a visible window, on the same profile
  /// once the headless one has quit.
  private func fallBack(_ relay: Relay) {
    guard self.relay === relay, relay.headless, !relay.importing, !relay.switching else { return }
    relay.headlessDeadline?.cancel()
    relay.headless = false
    relay.switching = true
    relay.targetID = nil
    fallbacks += 1
    NSLog("[ray] JumpCloud relay: headless didn't finish, opening a window")
    if let chrome, !chrome.gone, chrome.headless { chrome.close() }
    changed()
    open(relay, headless: false)
  }

  func showChrome() {
    guard let relay, !relay.headless, let chrome, !chrome.gone else { return }
    relay.activated = true
    bringForward(chrome)
  }

  private func isFullScreen(_ controller: RelayHost?) -> Bool {
    guard let controller else { return false }
    return controller.relayCoversSpace || (TestEnvironment.isTestBuild && simulatesFullScreen)
  }

  // MARK: Chrome session

  private var chromeVersion: String?

  /// The running Chrome, or a new one once it has answered; `failing` on no Chrome, a bad signature or no answer. `headless`
  /// asks for a new Chrome without windows; a running Chrome with windows serves either. Headless Chrome can't show the
  /// setup page: it's closed first unless a relay is using it.
  private func withChrome(headless: Bool, wanted: @escaping () -> Bool = { true }, tries: Int = 0,
                          failing: @escaping (String, String) -> Void, _ ready: @escaping (RelayChrome) -> Void) {
    // Whoever asked has gone (the relay ended while this waited for the last Chrome to quit).
    guard wanted() else { return }
    if let chrome, !chrome.gone {
      if !chrome.closing, chrome.headless, !headless {
        guard relay == nil else { return failing("busy", "JumpCloud sign-in is already open in Chrome") }
        chrome.close()
      }
      guard chrome.closing else { return ready(chrome) }
      // The last relay's Chrome is still quitting: a second Chrome on the same profile would hand over to it.
      guard tries < 40 else { return failing("busy", "JumpCloud sign-in is already open in Chrome") }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
        self?.withChrome(headless: headless, wanted: wanted, tries: tries + 1, failing: failing, ready)
      }
      return
    }
    let executable: String
    let version: String?
    switch RelayChromeApp.locate() {
    case .missing: return failing("noChrome", "JumpCloud Go needs Google Chrome")
    case .unsigned: return failing("badSignature", "Google Chrome's signature didn't check out")
    case .chrome(let path, let found):
      executable = path
      version = found
    }
    do {
      try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
      // Only this user: cookies of a signed-in JumpCloud session live here.
      try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory)
    } catch {
      return failing("noChrome", "Couldn't make Chrome's profile for JumpCloud Go")
    }
    var arguments = [
      "--user-data-dir=\(directory)", "--remote-debugging-pipe", "--no-first-run", "--no-default-browser-check",
      "--no-startup-window",
    ]
    // Headless only with a user agent to give it (it would otherwise call itself HeadlessChrome); without a version, the
    // relay uses a window. Chrome's new headless mode is the full browser on the profile, extensions included.
    let agent = version.flatMap(RelayUserAgent.string(version:))
    let startsHeadless = headless && agent != nil
    if startsHeadless, let agent { arguments += ["--headless=new", "--user-agent=\(agent)"] }
    guard let chrome = RelayChrome.launch(executable, arguments: arguments, headless: startsHeadless) else {
      return failing("noChrome", "Google Chrome didn't start")
    }
    chromeVersion = version
    launches += 1
    lastArguments = arguments
    self.chrome = chrome
    chrome.onEvent = { [weak self, weak chrome] method, params in
      guard let self, let chrome, self.chrome === chrome else { return }
      self.event(method, params, from: chrome)
    }
    chrome.onGone = { [weak self, weak chrome] in
      guard let self, let chrome, self.chrome === chrome else { return }
      self.chromeGone()
    }
    changed()
    // Chrome answers once its pipe handler runs; a policy that forbids remote debugging (RemoteDebuggingAllowed) leaves it
    // silent.
    var answered = false
    DispatchQueue.main.asyncAfter(deadline: .now() + answerDeadline) { [weak self, weak chrome] in
      guard let self, let chrome, !answered, self.chrome === chrome else { return }
      // Given up on: its pending setDiscoverTargets ends with "Chrome is gone" when it quits, which isn't news.
      answered = true
      // Kept as `chrome` while it quits, so the next one waits for it (one Chrome per profile).
      chrome.onGone = nil
      chrome.onEvent = nil
      chrome.terminate()
      self.setupOpen = false
      failing("noAnswer", "Chrome didn't answer Stingray. A policy may block it")
      self.changed()
    }
    chrome.send("Target.setDiscoverTargets", ["discover": true]) { [weak chrome] _, error in
      guard let chrome, !answered else { return }
      answered = true
      if error == nil { ready(chrome) } else { failing("noAnswer", "Chrome didn't answer Stingray. A policy may block it") }
    }
  }

  private func event(_ method: String, _ params: [String: Any], from chrome: RelayChrome) {
    switch method {
    case "Target.targetInfoChanged":
      guard let relay, !relay.importing, let info = params["targetInfo"] as? [String: Any],
            let target = info["targetId"] as? String, target == relay.targetID, let url = info["url"] as? String,
            JumpCloudLogin.isSignedIn(url, consoleHost: relay.match.consoleHost) else { return }
      signedIn(relay, in: chrome)
    case "Target.targetDestroyed":
      let target = params["targetId"] as? String
      if let relay, !relay.importing, target != nil, target == relay.targetID {
        // Headless, nobody could have closed it: Chrome lost the page. A window is worth a try.
        if relay.headless { return fallBack(relay) }
        relay.targetID = nil
        return fail(relay, "cancelled", note: "JumpCloud sign-in didn't finish")
      }
      // Nothing of Ray's left open in it (the setup window closed): Chrome quits.
      if relay == nil, chrome.pages.isEmpty { chrome.close() }
    default: break
    }
  }

  private func chromeGone() {
    chrome = nil
    setupOpen = false
    // Headless Chrome quitting by itself (a policy against headless mode, a crash) gets the window instead; the one a
    // fallback closed was meant to go.
    if let relay, !relay.importing, !relay.switching {
      if relay.headless { fallBack(relay) } else { fail(relay, "chromeQuit", note: "JumpCloud sign-in didn't finish") }
    }
    changed()
  }

  private func retire(_ target: String?) {
    guard let chrome else { return }
    let others = chrome.pages.subtracting(target.map { [$0] } ?? [])
    if others.isEmpty || !setupOpen {
      chrome.close()
    } else if let target {
      chrome.send("Target.closeTarget", ["targetId": target])
    }
  }

  // MARK: Signed in

  private func signedIn(_ relay: Relay, in chrome: RelayChrome) {
    relay.importing = true
    relay.deadline?.cancel()
    relay.headlessDeadline?.cancel()
    changed()
    chrome.send("Storage.getCookies") { [weak self] result, error in
      guard let self else { return }
      let cookies = (result?["cookies"] as? [[String: Any]] ?? []).compactMap(JumpCloudLogin.cookie(from:))
      self.retire(relay.targetID)
      self.bringRayBack(relay)
      guard error == nil, !cookies.isEmpty else {
        return self.fail(relay, "noCookies", note: "Chrome had no JumpCloud sign-in to share")
      }
      self.copy(cookies, for: relay)
    }
  }

  /// Replaces Ray's JumpCloud cookies with Chrome's: `ac_cookies_import` keeps a cookie Ray already has, so a stale session
  /// would win; `ac_site_data_clear` first empties jumpcloud.com in Ray (its cookies and site storage).
  private func copy(_ cookies: [Cookie], for relay: Relay) {
    // The relayed tab's own profile (a Space on another one keeps its sign-in there), else the window's.
    guard let profile = relay.tab?.profile ?? relay.controller?.profile ?? RayCoreEngine.shared?.defaultProfile, !profile.offTheRecord else {
      cookies.forEach { $0.value.wipe() }
      return fail(relay, "importFailed", note: "Couldn't bring the JumpCloud sign-in into Stingray")
    }
    let batch = CookieWire.batches(Array(cookies.prefix(ImportRun.cookieBatch)), size: ImportRun.cookieBatch).batches
    cookies.forEach { $0.value.wipe() }
    EngineCalls.call("ac_site_data_clear", profile: profile, args: ["origin": relay.match.origin]) { [weak self] _ in
      guard let self else { return }
      guard let json = batch.first else { return self.fail(relay, "importFailed", note: "Couldn't bring the JumpCloud sign-in into Stingray") }
      EngineCalls.callWithSecret("ac_cookies_import", profile: profile, json: json) { [weak self] reply in
        batch.forEach { $0.wipe() }
        guard let self else { return }
        let imported = (reply?["imported"] as? NSNumber)?.intValue ?? 0
        guard reply?["error"] == nil, imported > 0 else {
          return self.fail(relay, "importFailed", note: "Couldn't bring the JumpCloud sign-in into Stingray")
        }
        self.cookiesImported = imported
        self.done(relay)
      }
    }
  }

  private func done(_ relay: Relay) {
    self.relay = nil
    if let tab = relay.tab, !tab.closed, tab.committedOrigin == relay.match.origin,
       JumpCloudLogin.match(committedOrigin: tab.committedOrigin, url: tab.url) != nil {
      let console = relay.match.consoleHost
      let remembered = pendingFlows.removeValue(forKey: tab.tabId)?.url
      var after = (JumpCloudLogin.continuation(of: relay.pageURL, consoleHost: console)
        ?? JumpCloudLogin.continuation(of: tab.url, consoleHost: console)
        ?? remembered.flatMap { JumpCloudLogin.continuation(of: $0, consoleHost: console) }).map(JumpCloudLogin.AfterStepUp.go) ?? .stay
      if after == .stay, relay.match.stepUp { after = JumpCloudLogin.afterStepUp(tab.navigationEntries, consoleHost: console) }
      // A step-up with no pending sign-in in the history (the login page it came from rewrote itself) and not the app's own
      // page to go back to blindly: the app sign-in the last relay went on to.
      let now = ProcessInfo.processInfo.systemUptime
      if relay.match.stepUp, case .go = after {} else if relay.match.stepUp, let last = lastContinued[tab.tabId],
                                                         now - last.at < Self.flowLifetime {
        after = .go(last.url)
      }
      lastContinued[tab.tabId] = nil
      // No pending sign-in to go on to: restart the app's own, from the page that sent the tab to JumpCloud, rather than
      // back to a login page of the app's that waits for a click.
      if relay.match.stepUp, case .go = after {} else if relay.match.stepUp, let app = appPages[tab.tabId],
                                                         now - app.at < Self.flowLifetime {
        after = .go(app.url)
      }
      switch after {
      case .go(let next):
        continuations += 1
        if !relay.match.stepUp { lastContinued[tab.tabId] = (next, now) }
        tab.loadURL(next, userInitiated: true)
      case .back(let offset):
        backToApp += 1
        tab.userGoToOffset(offset)
      case .stay:
        tab.userReload()
      }
    }
    finish("signedIn", note: "Signed in with JumpCloud Go", icon: .done, lasts: .seconds(4), in: relay.controller)
  }

  private func fail(_ relay: Relay, _ result: String, note: String) {
    guard self.relay === relay else { return }
    self.relay = nil
    relay.deadline?.cancel()
    relay.headlessDeadline?.cancel()
    if !relay.importing { retire(relay.targetID) }
    bringRayBack(relay)
    finish(result, note: note, in: relay.controller)
  }

  /// Its notes share one key at the top centre: each replaces the last ("Signing in…" becomes its result).
  static let noteKey = "jumpcloud"

  private func finish(_ result: String, note: String, icon: NoteIcon = .warning, lasts: NoteLasting = .auto,
                      in controller: RelayHost?, action: NoteAction? = nil) {
    lastResult = result
    // Never logs addresses or cookies, in any build.
    NSLog("[ray] JumpCloud relay: %@", result)
    let host: RelayHost? = controller ?? AppController.shared.current
    host?.showNote(Note(
      note, icon: icon, actions: action.map { [$0] } ?? [], spot: .top, lasts: lasts, key: Self.noteKey))
    changed()
  }

  // MARK: Set up

  /// Settings' Set Up…: Ray's Chrome on JumpCloud Go's Web Store page, at Chrome's own size, until the user closes it.
  func setUp() {
    withChrome(headless: false, failing: { [weak self] result, note in
      self?.finish(result, note: note, in: nil)
    }) { [weak self] chrome in
      guard let self else { return }
      self.setupOpen = true
      chrome.send("Target.createTarget", ["url": Self.storeURL, "newWindow": true]) { [weak self] _, _ in
        self?.bringForward(chrome)
        self?.lastResult = "setup"
        self?.changed()
      }
    }
  }

  // MARK: Windows

  /// The relay window's frame, centred over Ray's window, in Chrome's screen coordinates (points from the top left of the
  /// main screen).
  private func bounds(over window: NSWindow) -> [String: Int] {
    let size = Self.windowSize
    var origin = NSPoint(x: window.frame.midX - size.width / 2, y: window.frame.midY - size.height / 2)
    if let visible = window.screen?.visibleFrame {
      origin.x = min(max(origin.x, visible.minX), max(visible.minX, visible.maxX - size.width))
      origin.y = min(max(origin.y, visible.minY), max(visible.minY, visible.maxY - size.height))
    }
    let top = (NSScreen.screens.first?.frame.maxY ?? window.frame.maxY) - origin.y - size.height
    return ["left": Int(origin.x.rounded()), "top": Int(top.rounded()), "width": Int(size.width), "height": Int(size.height)]
  }

  private func place(_ target: String, bounds: [String: Int], in chrome: RelayChrome) {
    chrome.send("Browser.getWindowForTarget", ["targetId": target]) { result, _ in
      guard let window = result?["windowId"] else { return }
      chrome.send("Browser.setWindowBounds", ["windowId": window, "bounds": bounds])
    }
  }

  /// Chrome's window in front (never headless Chrome, which has none; never from a background test instance, though it's
  /// counted there).
  private func bringForward(_ chrome: RelayChrome) {
    guard !chrome.headless else { return }
    activations += 1
    guard !launchedInBackground, let app = NSRunningApplication(processIdentifier: chrome.pid) else { return }
    NSApp.yieldActivation(to: app)
    app.activate(from: .current, options: [])
  }

  /// Ray back in front after a relay that brought Chrome forward; one that never left Ray takes no focus.
  private func bringRayBack(_ relay: Relay) {
    guard relay.activated, !launchedInBackground, let controller = relay.controller else { return }
    controller.bringRelayHostBack()
  }

  private func changed() {
    NotificationCenter.default.post(name: Self.didChange, object: self)
  }

  // MARK: State log

  var debug: [String: Any] {
    let state: String
    if let relay { state = relay.importing ? "importing" : (relay.targetID == nil ? "launching" : "signingIn") } else {
      state = setupOpen ? "setup" : "idle"
    }
    let permissions = (try? FileManager.default.attributesOfItem(atPath: directory))?[.posixPermissions] as? NSNumber
    return [
      "state": state, "launches": launches, "lastResult": lastResult, "cookiesImported": cookiesImported,
      "notices": notices, "flowReports": flowReports,
      "continuations": continuations,
      "stepUps": stepUps,
      "backToApp": backToApp,
      "chromeRunning": chrome.map { !$0.gone } ?? false, "pid": chrome.map { Int($0.pid) } ?? NSNull(),
      "arguments": lastArguments, "directory": directory,
      "directoryMode": permissions.map { String($0.intValue, radix: 8) } ?? NSNull(),
      "status": status.text, "activations": activations, "fallbacks": fallbacks,
      "mode": relay.map { $0.headless ? "headless" : "window" } ?? "none", "lastMode": lastMode,
    ]
  }
}
