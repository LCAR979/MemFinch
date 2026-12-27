import Cocoa

struct Sample: Codable, Identifiable {
  let date: Date, p: Int32, swap: Int, apps: [String: Int]
  var id: Date { date }
}
// Maintain a normal JSON array. APFS clones share existing data blocks, so only
// the closing bracket and the new record must be written before atomic replacement.
struct HistoryStore {
  let file: URL
  private var stamp: Stamp?
  private var first: Date?
  private struct Stamp: Equatable {
    let inode: ino_t, size: off_t, seconds: Int, nanoseconds: Int
    init?(_ file: URL) throws {
      var s = stat()
      if lstat(file.path, &s) != 0 {
        if errno == ENOENT { return nil }
        throw CocoaError(.fileReadUnknown)
      }
      guard s.st_mode & S_IFMT == S_IFREG else { throw CocoaError(.fileReadUnknown) }
      inode = s.st_ino
      size = s.st_size
      seconds = s.st_mtimespec.tv_sec
      nanoseconds = s.st_mtimespec.tv_nsec
    }
  }
  init(file: URL) { self.file = file }
  mutating func load(now: Date = Date()) throws -> [Sample] {
    stamp = try Stamp(file)
    guard stamp != nil else { return [] }
    let data = try Data(contentsOf: file, options: .mappedIfSafe)
    var rows = try JSONDecoder().decode([Sample].self, from: data)
    first = data.last == 93 ? rows.first?.date : nil
    rows.removeAll { now.timeIntervalSince($0.date) >= 86400 }
    return rows
  }
  mutating func persist(_ rows: [Sample]) throws {
    guard let current = rows.last else { return }
    let dir = file.deletingLastPathComponent()
    let temp = dir.appendingPathComponent(UUID().uuidString)
    if stamp == nil {
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    guard try Stamp(file) == stamp else { throw CocoaError(.fileWriteFileExists) }
    var published = false
    defer { if !published { try? FileManager.default.removeItem(at: temp) } }
    // Prune the disk copy at least hourly once expired entries appear.
    if let stamp, let first, current.date.timeIntervalSince(first) < 90000, rows.count > 1,
      clonefile(file.path, temp.path, 0) == 0
    {
      var tail = Data([44])
      tail.append(try JSONEncoder().encode(current))
      tail.append(93)
      let output = try FileHandle(forWritingTo: temp)
      try output.seek(toOffset: UInt64(stamp.size - 1))
      try output.write(contentsOf: tail)
      try output.close()
    } else {
      try JSONEncoder().encode(rows).write(to: temp, options: .withoutOverwriting)
      first = rows.first?.date
    }
    guard let replacement = try Stamp(temp), try Stamp(file) == stamp,
      rename(temp.path, file.path) == 0
    else { throw CocoaError(.fileWriteUnknown) }
    published = true
    stamp = replacement
  }
}
final class Monitor: ObservableObject {
  var forcing = Set<String>()
  @Published var groups = [Group]()
  @Published var p: Int32 = 0
  @Published var swap = 0
  private(set) var usedBytes: UInt64 = 0
  let capacity = ProcessInfo.processInfo.physicalMemory
  var usedText: String {
    guard usedBytes > 0, usedBytes <= capacity else { return "—" }
    return String(format: "%.1f", Double(usedBytes) / 1_073_741_824)
  }
  var totalText: String { "\(capacity >> 30) GiB" }
  var usageLabel: String { "内存已用 " + usedText + " / " + totalText }
  var idle = [String: Activity]()
  @Published var elapsed = [String: Int]()
  @Published var history = [Sample]()
  @Published var rules = [String: Rule]()
  @Published var events = [String]()
  @Published var error = ""
  var store = HistoryStore(
    file: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("MemoryLens/history.json"))
  let prefs = UserDefaults.standard
  var gate = Gate()
  var simulatorRevision = 0
  var status: ((String) -> Void)?
  init() {
    do { history = try store.load() } catch { self.error = "历史读取失败，已暂停写入" }
    if let data = prefs.data(forKey: "rules") {
      rules = (try? JSONDecoder().decode([String: Rule].self, from: data)) ?? [:]
    }
    events = prefs.stringArray(forKey: "events") ?? []
    gate.fired = prefs.object(forKey: "lastAction") as? Date ?? .distantPast
  }
  func set(_ id: String, _ rule: Rule?) {
    reset(id)
    rules[id] = rule
    prefs.set(try? JSONEncoder().encode(rules), forKey: "rules")
  }
  func log(_ line: String) {
    events = Array((["\(Date().formatted())  " + line] + events).prefix(50))
    prefs.set(events, forKey: "events")
  }
  func reset(_ path: String? = nil) {
    simulatorRevision &+= 1
    gate.since.removeAll()
    if let path {
      idle[path] = nil
      elapsed[path] = nil
    } else {
      idle.removeAll()
      elapsed.removeAll()
    }
  }
  func tick(_ live: Bool = true, visible: Bool = true) {
    let levelNow = pressure()
    if live && !visible && rules.isEmpty && history.last?.p == levelNow
      && Date().timeIntervalSince(history.last?.date ?? .distantPast) < 59
    {
      if !groups.isEmpty { groups = [] }
      return
    }
    usedBytes = usedPhysicalBytes()
    groups = scan()
    p = levelNow
    swap = Int(swapped() >> 20)
    let now = Date()
    status?(level(p))
    guard live else { return }
    if history.last?.p != p || now.timeIntervalSince(history.last?.date ?? .distantPast) >= 59 {
      if let oldest = history.first, now.timeIntervalSince(oldest.date) >= 86400 {
        history.removeAll { now.timeIntervalSince($0.date) >= 86400 }
      }
      history.append(
        Sample(
          date: now, p: p, swap: swap,
          apps: Dictionary(uniqueKeysWithValues: groups.prefix(25).map { ($0.id, $0.size) })))
      if error.isEmpty {
        do {
          try store.persist(history)
        } catch { self.error = "历史文件已更改或无法写入，请重启监控" }
      }
    }
    guard !rules.isEmpty else { return }
    var options = [String]()
    var timed = [String]()
    var machines = [String: (Group, Rule, ProcessRow)]()
    for g in groups {
      guard let r = rules[g.id] else { continue }
      let key: String
      let active: Bool
      let instance: UInt64
      if g.id == "sim" || g.id == "android" {
        guard r.bundle == g.id, !r.force, let root = g.singleMachine else {
          idle[g.id] = nil
          elapsed[g.id] = nil
          continue
        }
        active = simulatorActive(g.id)
        instance = root.born
        key = "\(g.id)-\(root.id)-\(instance)"
        machines[key] = (g, r, root)
      } else {
        guard let a = g.eligible, a.bundleIdentifier == r.bundle else { continue }
        instance = inspectPID(a.processIdentifier).born
        key = "\(a.processIdentifier)-\(instance)"
        active = a.isActive
      }
      if r.minutes > 0 {
        var counters = [UInt64: (UInt64, UInt64)]()
        for row in g.rows { counters[UInt64(row.id)] = (row.cpu, row.io) }
        if idle[g.id] == nil {
          idle[g.id] = Activity(start: now, previous: now, counters: [:], instance: instance)
        }
        let duration = idle[g.id]!.elapsed(now, instance, counters, active)
        elapsed[g.id] = duration
        if idleReady(r, duration) { timed.append(key) }
      } else if qualifies(r, g.size, p, active, r.bundle) {
        options.append(key)
      }
    }
    guard let key = gate.choose(options + timed, at: now) else { return }
    if let (group, rule, root) = machines[key] {
      shutdownMachine(group, rule, root)
      return
    }
    for g in groups {
      guard let r = rules[g.id], let a = g.eligible, !a.isActive, a.bundleIdentifier == r.bundle,
        key == "\(a.processIdentifier)-\(inspectPID(a.processIdentifier).born)",
        r.minutes > 0 || qualifies(r, g.size, pressure(), a.isActive, a.bundleIdentifier)
      else { continue }
      reset(g.id)
      prefs.set(now, forKey: "lastAction")
      let ok = r.force ? a.forceTerminate() : a.terminate()
      let action = r.force ? "强退" : "退出"
      log(
        (r.minutes > 0 ? "闲置 " : "危急 ") + "\(g.name)（\(memory(g.size))），\(action)请求"
          + (ok ? "已发出" : "失败"))
      if ok {
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
          if a.isTerminated {
            self.log(g.name + " 原进程已退出\n" + ReleaseReport.inspect(g).detail)
          } else {
            self.log(g.name + " 仍在运行，请检查保存提示")
          }
        }
      }
      break
    }
  }
}
