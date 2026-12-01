import AppKit
import Security

// MARK: Chrome

enum RelayChromeApp {
  /// Google's stable Chrome, signed by Google's team. Beta, Dev and Canary have other identifiers and fail too (JumpCloud's
  /// helper refuses them as well).
  static let requirement = #"identifier "com.google.Chrome" and anchor apple generic and certificate leaf[subject.OU] = "EQHXZ8M8AV""#

  enum Found {
    /// `version` is the bundle's CFBundleShortVersionString, nil when it can't be read.
    case chrome(executable: String, version: String?)
    case missing
    case unsigned
  }

  /// Google Chrome's executable once its signature checks out. Test builds take only `RAY_JUMPCLOUD_RELAY_CHROME` (a
  /// stand-in, never checked) and never fall back to the real Chrome.
  static func locate() -> Found {
    if TestEnvironment.isTestBuild {
      guard let path = TestEnvironment["RAY_JUMPCLOUD_RELAY_CHROME"], !path.isEmpty else { return .missing }
      return .chrome(executable: path, version: TestEnvironment["RAY_JUMPCLOUD_RELAY_CHROME_VERSION"])
    }
    guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") else { return .missing }
    guard isGoogleChrome(app), let executable = Bundle(url: app)?.executableURL?.path else { return .unsigned }
    // Read fresh each time: Bundle caches its Info.plist, and Chrome updates itself in place.
    let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
    return .chrome(executable: executable, version: info?["CFBundleShortVersionString"] as? String)
  }

  /// The app's code signature is valid and meets `requirement`. Resources aren't hashed (Chrome's framework is hundreds
  /// of MB); Chrome's hardened runtime makes macOS refuse any library not signed by Google's team.
  static func isGoogleChrome(_ app: URL) -> Bool {
    var code: SecStaticCode?
    var requirement: SecRequirement?
    guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
          SecRequirementCreateWithString(Self.requirement as CFString, [], &requirement) == errSecSuccess,
          let requirement else { return false }
    return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSDoNotValidateResources), requirement) == errSecSuccess
  }
}

/// What headless Chrome tells sites it is: ordinary Chrome of the same version. Headless Chrome puts "HeadlessChrome" in
/// its user agent (components/embedder_support/user_agent_utils.cc); `--user-agent` replaces that string, and
/// `Emulation.setUserAgentOverride` sets the page's client hints as Chrome builds them for that version.
enum RelayUserAgent {
  /// Chrome's reduced user agent on a Mac (`Chrome/<major>.0.0.0`, macOS frozen at 10_15_7). Nil for a version that doesn't
  /// start with a number.
  static func string(version: String) -> String? {
    guard let major = major(version) else { return nil }
    return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/\(major).0.0.0 Safari/537.36"
  }

  static func major(_ version: String) -> Int? {
    guard let first = version.split(separator: ".").first, let major = Int(first), major > 0 else { return nil }
    return major
  }

  /// Chrome's brand list for `version` (GenerateBrandVersionList: a GREASE brand, Chromium and Google Chrome, in the order
  /// the major version seeds); `full` gives each its full version, as Sec-CH-UA-Full-Version-List does.
  static func brands(version: String, full: Bool) -> [[String: String]] {
    guard let major = major(version) else { return [] }
    let chars = [" ", "(", ":", "-", ".", "/", ")", ";", "=", "?", "_"]
    let grease = ["8", "99", "24"][major % 3]
    let own = full ? version : String(major)
    let list = [
      ["brand": "Not\(chars[major % chars.count])A\(chars[(major + 1) % chars.count])Brand",
       "version": full ? "\(grease).0.0.0" : grease],
      ["brand": "Chromium", "version": own], ["brand": "Google Chrome", "version": own],
    ]
    let orders = [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]
    var shuffled = list
    for (index, place) in orders[major % orders.count].enumerated() { shuffled[place] = list[index] }
    return shuffled
  }

  static func override(version: String) -> [String: Any]? {
    guard let agent = string(version: version) else { return nil }
    let os = ProcessInfo.processInfo.operatingSystemVersion
    let metadata: [String: Any] = [
      "brands": brands(version: version, full: false), "fullVersionList": brands(version: version, full: true),
      "platform": "macOS", "platformVersion": "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
      "architecture": "arm", "bitness": "64", "model": "", "mobile": false, "wow64": false,
    ]
    return ["userAgent": agent, "platform": "MacIntel", "userAgentMetadata": metadata]
  }
}

final class RelayChrome {
  let pid: pid_t
  /// Started with `--headless=new`: no windows, no Dock icon, nothing to bring forward.
  let headless: Bool
  var onEvent: ((String, [String: Any]) -> Void)?
  /// The process is gone (quit, crashed or killed).
  var onGone: (() -> Void)?
  /// Page targets open in it, from `Target.setDiscoverTargets`.
  private(set) var pages: Set<String> = []
  /// The owner has been told it's gone (its pipe closed or it exited).
  private(set) var gone = false
  /// Asked to quit: no new work for it.
  private(set) var closing = false
  /// Reaped.
  private var exited = false

  private let toChrome: FileHandle
  private let fromChrome: FileHandle
  private let writes = DispatchQueue(label: "ray.jumpcloud.pipe")
  private var exitSource: DispatchSourceProcess?
  private var nextID = 1
  private var waiting: [Int: ([String: Any]?, String?) -> Void] = [:]
  private var received: [UInt8] = []

  /// Starts `executable` with `arguments`, Chrome reading fd 3 and writing fd 4. Nil if it can't start.
  static func launch(_ executable: String, arguments: [String], headless: Bool) -> RelayChrome? {
    var toChrome: [Int32] = [-1, -1]
    var fromChrome: [Int32] = [-1, -1]
    guard pipe(&toChrome) == 0 else { return nil }
    guard pipe(&fromChrome) == 0 else {
      Darwin.close(toChrome[0])
      Darwin.close(toChrome[1])
      return nil
    }
    var actions: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&actions)
    defer { posix_spawn_file_actions_destroy(&actions) }
    posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
    posix_spawn_file_actions_addopen(&actions, 1, "/dev/null", O_WRONLY, 0)
    posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
    posix_spawn_file_actions_adddup2(&actions, toChrome[0], 3)
    posix_spawn_file_actions_adddup2(&actions, fromChrome[1], 4)
    var attributes: posix_spawnattr_t?
    posix_spawnattr_init(&attributes)
    defer { posix_spawnattr_destroy(&attributes) }
    posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF))
    var mask = sigset_t()
    sigemptyset(&mask)
    posix_spawnattr_setsigmask(&attributes, &mask)
    var defaults = sigset_t()
    sigemptyset(&defaults)
    for signal in Int32(1)..<32 where signal != SIGKILL && signal != SIGSTOP { sigaddset(&defaults, signal) }
    posix_spawnattr_setsigdefault(&attributes, &defaults)

    let environment = ProcessInfo.processInfo.environment.filter { key, _ in
      !key.hasPrefix("__CF") && key != "CFProcessPath" && !key.hasPrefix("XPC_") && !key.hasPrefix("RAY_")
        && !key.hasPrefix("DYLD_")
    }.map { "\($0.key)=\($0.value)" }
    let argv = ([executable] + arguments).map { strdup($0) } + [nil]
    let envp = environment.map { strdup($0) } + [nil]
    defer {
      argv.forEach { free($0) }
      envp.forEach { free($0) }
    }
    var pid: pid_t = 0
    let status = posix_spawn(&pid, executable, &actions, &attributes, argv, envp)
    Darwin.close(toChrome[0])
    Darwin.close(fromChrome[1])
    guard status == 0 else {
      Darwin.close(toChrome[1])
      Darwin.close(fromChrome[0])
      return nil
    }
    _ = fcntl(toChrome[1], F_SETNOSIGPIPE, 1)
    return RelayChrome(pid: pid, headless: headless, write: toChrome[1], read: fromChrome[0])
  }

  private init(pid: pid_t, headless: Bool, write: Int32, read: Int32) {
    self.pid = pid
    self.headless = headless
    toChrome = FileHandle(fileDescriptor: write, closeOnDealloc: true)
    fromChrome = FileHandle(fileDescriptor: read, closeOnDealloc: true)
    fromChrome.readabilityHandler = { [weak self] handle in
      let data = handle.availableData
      DispatchQueue.main.async { self?.receive(data) }
    }
    let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
    source.setEventHandler { self.reap() }
    source.resume()
    exitSource = source
  }

  /// Sends a command (to a target's flat session when `session` is set); `done` gets its result, or its error (also "Chrome
  /// is gone").
  func send(_ method: String, _ params: [String: Any] = [:], session: String? = nil,
            done: (([String: Any]?, String?) -> Void)? = nil) {
    guard !gone else {
      done?(nil, "Chrome is gone")
      return
    }
    let id = nextID
    nextID += 1
    if let done { waiting[id] = done }
    var message: [String: Any] = ["id": id, "method": method, "params": params]
    if let session { message["sessionId"] = session }
    guard var data = try? JSONSerialization.data(withJSONObject: message) else {
      waiting.removeValue(forKey: id)?(nil, "unserialisable")
      return
    }
    data.append(0)
    let handle = toChrome
    writes.async { try? handle.write(contentsOf: data) }
  }

  private func receive(_ data: Data) {
    guard !data.isEmpty else {
      fromChrome.readabilityHandler = nil
      reap()
      return
    }
    received.append(contentsOf: data)
    while let end = received.firstIndex(of: 0) {
      let message = Data(received[..<end])
      received.withUnsafeMutableBufferPointer { buffer in
        for index in 0...end { buffer[index] = 0 }
      }
      received.removeSubrange(...end)
      handle(message)
    }
  }

  private func handle(_ message: Data) {
    var message = message
    defer { message.resetBytes(in: 0..<message.count) }
    guard let json = (try? JSONSerialization.jsonObject(with: message)) as? [String: Any] else { return }
    if let id = (json["id"] as? NSNumber)?.intValue {
      let error = (json["error"] as? [String: Any])?["message"] as? String
      waiting.removeValue(forKey: id)?(json["result"] as? [String: Any], error ?? (json["result"] == nil ? "no result" : nil))
      return
    }
    guard let method = json["method"] as? String else { return }
    let params = json["params"] as? [String: Any] ?? [:]
    switch method {
    case "Target.targetCreated", "Target.targetInfoChanged":
      if let info = params["targetInfo"] as? [String: Any], info["type"] as? String == "page",
         let id = info["targetId"] as? String { pages.insert(id) }
    case "Target.targetDestroyed":
      if let id = params["targetId"] as? String { pages.remove(id) }
    default: break
    }
    onEvent?(method, params)
  }

  func close(deadline: TimeInterval = 5) {
    guard !gone, !closing else { return }
    closing = true
    send("Browser.close")
    DispatchQueue.main.asyncAfter(deadline: .now() + deadline) { [weak self] in self?.terminate() }
  }

  func terminate() {
    guard !exited else { return }
    closing = true
    kill(pid, SIGTERM)
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
      guard !self.exited else { return }
      kill(self.pid, SIGKILL)
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.reap() }
    }
  }

  private func reap() {
    var status: Int32 = 0
    if !exited, waitpid(pid, &status, WNOHANG) == pid {
      exited = true
      exitSource?.cancel()
      exitSource = nil
    } else if !exited, !closing {
      terminate()
    }
    finish()
  }

  private func finish() {
    guard !gone else { return }
    gone = true
    fromChrome.readabilityHandler = nil
    let pending = waiting
    waiting = [:]
    pending.values.forEach { $0(nil, "Chrome is gone") }
    received.withUnsafeMutableBufferPointer { buffer in
      for index in buffer.indices { buffer[index] = 0 }
    }
    received = []
    onGone?()
  }
}
