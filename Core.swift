import Cocoa

func memory(_ n: Int) -> String {
  n >= 1024 ? String(format: "%.2f GiB", Double(n) / 1024) : "\(n) MiB"
}
func level(_ p: Int32) -> String { [1: "正常", 2: "警告", 4: "危急"][Int(p)] ?? "未知" }
struct ProcessRow: Identifiable {
  let id: Int32, parent: Int32, path: String, size: Int, born: UInt64, mine: Bool, cpu: UInt64,
    io: UInt64
  var name: String { (path as NSString).lastPathComponent }
  var bundle: String? {
    guard let r = path.range(of: ".app/", options: .literal) else { return nil }
    return String(path[..<r.lowerBound]) + ".app"
  }
  var role: String {
    if path.hasPrefix(androidSDK + "/emulator/qemu/") { return "Android 虚拟设备运行进程" }
    if name == "SpringBoard" { return "模拟设备的主屏幕与界面管理" }
    if name.contains("Renderer") { return "渲染网页或应用界面" }
    if name == "codex" { return "Codex 命令行后台" }
    if name == "WindowServer" { return "系统合成所有窗口与显示画面" }
    if name.contains("GPU") { return "图形加速" }
    if name.contains("Helper") || name.contains("Aperitif") { return "辅助进程" }
    if name == "node" { return "JavaScript 运行时" }
    if name == "WeChatAppEx" { return "微信小程序或网页容器" }
    return bundle.map { path.hasPrefix($0 + "/Contents/MacOS/") ? "应用主程序" : "应用组件" } ?? "独立进程"
  }
}
struct ProcessFamily: Identifiable {
  let id: String
  let members: [ProcessRow]
  let total: Int
}
extension Group {
  var families: [ProcessFamily] {
    Dictionary(grouping: rows, by: \.path).map { path, members in
      ProcessFamily(id: path, members: members, total: members.reduce(0) { $0 + $1.size })
    }.sorted { $0.total == $1.total ? $0.id < $1.id : $0.total > $1.total }
  }
}
struct Group: Identifiable {
  let id: String, rows: [ProcessRow]
  let size: Int
  init(id: String, rows: [ProcessRow]) {
    self.id = id
    self.rows = rows
    self.size = rows.reduce(0) { $0 + $1.size }
  }
  var name: String {
    if id == "/Applications/wechatwebdevtools.app" { return "微信开发者工具" }
    if id == "android" { return "Android 模拟器" }
    if id == "sim" { return "iOS 模拟器运行环境" }
    let s = (id as NSString).lastPathComponent
    return s.hasSuffix(".app") ? String(s.dropLast(4)) : s
  }
  var eligible: NSRunningApplication? {
    guard id.hasPrefix("/Applications/") || id.hasPrefix(NSHomeDirectory() + "/Applications/"),
      let row = rows.first(where: { $0.mine && $0.path.hasPrefix(id + "/Contents/MacOS/") }),
      rows.filter({ $0.path == row.path }).count == 1, row.id != getpid(), row.born != 0,
      let a = NSRunningApplication(processIdentifier: row.id), a.activationPolicy == .regular,
      a.bundleURL?.path == id, let bid = a.bundleIdentifier, !bid.hasPrefix("com.apple."),
      !a.isTerminated, inspectPID(row.id).born == row.born
    else { return nil }
    return a
  }
}
func grouped(_ map: [Int32: ProcessRow]) -> [Group] {
  let emulatorPrefix = androidSDK + "/emulator/"
  var buckets = [String: [ProcessRow]]()
  for row in map.values where row.size > 0 {
    var cur = row
    var key = row.bundle
    if row.path.hasPrefix(emulatorPrefix) {
      key = "android"
    } else if row.path.range(of: "/CoreSimulator/", options: .literal) != nil {
      key = "sim"
    } else if key == nil {
      for _ in 0..<20 {
        guard let parent = map[cur.parent], parent.id > 1, parent.mine == row.mine else { break }
        if let b = parent.bundle {
          key = b
          break
        }
        cur = parent
      }
    }
    buckets[key ?? row.path, default: []].append(row)
  }
  return buckets.map { Group(id: $0.key, rows: $0.value.sorted { $0.size > $1.size }) }.sorted {
    $0.size > $1.size
  }
}
let tickToNS: Double = {
  var scale = mach_timebase_info_data_t()
  mach_timebase_info(&scale)
  return Double(scale.numer) / Double(scale.denom)
}()
func scan() -> [Group] {
  var ids = [Int32](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 512)
  let n = ids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
  var map = [Int32: ProcessRow]()
  map.reserveCapacity(max(0, Int(n)))
  for pid in ids.prefix(max(0, Int(n))) where pid > 1 {
    var e = inspectPID(pid)
    let path = withUnsafeBytes(of: &e.path) {
      String(cString: $0.baseAddress!.assumingMemoryBound(to: CChar.self))
    }
    if !path.isEmpty {
      map[pid] = ProcessRow(
        id: pid, parent: e.parent, path: path, size: Int((e.bytes + 524288) >> 20), born: e.born,
        mine: e.mine == 1, cpu: UInt64(Double(e.cpu) * tickToNS), io: e.io)
    }
  }
  return grouped(map)
}
struct Rule: Codable, Equatable {
  let limit: Int, force: Bool, bundle: String, minutes: Int
}
struct Gate {
  var since = [String: Date](), last: Date?, fired = Date.distantPast
  mutating func choose(_ candidates: [String], at now: Date) -> String? {
    defer { last = now }
    if let t = last, !(0...15).contains(now.timeIntervalSince(t)) { since.removeAll() }
    since = since.filter { candidates.contains($0.key) }
    for k in candidates where since[k] == nil { since[k] = now }
    guard now.timeIntervalSince(fired) >= 600,
      let k = candidates.first(where: { now.timeIntervalSince(since[$0]!) >= 30 })
    else { return nil }
    fired = now
    since.removeAll()
    return k
  }
}
func qualifies(_ rule: Rule, _ mb: Int, _ pressure: Int32, _ active: Bool, _ bid: String?) -> Bool {
  rule.minutes == 0 && !active && bid == rule.bundle && pressure == 4 && mb >= rule.limit
    && rule.limit >= 512
}

func idleReady(_ rule: Rule, _ seconds: Int) -> Bool {
  (1...1440).contains(rule.minutes) && seconds >= rule.minutes * 60
}
struct Activity {
  var start: Date
  var previous: Date
  var counters: [UInt64: (UInt64, UInt64)]
  var instance: UInt64
  mutating func elapsed(
    _ now: Date, _ id: UInt64, _ current: [UInt64: (UInt64, UInt64)], _ active: Bool
  ) -> Int {
    defer {
      previous = now
      counters = current
      instance = id
    }
    let dt = now.timeIntervalSince(previous)
    guard !active, instance == id, dt > 0, dt <= 15, current.keys.count == counters.count else {
      start = now
      return 0
    }
    var cpu = 0.0
    var io = 0.0
    for (k, v) in current {
      guard let old = counters[k], v.0 >= old.0, v.1 >= old.1 else {
        start = now
        return 0
      }
      cpu += Double(v.0 - old.0)
      io += Double(v.1 - old.1)
    }
    if cpu > dt * 0.05 * 1e9 || io > dt * 1_048_576 { start = now }
    return max(0, Int(now.timeIntervalSince(start)))
  }
}
