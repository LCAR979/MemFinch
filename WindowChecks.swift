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
  let before = m.rules
  let startCPU = benchmarkStart ?? inspectPID(getpid()).cpu
  var samples = [Double]()
  let steps = [
    "edit-" + devTools, "plus", "minus", "review", "back", "内存危急", "强制退出", "review", "back",
    "cancel", "done",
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
    if name != steps[0], let view = w.contentView {
      capture(view, String(i) + name + ".png")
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
