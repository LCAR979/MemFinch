import Foundation

func testLogic() {
  let record = ActionRecord("01/01/2000, 12:00  Example App 主进程已退出\n估计释放 128 MiB\n未发现残留进程")
  precondition(
    record.subject == "Example App" && record.status == "已退出" && record.amount == "估计释放 128 MiB"
      && record.note.isEmpty)
  precondition(ActionRecord("Test 已退出\n估计释放 1 MiB\n保留 1 个后台进程").note == "保留 1 个后台进程")
  precondition(ActionRecord("操作失败").subject == "操作失败")
  let used = usedPhysicalBytes()
  precondition(used > 0 && used <= ProcessInfo.processInfo.physicalMemory)
  print("Physical MiB", used >> 20, "of", ProcessInfo.processInfo.physicalMemory >> 20)
  func render(_ pid: Int32, _ path: String, _ size: Int) -> ProcessRow {
    ProcessRow(id: pid, parent: 1, path: path, size: size, born: 1, mine: true, cpu: 0, io: 0)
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
        + ".app/Contents/MacOS/" + name, size: 10, born: born, mine: mine, cpu: 0, io: 0)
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
  let r = Rule(limit: 1024, force: true, bundle: "a", minutes: 0)
  precondition(qualifies(r, 1024, 4, false, "a"))
  precondition(
    !qualifies(r, 1024, 4, true, "a") && !qualifies(r, 1024, 2, false, "a")
      && !qualifies(r, 1024, 4, false, "b") && !qualifies(r, 1023, 4, false, "a"))
  let t = Date()
  var g = Gate()
  for i in stride(from: 0, through: 60, by: 5) {
    precondition(
      g.choose(["a", "b"], at: t.addingTimeInterval(Double(i))) == (i == 30 ? "a" : nil))
  }
  var a = Activity(start: t, previous: t, counters: [:], instance: 0)
  func step(_ i: Int, _ cpu: UInt64 = 0, _ io: UInt64 = 0, _ active: Bool = false, _ id: UInt64 = 1)
    -> Int
  {
    a.elapsed(t.addingTimeInterval(Double(i)), id, [1: (cpu, io)], active)
  }
  precondition(step(0) == 0 && step(5) == 5 && step(10, 0, 0, true) == 0 && step(15) == 5)
  precondition(
    step(20, 500_000_000) == 0 && step(25, 500_000_000, 10_000_000) == 0 && step(60) == 0
      && step(65) == 5 && step(70, 0, 0, false, 2) == 0)
  let idle = Rule(limit: 1024, force: false, bundle: "b", minutes: 2)
  precondition(!idleReady(idle, 119) && idleReady(idle, 120) && !idleReady(r, 120))
  var cooldown = Gate()
  for i in stride(from: 0, through: 150, by: 5) {
    let ready = idleReady(idle, i)
    let action = cooldown.choose(ready ? ["test"] : [], at: t.addingTimeInterval(Double(i)))
    precondition(action == (i == 150 ? "test" : nil))
  }
  func row(_ pid: Int32, _ parent: Int32, _ path: String) -> ProcessRow {
    ProcessRow(id: pid, parent: parent, path: path, size: 10, born: 1, mine: true, cpu: 0, io: 0)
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
  let before = inspectPID(getpid()).cpu
  let begin = Date()
  while Date().timeIntervalSince(begin) < 1.0
    && Double(inspectPID(getpid()).cpu - before) * tickToNS < 30_000_000
  {}
  let measured = Double(inspectPID(getpid()).cpu - before) * tickToNS
  precondition(measured > 10_000_000 && measured < 180_000_000)
  print("Tests OK, CPU ns", measured)
}
