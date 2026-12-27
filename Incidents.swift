import Foundation

struct Change: Identifiable {
  let id: String
  let from: Int
  let to: Int
  var delta: Int { to - from }
}

struct Incident: Identifiable {
  let before: Sample?
  let at: Sample
  let changes: [Change]
  let unpaired: [String]
  var id: Date { at.date }
}

// A sample records only the largest apps. Missing entries have no known footprint.
func compare(_ before: Sample?, _ at: Sample) -> Incident {
  let previous = before?.apps ?? [:]
  let changes = at.apps.compactMap { id, value -> Change? in
    guard let old = previous[id] else { return nil }
    return Change(id: id, from: old, to: value)
  }.sorted {
    if $0.delta != $1.delta { return $0.delta > $1.delta }
    if $0.to != $1.to { return $0.to > $1.to }
    return $0.id < $1.id
  }
  let missing = Set(previous.keys).symmetricDifference(at.apps.keys)
  let unpaired = missing.sorted {
    let lhs = at.apps[$0] ?? previous[$0]!
    let rhs = at.apps[$1] ?? previous[$1]!
    return lhs == rhs ? $0 < $1 : lhs > rhs
  }
  return Incident(before: before, at: at, changes: changes, unpaired: unpaired)
}

// Samples are stored oldest first, roughly every minute and at pressure changes.
// Never bridge sleep, failed pressure readings, or an earlier spike of equal severity.
func incidents(_ history: [Sample]) -> [Incident] {
  var result = [Incident]()
  event: for index in history.indices.reversed() {
    let current = history[index]
    guard current.p == 2 || current.p == 4 else { continue }
    var base: Sample?
    var next = current
    for prior in history[..<index].reversed() {
      let gap = next.date.timeIntervalSince(prior.date)
      if gap <= 0 || gap > 90 || ![1, 2, 4].contains(prior.p) { break }
      if prior.p >= current.p {
        if base == nil { continue event }
        break
      }
      let age = current.date.timeIntervalSince(prior.date)
      if let base, abs(age - 180) >= abs(current.date.timeIntervalSince(base.date) - 180) {
        break
      }
      base = prior
      next = prior
      if age >= 180 { break }
    }
    result.append(compare(base, current))
  }
  return result
}

func testIncidents() {
  func sample(_ seconds: Int, _ p: Int32, _ apps: [String: Int] = [:]) -> Sample {
    Sample(date: Date(timeIntervalSince1970: Double(seconds)), p: p, swap: 0, apps: apps)
  }
  let first = sample(0, 1, ["large": 9000, "growing": 200, "old": 500])
  let warning = sample(180, 2, ["large": 8980, "growing": 1800, "new": 1000])
  let history = [
    first, sample(60, 1), sample(120, 1), warning, sample(240, 2), sample(250, 4),
    sample(260, 2), sample(280, 1), sample(290, 2), sample(500, 4),
  ]
  let events = incidents(history)
  precondition(events.map { $0.at.date.timeIntervalSince1970 } == [500, 290, 250, 180])
  precondition(events[0].before == nil && events[1].before?.date == history[7].date)
  precondition(events[3].before?.date == first.date)
  precondition(events[3].changes.map(\.id) == ["growing", "large"])
  precondition(events[3].changes.map(\.delta) == [1600, -20])
  precondition(events[3].unpaired == ["new", "old"])
  precondition(incidents([warning]).first?.before == nil)
  precondition(incidents([first, sample(50, 0), sample(60, 2)]).first?.before == nil)
  precondition(incidents([first, sample(50, 4)]).count == 1)
  precondition(incidents([first, sample(60, 1)]).isEmpty)
}
