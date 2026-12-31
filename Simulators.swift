import Cocoa

let androidSDK = NSHomeDirectory() + "/Library/Android/sdk"

extension Group {
  // Anchor the timer to a single running device. Never target a shared service.
  var singleMachine: ProcessRow? {
    let roots = rows.filter { row in
      if id == "sim" {
        return row.path.contains("/CoreSimulator/")
          && row.path.hasSuffix("/SpringBoard.app/SpringBoard")
      }
      return id == "android" && row.path.hasPrefix(androidSDK + "/emulator/qemu/")
        && row.name.hasPrefix("qemu-system-")
    }
    guard roots.count == 1, let root = roots.first, root.mine, root.born != 0 else { return nil }
    return root
  }
}
func simulatorOwner(_ a: NSRunningApplication) -> String? {
  let path = a.executableURL?.path ?? ""
  if a.bundleIdentifier == "com.apple.iphonesimulator" || path.contains("/Simulator.app/")
    || path.contains("/CoreSimulator/")
  {
    return "sim"
  }
  if a.bundleIdentifier?.hasPrefix("com.google.android.studio") == true
    || path.hasPrefix(androidSDK + "/emulator/") || path.contains("/Android Studio.app/")
    || path.contains("/Android Emulator.app/")
  {
    return "android"
  }
  return nil
}
func simulatorActive(_ id: String) -> Bool {
  guard let app = NSWorkspace.shared.frontmostApplication else { return true }
  return simulatorOwner(app) == id
}

struct Machine: Equatable {
  let platform: String, serial: String
  static func identify(_ platform: String, _ output: String) -> Machine? {
    if platform == "sim" {
      struct Device: Decodable { let state: String, udid: String }
      struct Listing: Decodable { let devices: [String: [Device]] }
      guard let listing = try? JSONDecoder().decode(Listing.self, from: Data(output.utf8)) else {
        return nil
      }
      let running = listing.devices.filter {
        $0.key.hasPrefix("com.apple.CoreSimulator.SimRuntime.iOS-")
      }.flatMap { $0.value }
      guard running.count == 1, let d = running.first, d.state == "Booted",
        UUID(uuidString: d.udid) != nil
      else { return nil }
      return Machine(platform: platform, serial: d.udid)
    }
    guard platform == "android" else { return nil }
    let lines = output.split(whereSeparator: { $0.isNewline })
    guard lines.first == "List of devices attached" else { return nil }
    let virtual = lines.dropFirst().filter { $0.hasPrefix("emulator-") }
    guard virtual.count == 1, let line = virtual.first else { return nil }
    let fields = line.split(whereSeparator: { $0.isWhitespace })
    guard fields.count == 2, fields[1] == "device", let port = UInt16(fields[0].dropFirst(9)),
      port >= 5554, port % 2 == 0, fields[0] == "emulator-\(port)"
    else { return nil }
    return Machine(platform: platform, serial: String(fields[0]))
  }

  var shutdownArguments: [String] {
    platform == "sim" ? ["simctl", "shutdown", serial] : ["-s", serial, "emu", "kill"]
  }
  static func run(_ platform: String, _ args: [String]) -> String? {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(
      fileURLWithPath: platform == "sim" ? "/usr/bin/xcrun" : androidSDK + "/platform-tools/adb")
    process.arguments = args
    process.environment = ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin"]
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { return nil }
    DispatchQueue.global().asyncAfter(deadline: .now() + 8) {
      if process.isRunning { process.terminate() }
    }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return process.terminationStatus == 0 ? String(data: data, encoding: .utf8) : nil
  }
  static func list(_ platform: String) -> String? {
    run(platform, platform == "sim" ? ["simctl", "list", "devices", "booted", "-j"] : ["devices"])
  }
}

extension Monitor {
  func simulatorActivated(_ app: NSRunningApplication) {
    if let id = simulatorOwner(app), rules[id] != nil { reset(id) }
  }
  func manualShutdown(_ group: Group, completion: @escaping (String) -> Void) {
    guard !preview, !smoke, let root = group.singleMachine else {
      completion("无法确认唯一运行的模拟设备")
      return
    }
    shutdownMachine(group, root: root, completion: completion)
  }

  func shutdownMachine(
    _ group: Group, root: ProcessRow, automatic: (rule: Rule, byIdle: Bool)? = nil,
    completion: @escaping (String) -> Void = { _ in }
  ) {
    let id = group.id
    guard forcing.insert(id).inserted else {
      completion("正在处理该设备")
      return
    }
    let revision = simulatorRevision
    let prefix = (automatic.map { $0.byIdle ? "后台超时 " : "危急 " } ?? "") + group.name + "，"
    func finish(_ message: String) {
      self.forcing.remove(id)
      self.log(prefix + message)
      if automatic == nil { self.tick(false) }
      completion(message)
    }
    DispatchQueue.global(qos: .utility).async {
      let machine = Machine.list(id).flatMap { Machine.identify(id, $0) }
      DispatchQueue.main.async {
        guard let machine else { return finish("无法确认唯一运行设备，已取消关机") }
        let fresh = scan()
        let busy = self.observeDevelopment(fresh)
        guard !busy.contains(id) else { return finish("检测到开发任务，已跳过关机") }
        guard let current = fresh.first(where: { $0.id == id }),
          let same = current.singleMachine, same.id == root.id, same.born == root.born
        else { return finish("运行设备已变化，已取消关机") }
        if let (rule, byIdle) = automatic {
          guard self.simulatorRevision == revision, self.rules[id] == rule, !simulatorActive(id),
            byIdle
              ? idleReady(rule, self.elapsed[id] ?? 0)
              : qualifies(rule, current.size, pressure(), false, id)
          else { return finish("退出条件已变化，已取消关机") }
          self.prefs.set(Date(), forKey: "lastAction")
        }
        self.reset(id)
        self.log(prefix + "正在请求退出模拟设备")
        DispatchQueue.global(qos: .utility).async {
          let ok =
            inspectPID(root.id).born == root.born
            && Machine.run(id, machine.shutdownArguments) != nil
          if ok { Thread.sleep(forTimeInterval: 3) }
          let result =
            ok ? (inspectPID(root.id).born == root.born ? "已请求退出，仍待确认" : "模拟设备已退出") : "退出请求失败"
          DispatchQueue.main.async { finish(result) }
        }
      }
    }
  }
}
