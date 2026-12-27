import Foundation

// Measure the displayed app group, including processes that have since been reparented.
struct ReleaseReport {
  let before: Int
  let remaining: Int
  let count: Int
  let unknown: Bool
  var detail: String {
    guard !unknown else { return "部分进程无法核实，未估算释放量" }
    let delta = before - remaining
    let change =
      delta > 0
      ? "估计释放 " + memory(delta)
      : delta < 0 ? "占用增加 " + memory(-delta) : "占用未减少"
    let rest = count == 0 ? "相关进程均已退出" : "保留 \(count) 个后台进程，占用 " + memory(remaining)
    return change + "\n" + rest
  }

  static func measure(
    _ group: Group, current: [ProcessRow], read: (Int32) -> (born: UInt64, size: Int)?
  ) -> Self {
    var seen = Set<Int32>()
    var sum = 0
    var unknown = false
    for row in current {
      if row.born == 0 { unknown = true }
      if seen.insert(row.id).inserted { sum += row.size }
    }
    for old in group.rows where !seen.contains(old.id) {
      guard old.born != 0 else {
        unknown = true
        continue
      }
      guard let now = read(old.id) else { continue }
      if now.born == 0 {
        unknown = true
        continue
      }
      if now.born == old.born {
        seen.insert(old.id)
        sum += now.size
      }
    }
    return Self(before: group.size, remaining: sum, count: seen.count, unknown: unknown)
  }

  static func inspect(_ group: Group) -> Self {
    let rows = scan().first { $0.id == group.id }?.rows ?? []
    return measure(group, current: rows) { pid in
      let info = inspectPID(pid)
      if info.born == 0 && kill(pid, 0) == -1 && errno == ESRCH { return nil }
      return (info.born, Int((info.bytes + 524288) >> 20))
    }
  }
}
