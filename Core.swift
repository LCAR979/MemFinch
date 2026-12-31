import Cocoa

func memory(_ n: Int) -> String {
  n >= 1024 ? String(format: "%.2f GiB", Double(n) / 1024) : "\(n) MiB"
}
func level(_ p: Int32) -> String { [1: "正常", 2: "警告", 4: "危急"][Int(p)] ?? "未知" }
struct ProcessRow: Identifiable {
  let id: Int32, parent: Int32, path: String, size: Int, born: UInt64, mine: Bool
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
  // A VM worker in Contents/MacOS can use more memory than the launcher.
  func mainProcess(_ executable: String) -> ProcessRow? {
    guard executable.hasPrefix(id + "/Contents/MacOS/") else { return nil }
    let candidates = rows.filter { $0.path == executable }
    guard candidates.count == 1, let row = candidates.first, row.mine, row.born != 0 else {
      return nil
    }
    return row
  }
  var eligible: NSRunningApplication? {
    guard id.hasPrefix("/Applications/") || id.hasPrefix(NSHomeDirectory() + "/Applications/"),
      let path = Bundle(path: id)?.executableURL?.path,
      let row = mainProcess(path), row.id != getpid(),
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
        mine: e.mine == 1)
    }
  }
  return grouped(map)
}
struct Rule: Codable, Equatable {
  let limit: Int, critical: Bool, bundle: String, minutes: Int

  init(limit: Int, critical: Bool, bundle: String, minutes: Int) {
    self.limit = limit
    self.critical = critical
    self.bundle = bundle
    self.minutes = minutes
  }

  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    minutes = try values.decode(Int.self, forKey: .minutes)
    // Older rules used zero minutes to select pressure instead of idle.
    critical = try values.decodeIfPresent(Bool.self, forKey: .critical) ?? (minutes == 0)
    limit = try values.decode(Int.self, forKey: .limit)
    bundle = try values.decode(String.self, forKey: .bundle)
  }

  var condition: String {
    var parts = [String]()
    if minutes > 0 { parts.append("连续后台 \(minutes) 分钟") }
    if critical { parts.append("内存危急且占用 ≥ " + memory(limit)) }
    return parts.joined(separator: "，或")
  }
}
struct Gate {
  struct Candidate: Hashable {
    let key: String
    let byIdle: Bool
  }
  var since = [Candidate: Date](), last: Date?, fired = Date.distantPast
  mutating func choose(critical: [String] = [], idle: [String] = [], at now: Date) -> Candidate? {
    // Each condition must independently pass the stability window.
    let candidates =
      critical.map { Candidate(key: $0, byIdle: false) }
      + idle.map { Candidate(key: $0, byIdle: true) }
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
  rule.critical && !active && bid == rule.bundle && pressure == 4 && mb >= rule.limit
    && rule.limit >= 512
}

func idleReady(_ rule: Rule, _ seconds: Int) -> Bool {
  (1...1440).contains(rule.minutes) && seconds >= rule.minutes * 60
}
struct BackgroundTimer {
  private var start: Date?
  private var instance: UInt64?
  mutating func update(_ now: Date, _ id: UInt64, _ active: Bool) -> Int {
    if active || instance != id {
      start = nil
      instance = id
    }
    guard !active else { return 0 }
    guard let start, start <= now else {
      self.start = now
      return 0
    }
    return Int(now.timeIntervalSince(start))
  }
}
