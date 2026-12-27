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
    || path.contains("/CoreSimulator/") || a.bundleIdentifier == "com.apple.dt.Xcode"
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
  func shutdownMachine(_ group: Group, _ rule: Rule, _ root: ProcessRow) {
    let id = group.id
    let revision = simulatorRevision
    let prefix = (rule.minutes > 0 ? "闲置 " : "危急 ") + group.name + "，"
    DispatchQueue.global(qos: .utility).async {
      let machine = Machine.list(id).flatMap { Machine.identify(id, $0) }
      DispatchQueue.main.async {
        guard self.simulatorRevision == revision, self.rules[id] == rule else { return }
        guard let machine else {
          self.log(prefix + "未能确认唯一运行设备，跳过关机")
          return
        }
        guard !simulatorActive(id), inspectPID(root.id).born == root.born,
          let current = self.groups.first(where: { $0.id == id }),
          current.singleMachine?.born == root.born,
          idleReady(rule, self.elapsed[id] ?? 0)
            || qualifies(rule, current.size, pressure(), false, id)
        else { return }
        self.reset(id)
        self.prefs.set(Date(), forKey: "lastAction")
        self.log(prefix + "正在请求关闭模拟设备")
        DispatchQueue.global(qos: .utility).async {
          let ok =
            inspectPID(root.id).born == root.born
            && Machine.run(id, machine.shutdownArguments) != nil
          if ok { Thread.sleep(forTimeInterval: 3) }
          let result =
            ok ? (inspectPID(root.id).born == root.born ? "关机已请求，仍待确认" : "模拟设备进程已结束") : "关机请求失败"
          DispatchQueue.main.async { self.log(prefix + result) }
        }
      }
    }
  }
}
