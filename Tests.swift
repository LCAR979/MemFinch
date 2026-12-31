import Foundation

func testLogic() {
  let used = usedPhysicalBytes()
  precondition(used > 0 && used <= ProcessInfo.processInfo.physicalMemory)
  print("Physical MiB", used >> 20, "of", ProcessInfo.processInfo.physicalMemory >> 20)
  func render(_ pid: Int32, _ path: String, _ size: Int) -> ProcessRow {
    ProcessRow(id: pid, parent: 1, path: path, size: size, born: 1, mine: true)
  }
  let group = Group(
    id: "test",
    rows: [render(1, "/a/Renderer", 8), render(2, "/b/Renderer", 10), render(3, "/a/Renderer", 5)])
  let report = ReleaseReport.measure(group, current: [group.rows[1]]) { pid in
    pid == 1 ? (1, 6) : (2, 1000)
  }
  precondition(
    report.remaining == 16 && report.count == 2 && report.before == 23 && !report.unknown)
  let ended = ReleaseReport.measure(group, current: []) { _ in nil }
  precondition(ended.remaining == 0 && ended.count == 0 && !ended.unknown)
  precondition(ReleaseReport.measure(group, current: []) { _ in (0, 0) }.unknown)
  let families = group.families
  precondition(families.map(\.total) == [13, 10] && families[0].members.map(\.id) == [1, 3])
  precondition(families.reduce(0) { $0 + $1.total } == group.size)
  let base = "/Applications/ChatGPT.app"
  let root = render(90, base + "/Contents/MacOS/ChatGPT", 20)
  func eligibleHelper(
    _ name: String, parent: Int32 = 90, born: UInt64 = 2, mine: Bool = true, path: String = base
  ) -> Bool {
    let child = ProcessRow(
      id: 91, parent: parent,
      path: path + "/Contents/Frameworks/Codex Framework.framework/Versions/1/Helpers/" + name
        + ".app/Contents/MacOS/" + name, size: 10, born: born, mine: mine)
    return dedicatedHelper(child, root: root, appPath: base)
  }
  let renderer = "Codex (Aperitif Renderer)"
  precondition(eligibleHelper(renderer) && eligibleHelper("Codex (GPU)"))
  precondition(!eligibleHelper(renderer, parent: 12) && !eligibleHelper(renderer, born: 0))
  precondition(
    !eligibleHelper(renderer, mine: false)
      && !eligibleHelper(renderer, path: "/Applications/Other.app"))
  precondition(
    !eligibleHelper("node") && !eligibleHelper("codex") && !eligibleHelper("Codex (Aperitif)"))
  let r = Rule(limit: 1024, critical: true, bundle: "a", minutes: 0)
  precondition(qualifies(r, 1024, 4, false, "a"))
  precondition(
    !qualifies(r, 1024, 4, true, "a") && !qualifies(r, 1024, 2, false, "a")
      && !qualifies(r, 1024, 4, false, "b") && !qualifies(r, 1023, 4, false, "a"))
  let t = Date()
  var g = Gate()
  for i in stride(from: 0, through: 60, by: 5) {
    precondition(
      g.choose(critical: ["a", "b"], at: t.addingTimeInterval(Double(i)))?.key
        == (i == 30 ? "a" : nil))
  }
  var timer = BackgroundTimer()
  func step(_ i: Int, active: Bool = false, instance: UInt64 = 1) -> Int {
    timer.update(t.addingTimeInterval(Double(i)), instance, active)
  }
  precondition(step(0) == 0 && step(5) == 5 && step(1800) == 1800)
  precondition(step(1805, active: true) == 0 && step(1810) == 0 && step(1815) == 5)
  precondition(step(1820, instance: 2) == 0 && step(1825, instance: 2) == 5)
  var wakeGate = Gate()
  let halfHour = Rule(limit: 2048, critical: false, bundle: "b", minutes: 30)
  for i in stride(from: 3620, through: 3650, by: 5) {
    let ready = idleReady(halfHour, step(i, instance: 2))
    let action = wakeGate.choose(idle: ready ? ["b"] : [], at: t.addingTimeInterval(Double(i)))
    precondition(action?.key == (i == 3650 ? "b" : nil))
  }
  let idle = Rule(limit: 1024, critical: false, bundle: "b", minutes: 2)
  precondition(!idleReady(idle, 119) && idleReady(idle, 120) && !idleReady(r, 120))
  let both = Rule(limit: 1024, critical: true, bundle: "b", minutes: 2)
  precondition(qualifies(both, 1024, 4, false, "b") && !idleReady(both, 0))
  precondition(!qualifies(both, 512, 2, false, "b") && idleReady(both, 120))
  precondition(!qualifies(idle, 2048, 4, false, "b"))
  let legacy = Data(
    #"[{"limit":1024,"force":false,"minutes":2,"bundle":"b"},{"limit":1024,"force":true,"minutes":0,"bundle":"a"}]"#
      .utf8)
  let decoded = try! JSONDecoder().decode([Rule].self, from: legacy)
  precondition(decoded == [idle, r])
  let saved = try! JSONEncoder().encode([idle, r, both])
  let restored = try! JSONDecoder().decode([Rule].self, from: saved)
  precondition(restored == [idle, r, both])
  testDevelopment()
  testAutomaticQuit()
  var switched = Gate()
  for i in stride(from: 0, through: 60, by: 5) {
    let selected = switched.choose(
      critical: i >= 20 ? ["a"] : [], idle: i < 20 || i >= 50 ? ["a"] : [],
      at: t.addingTimeInterval(Double(i)))
    precondition(selected == (i == 50 ? Gate.Candidate(key: "a", byIdle: false) : nil))
  }
  var cooldown = Gate()
  for i in stride(from: 0, through: 150, by: 5) {
    let ready = idleReady(idle, i)
    let action = cooldown.choose(idle: ready ? ["test"] : [], at: t.addingTimeInterval(Double(i)))
    precondition(action?.key == (i == 150 ? "test" : nil))
  }
  func row(_ pid: Int32, _ parent: Int32, _ path: String) -> ProcessRow {
    ProcessRow(id: pid, parent: parent, path: path, size: 10, born: 1, mine: true)
  }
  let groups = grouped([
    2: row(2, 1, "/Applications/Test.app/Contents/MacOS/Test"),
    3: row(3, 2, "/Applications/Test.app/Contents/Helpers/Child.app/Contents/MacOS/Child"),
    4: row(4, 3, "/bin/worker"),
  ])
  precondition(groups.count == 1 && groups[0].size == 30 && groups[0].name == "Test")
  let deviceID = UUID().uuidString
  let ios =
    #"{"devices":{"com.apple.CoreSimulator.SimRuntime.iOS-26-0":[{"udid":"\#(deviceID)","state":"Booted"}]}}"#
  precondition(Machine.identify("sim", ios)?.shutdownArguments == ["simctl", "shutdown", deviceID])
  precondition(
    Machine.identify("sim", ios.replacingOccurrences(of: "Booted", with: "Shutdown")) == nil)
  precondition(Machine.identify("sim", ios.replacingOccurrences(of: "iOS", with: "tvOS")) == nil)
  let adb = "List of devices attached\nphysical\tdevice\nemulator-5554\tdevice\n"
  precondition(
    Machine.identify("android", adb)?.shutdownArguments == ["-s", "emulator-5554", "emu", "kill"])
  precondition(Machine.identify("android", adb + "emulator-5556\tdevice\n") == nil)
  precondition(
    Machine.identify("android", adb.replacingOccurrences(of: "\tdevice", with: "\toffline")) == nil)
  precondition(Machine.identify("android", "List of devices attached\nphysical\tdevice\n") == nil)
  let emulator = androidSDK + "/emulator/qemu/darwin-aarch64/qemu-system-aarch64"
  let android = grouped([2: row(2, 1, emulator)])
  precondition(android.first?.id == "android" && android.first?.singleMachine?.id == 2)
  precondition(
    grouped([2: row(2, 1, emulator), 3: row(3, 1, emulator)]).first?.singleMachine == nil)
  precondition(
    grouped([2: row(2, 1, "/Applications/BlueStacks.app/Contents/MacOS/qemu-system-aarch64")])
      .first?.name == "BlueStacks")
  let launcher = bluePath + "/Contents/MacOS/BlueStacks"
  let worker = bluePath + "/Contents/MacOS/qemu-system-aarch64"
  let blue = Group(id: bluePath, rows: [render(2, worker, 3000), render(3, launcher, 12)])
  precondition(blue.mainProcess(launcher)?.id == 3)
  precondition(
    Group(id: bluePath, rows: blue.rows + [render(4, launcher, 20)])
      .mainProcess(launcher) == nil)
  let before = inspectPID(getpid()).cpu
  let begin = Date()
  while Date().timeIntervalSince(begin) < 1.0
    && Double(inspectPID(getpid()).cpu - before) * tickToNS < 30_000_000
  {}
  let measured = Double(inspectPID(getpid()).cpu - before) * tickToNS
  precondition(measured > 10_000_000 && measured < 180_000_000)
  print("Tests OK, CPU ns", measured)
}

private func testAutomaticQuit() {
  for sent in [true, false] {
    for stopped in [true, false] {
      for allowed in [true, false] {
        var calls = [String]()
        var exited = false
        automaticQuit(
          request: {
            calls.append("request")
            return sent
          },
          exited: { exited },
          force: {
            guard allowed else { return nil }
            calls.append("force")
            return true
          },
          log: { _ in }, finish: { _ in calls.append("finish") },
          after: { seconds, run in
            calls.append(String(seconds))
            exited = seconds == 10 ? stopped : true
            run()
          })
        let expected =
          stopped || !allowed
          ? ["request", "10", "finish"] : ["request", "10", "force", "3", "finish"]
        precondition(calls == expected)
      }
    }
  }
}

func testDevelopment() {
  let xcode = "/Applications/Xcode.app/Contents/Developer/"
  let adb = androidSDK + "/platform-tools/adb"
  let hd = bluePath + "/Contents/MacOS/hd-adb"
  let electron = devTools + "/Contents/MacOS/Electron"
  func detected(_ paths: [String], parent: Int32 = getpid() + 1, mine: Bool = true) -> Set<String> {
    var rows = [Int32: ProcessRow]()
    for (index, path) in paths.enumerated() {
      let pid = Int32(index + 10)
      rows[pid] = ProcessRow(
        id: pid, parent: parent, path: path,
        size: 1, born: 1, mine: mine)
    }
    return protectedTargets(grouped(rows), targetsSimulator: { _ in false })
  }
  let simctl = xcode + "usr/bin/simctl"
  precondition(detected([simctl, adb], parent: getpid()).isEmpty)
  precondition(detected([simctl, adb, hd], mine: false).isEmpty)
  let container =
    "/Library/Developer/CoreSimulator/Devices/Example/data/Containers/Bundle/Application/"
  precondition(detected([container + "Example.app/Example"]).isEmpty)
  precondition(detected([container + "UITests-Runner.app/UITests-Runner"]) == ["sim"])
  precondition(
    detected(
      [
        adb, hd, electron, devTools + "/Contents/Frameworks/Helper",
        "/Applications/Xcode.app/Contents/MacOS/Xcode", "/tmp/xcodebuild",
      ], parent: 1
    ).isEmpty)
  for tool in [
    "usr/bin/simctl",
    "Platforms/iPhoneSimulator.platform/Developer/Library/Xcode/Agents/xctest",
  ] {
    precondition(detected([xcode + tool]) == ["sim"])
  }
  for tool in ["xcodebuild", "lldb", "clang", "swift-frontend", "xctest"] {
    precondition(detected([xcode + "usr/bin/" + tool]).isEmpty)
  }
  precondition(
    detected([xcode + "SharedFrameworks/LLDB.framework/Versions/A/Resources/debugserver"]).isEmpty)
  let simID = "01234567-1234-1234-1234-123456789ABC"
  func match(_ flag: String, _ value: String) -> Bool {
    simulatorOption(flag, value) { $0.uuidString == simID }
  }
  for sdk in ["macosx", "iphoneos", "watchsimulator", "appletvsimulator"] {
    precondition(!match("-sdk", sdk))
  }
  for dest in [
    "platform=macOS", "platform=iOS,name=iPhone", "platform=macOS,variant=Mac Catalyst",
    "platform=macOS,id=" + simID, "id=00000000-0000-0000-0000-000000000000",
  ] {
    precondition(!match("-destination", dest))
  }
  for target in [
    "arm64-apple-macosx14.0", "arm64-apple-ios17.0", "arm64-apple-ios17.0-macabi",
    "arm64-apple-watchos10.0-simulator",
  ] {
    precondition(!match("-target", target))
  }
  precondition(match("-destination", "platform=iOS Simulator,name=iPhone"))
  precondition(match("-destination", "generic/platform=iOS Simulator"))
  precondition(match("-destination", "id=" + simID))
  precondition(match("-target", "arm64-apple-ios17.0-simulator"))
  precondition(match("-sdk", "iphonesimulator26.5"))
  precondition(match("-isysroot", "/SDKs/iPhoneSimulator26.5.sdk"))
  precondition(!match("-sdk", "/iPhoneSimulator/SDKs/MacOSX.sdk"))
  precondition(!match("-scheme", "iPhoneSimulator"))
  precondition(detected([hd]) == [bluePath])
  precondition(detected([adb]) == ["android", bluePath])
  precondition(detected([electron, electron]) == [devTools])
  precondition(
    detected([devTools + "/Contents/Resources/wcc-exec/wcc", simctl, adb])
      == [devTools, "sim", "android", bluePath])
  var launches = SimulatorLaunches()
  let userApp =
    "/CoreSimulator/Devices/Example/data/Containers/Bundle/Application/A/Example.app/Example"
  let sample = grouped([
    42: ProcessRow(id: 42, parent: 1, path: userApp, size: 32, born: 10, mine: true)
  ])
  precondition(!launches.changed([]) && launches.changed(sample))
  precondition(!launches.changed(sample) && !launches.changed([]))
  precondition(launches.changed(sample))

  let monitor = Monitor(loadSavedState: false)
  monitor.rules = ["sim": Rule(limit: 2048, critical: true, bundle: "sim", minutes: 30)]
  let start = Date()
  func seconds(_ offset: TimeInterval) -> Int {
    monitor.backgroundDuration(
      "sim", at: start.addingTimeInterval(offset), instance: 1, active: false)
  }
  precondition(seconds(0) == 0 && seconds(1740) == 1740)
  monitor.reset()
  precondition(seconds(1750) == 1750)
  let build = ProcessRow(
    id: 3, parent: 1, path: xcode + "usr/bin/xcodebuild", size: 10, born: 2, mine: true)
  precondition(protectedTargets(grouped([3: build]), targetsSimulator: { _ in true }) == ["sim"])
  precondition(monitor.observeDevelopment(grouped([3: build])).isEmpty && seconds(1760) == 1760)
  let test = ProcessRow(
    id: 4, parent: 1,
    path: xcode + "Platforms/iPhoneSimulator.platform/Developer/Library/Xcode/Agents/xctest",
    size: 10, born: 3, mine: true)
  precondition(monitor.observeDevelopment(grouped([4: test])).contains("sim"))
  precondition(monitor.elapsed["sim"] == nil && seconds(2100) == 0)
  precondition(seconds(3899) == 1799 && seconds(3900) == 1800)
  precondition(monitor.observeDevelopment(sample).contains("sim") && seconds(4000) == 0)
  precondition(monitor.observeDevelopment(sample).isEmpty && seconds(4010) == 10)
}
