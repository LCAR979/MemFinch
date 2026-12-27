import Foundation

func testHistoryStore() throws {
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
  let url = directory.appendingPathComponent("test.json")
  defer {
    try? FileManager.default.removeItem(at: url)
    try? FileManager.default.removeItem(at: directory)
  }
  let now = Date()
  func sample(_ seconds: Double) -> Sample {
    Sample(date: now.addingTimeInterval(seconds), p: 1, swap: 512, apps: ["sample": 123])
  }
  let a = sample(-60)
  let b = sample(0)
  try JSONEncoder().encode([a]).write(to: url)
  var store = HistoryStore(file: url)
  var h = try store.load(now: now)
  h.append(b)
  try store.persist(h)
  var copy = HistoryStore(file: url)
  let saved = try copy.load(now: now)
  precondition(saved.count == 2 && saved.last?.apps == b.apps)
  let pruned = try copy.load(now: now.addingTimeInterval(86390))
  precondition(pruned.count == 1)
  let other = try JSONEncoder().encode([b])
  try other.write(to: url, options: .atomic)
  do {
    try store.persist(h + [sample(1)])
    preconditionFailure("missed concurrent change")
  } catch {}
  let kept = try Data(contentsOf: url)
  precondition(kept == other)
}
