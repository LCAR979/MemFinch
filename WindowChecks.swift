import SwiftUI

// Locate live SwiftUI controls in our own process without screen recording or AX permission.
struct Probe: NSViewRepresentable {
  let key: String
  static let views = NSMapTable<NSString, NSView>.strongToWeakObjects()
  func makeNSView(context: Context) -> NSView {
    let v = NSView()
    Self.views.setObject(v, forKey: key as NSString)
    return v
  }
  func updateNSView(_ nsView: NSView, context: Context) {}
}
extension View {
  @ViewBuilder func checked(_ key: String) -> some View {
    if smoke { background(Probe(key: key).allowsHitTesting(false)) } else { self }
  }
}
var benchmarkStart: UInt64?
func exerciseEditor(_ window: NSWindow) {
  m.groups = []
  m.rules = [
    devTools: Rule(limit: 2048, critical: false, bundle: "example.editor", minutes: 30),
    "sim": Rule(limit: 12288, critical: true, bundle: "sim", minutes: 1440),
    "android": Rule(limit: 1024, critical: true, bundle: "android", minutes: 0),
  ]
  let before = m.rules
  let startCPU = benchmarkStart ?? inspectPID(getpid()).cpu
  var samples = [Double]()
  let steps = [
    "edit-" + devTools, "idle-plus", "idle-minus", "review", "back", "内存危急",
    "memory-plus", "review", "back", "连续后台", "review", "back",
    "内存危急", "连续后台", "cancel", "edit-sim", "review", "back", "cancel", "done",
  ]
  func step(_ i: Int) {
    let name = steps[i]
    samples.append(Double(inspectPID(getpid()).bytes) / 1_048_576)
    if name == "done" {
      guard window.attachedSheet == nil, m.rules == before else { exit(10) }
      let cpu = Double(inspectPID(getpid()).cpu - startCPU) * tickToNS / 1e6
      print(
        "Editor, confirmation, back and cancel OK. Glass", glassEnabled, "MiB",
        samples.sorted()[samples.count / 2], "peak", samples.max()!, "CPU ms", cpu)
      window.close()
      exit(0)
    }
    guard let v = Probe.views.object(forKey: name as NSString), let w = v.window else {
      print("Missing", name)
      exit(11)
    }
    if let view = w.contentView {
      capture(view, String(i) + (name.hasPrefix("edit-") ? "rules" : name) + ".png")
    }
    clickProbe(v, w)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { step(i + 1) }
  }
  DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { step(0) }
}

func clickProbe(_ v: NSView, _ w: NSWindow) {
  let point = v.convert(NSPoint(x: v.bounds.midX, y: v.bounds.midY), to: nil)
  for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
    let e = NSEvent.mouseEvent(
      with: type, location: point, modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil,
      eventNumber: 0, clickCount: 1, pressure: 1)!
    NSApp.postEvent(e, atStart: false)
  }
}

func exerciseFamily(_ window: NSWindow) {
  func rules() {
    nav.tab = 2
    exerciseEditor(window)
  }
  guard let family = m.groups.first?.families.first, family.members.count > 1 else {
    print("No repeated family at top")
    rules()
    return
  }
  guard let button = Probe.views.object(forKey: ("family-" + family.id) as NSString) else {
    exit(12)
  }
  clickProbe(button, window)
  DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
    let key = ("member-" + String(family.members[0].id)) as NSString
    guard Probe.views.object(forKey: key)?.window === window else { exit(13) }
    print("Process family expanded", family.members.count)
    rules()
  }
}

func testManualQuit() {
  for exitAt in [0, 4, 10, 11] {
    var seconds = 0
    var requests = 0
    var results = [Bool]()
    requestManualQuit(
      request: { requests += 1 }, exited: { seconds >= exitAt },
      finish: { results.append($0) },
      afterSecond: { work in
        seconds += 1
        work()
      })
    precondition(requests == 1 && seconds == min(10, exitAt) && results == [exitAt <= 10])
  }
}

// Wait for state and layout to agree before posting the next mouse event.
func waitForUI(_ code: Int32, until ready: @escaping () -> Bool, then next: @escaping () -> Void) {
  let deadline = ProcessInfo.processInfo.systemUptime + 4
  func poll() {
    if ready() {
      next()
      return
    }
    guard ProcessInfo.processInfo.systemUptime < deadline else {
      print("UI check timed out", code)
      exit(code)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { poll() }
  }
  DispatchQueue.main.async { poll() }
}

func exerciseManualQuit(_ panel: NSPanel, _ view: NSView, _ done: @escaping () -> Void) {
  precondition(smoke)
  let original = panel.frame
  let groups = m.groups
  let root = ProcessRow(
    id: 42, parent: 1, path: "/CoreSimulator/Test/SpringBoard.app/SpringBoard",
    size: 512, born: 1, mine: true)
  m.groups = [Group(id: "sim", rows: [root])] + groups.filter { $0.id != "sim" }
  func button(_ id: String) -> NSView {
    guard let v = Probe.views.object(forKey: id as NSString), v.window === panel else {
      print("Missing", id)
      exit(14)
    }
    return v
  }
  func checkApp() {
    guard let entry = groups.prefix(5).first(where: { $0.manualTarget != nil }) else {
      print("No eligible running application")
      done()
      return
    }
    waitForUI(14, until: { visible("quit-" + entry.id) && panel.frame == original }) {
      clickProbe(button("quit-" + entry.id), panel)
      waitForUI(
        15,
        until: {
          guard case .waiting(let path) = m.manualState else { return false }
          return path == entry.id && visible("quit-waiting") && panel.frame.height > original.height
        }
      ) {
        capture(view, "quit-waiting.png")
        waitForUI(
          17,
          until: {
            guard case .confirm(let target) = m.manualState else { return false }
            return target.path == entry.id && visible("cancel-force")
              && panel.frame.height < original.height
          }
        ) {
          guard panel.frame.maxY == original.maxY else { exit(17) }
          capture(view, "force-confirm.png")
          clickProbe(button("cancel-force"), panel)
          waitForUI(
            18,
            until: {
              guard case .ready = m.manualState else { return false }
              return panel.frame == original && visible("expand")
            }
          ) {
            guard entry.manualTarget != nil, m.forcing.isEmpty else { exit(18) }
            print("Normal quit, timeout, force cancellation OK")
            done()
          }
        }
      }
    }
  }
  func visible(_ id: String) -> Bool {
    guard let v = Probe.views.object(forKey: id as NSString) else { return false }
    return v.window === panel && !v.visibleRect.isEmpty
  }
  waitForUI(14, until: { visible("quit-sim") }) {
    clickProbe(button("quit-sim"), panel)
    waitForUI(
      16,
      until: {
        guard case .result = m.manualState else { return false }
        return visible("dismiss-result") && panel.frame.height > original.height
      }
    ) {
      guard m.forcing.isEmpty else { exit(16) }
      capture(view, "sim-result.png")
      clickProbe(button("dismiss-result"), panel)
      waitForUI(
        16,
        until: {
          guard case .ready = m.manualState else { return false }
          return !visible("dismiss-result")
        }
      ) {
        m.groups = groups
        waitForUI(
          14, until: { !visible("quit-sim") || groups.prefix(5).contains { $0.id == "sim" } },
          then: checkApp)
      }
    }
  }
}
