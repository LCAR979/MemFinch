import SwiftUI

let args = CommandLine.arguments
if args.contains("--test") {
  testLogic()
  testIncidents()
  testPlacement()
  try! testHistoryStore()
  exit(0)
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let preview = args.contains("--preview")
let smoke = args.contains("--smoke")
let m = Monitor()
let nav = Navigation()
let mode = args.last ?? ""
m.tick(!preview && !smoke, visible: preview || smoke)
nav.tab = preview ? (mode == "compactHistory" ? 1 : Int(mode) ?? 0) : 0
if preview && mode == "dev" { nav.selected = devTools }

func placement(_ anchor: NSRect, _ screen: NSRect, _ size: NSSize) -> NSRect {
  let safe = screen.insetBy(dx: 8, dy: 8)
  let x = min(max(anchor.midX - size.width / 2, safe.minX), safe.maxX - size.width)
  let top = anchor.maxY < screen.maxY - 50 ? safe.maxY : min(safe.maxY, anchor.minY - 5)
  return NSRect(
    x: x.rounded(.down), y: max(safe.minY, top - size.height).rounded(.down), width: size.width,
    height: size.height)
}
func testPlacement() {
  for x: CGFloat in [-1800, 0, 1700] {
    let screen = NSRect(x: x, y: 74, width: 1920, height: 976)
    for a: CGFloat in [0, 1000, 1900] {
      let f = placement(
        NSRect(x: x + a, y: 1113, width: 28, height: 24), screen, NSSize(width: 332, height: 263))
      precondition(screen.contains(f) && f.maxY <= 1042)
    }
  }
}
func capture(_ v: NSView, _ file: String) {
  if args.contains("--benchmark") { return }
  if args.contains("--snapshot"), let window = v.window, window.windowNumber > 0 {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    task.arguments = ["-x", "-o", "-l", String(window.windowNumber), file]
    try! task.run()
    task.waitUntilExit()
    if task.terminationStatus == 0 { return }
    print("Window capture unavailable")
  }
  let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
  v.cacheDisplay(in: v.bounds, to: rep)
  try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: file))
}
final class Flyout: NSPanel {
  override var canBecomeKey: Bool { true }
  override func cancelOperation(_ sender: Any?) { close() }
}
final class Handler: NSObject, NSWindowDelegate {
  var window: NSWindow?
  var panel: Flyout?
  var item: NSStatusItem?
  var lastSize = NSSize(width: 844, height: 596)
  func windowWillClose(_ notification: Notification) {
    if let w = notification.object as? NSWindow, w === window {
      lastSize = w.contentView?.bounds.size ?? lastSize
      window = nil
    } else {
      panel = nil
    }
    if window == nil && panel == nil && m.rules.isEmpty { m.groups = [] }
  }
  func windowDidResignKey(_ notification: Notification) {
    if let w = notification.object as? NSWindow, w === panel { w.close() }
  }
  func open(_ tab: Int, _ id: String?) {
    panel?.close()
    nav.tab = tab
    nav.selected = id
    nav.query = ""
    show()
  }
  func show() {
    if let w = window {
      w.makeKeyAndOrderFront(nil)
      NSApp.activate(ignoringOtherApps: true)
      return
    }
    if !preview { m.tick(false) }
    let content: AnyView
    switch preview ? mode : "" {
    case "quick":
      content = AnyView(GlassPreview(quick: Quick(m: m, open: open)).frame(width: 394, height: 343))
    case "idle", "android":
      let k = mode == "idle" ? "sim" : "android"
      content = AnyView(Editor(m: m, t: Target(k, k)))
    case "icons": content = AnyView(IconPreview())
    default: content = AnyView(Panel(m: m, nav: nav))
    }
    let v = NSHostingView(rootView: content.background(Color(nsColor: .windowBackgroundColor)))
    let w = NSWindow(
      contentRect: NSRect(origin: .zero, size: lastSize),
      styleMask: preview && mode == "quick"
        ? [.borderless] : [.titled, .closable, .resizable, .miniaturizable], backing: .buffered,
      defer: false
    )
    w.title = "内存透镜"
    w.isReleasedWhenClosed = false
    w.delegate = self
    w.contentView = v
    if preview && ["quick", "idle", "android", "icons"].contains(mode) {
      w.setContentSize(v.fittingSize)
    } else {
      w.setContentSize(
        preview && (["small", "compactHistory"].contains(mode) || args.contains("--narrow"))
          ? NSSize(width: 744, height: 498) : lastSize)
    }
    if (preview || smoke) && (mode == "dark" || args.contains("--dark")) {
      w.appearance = NSAppearance(named: .darkAqua)
    }
    w.center()
    window = w
    if preview {
      w.orderBack(nil)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
        capture(v, "preview.png")
        exit(0)
      }
    } else {
      w.makeKeyAndOrderFront(nil)
      NSApp.activate(ignoringOtherApps: true)
    }
  }
  @objc func toggle(_ sender: NSStatusBarButton) {
    if let p = panel {
      p.close()
      return
    }
    guard let bar = sender.window, let screen = bar.screen ?? NSScreen.main else { return }
    m.tick(false)
    let anchor = bar.convertToScreen(sender.convert(sender.bounds, to: nil))
    let p = Flyout(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    let host = menuHost(m, p, open: open)
    let rect = placement(anchor, screen.visibleFrame, host.fittingSize)
    p.isReleasedWhenClosed = false
    p.isFloatingPanel = true
    p.level = .popUpMenu
    p.backgroundColor = .clear
    p.isOpaque = false
    p.hasShadow = true
    p.hidesOnDeactivate = false
    p.collectionBehavior = [.transient, .moveToActiveSpace, .fullScreenAuxiliary]
    p.contentView = flyoutSurface(host, rect.size)
    p.delegate = self
    p.setFrame(rect, display: true)
    panel = p
    p.makeKeyAndOrderFront(nil)
  }
  @objc func changed(_ n: Notification) {
    if let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
      m.simulatorActivated(a)
      if let path = a.bundleURL?.path, m.rules[path] != nil { m.reset(path) }
    }
  }
  @objc func reset() { m.reset() }
  func install() {
    let center = NSWorkspace.shared.notificationCenter
    center.addObserver(
      self, selector: #selector(changed), name: NSWorkspace.didActivateApplicationNotification,
      object: nil)
    for name in [
      NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
      NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.screensDidSleepNotification,
    ] {
      center.addObserver(self, selector: #selector(reset), name: name, object: nil)
    }
    let entry = NSStatusBar.system.statusItem(withLength: 27)
    item = entry
    entry.button?.target = self
    entry.button?.action = #selector(toggle(_:))
    m.status = { value in
      let title = "内存压力" + value
      entry.button?.image = MemoryIcon.image(m.p)
      entry.button?.toolTip = title + "\n交换已用 " + memory(m.swap)
      entry.button?.setAccessibilityLabel(title)
    }
    if m.p == 0 {
      m.p = pressure()
      m.swap = Int(swapped() >> 20)
    }
    m.status?(level(m.p))
    let timer = Timer(timeInterval: 5, repeats: true) { _ in
      if !smoke { m.tick(visible: self.window?.isVisible == true || self.panel != nil) }
    }
    RunLoop.main.add(timer, forMode: .common)
  }
  func verify() {
    if args.contains("--benchmark") && !args.contains("--full") {
      open(2, nil)
      exerciseEditor(window!)
      return
    }
    guard let button = item?.button, button.image?.isTemplate == false, button.title.isEmpty else {
      exit(2)
    }
    if args.contains("--benchmark") { benchmarkStart = inspectPID(getpid()).cpu }
    NSApp.activate(ignoringOtherApps: true)
    button.performClick(nil)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
      guard let p = self.panel, p.isVisible, let v = p.contentView,
        let visible = p.screen?.visibleFrame
      else { exit(3) }
      print("Panel", p.frame, "visible", visible, "fitting", v.fittingSize)
      guard visible.contains(p.frame), v.bounds.height >= v.fittingSize.height else { exit(4) }
      if args.contains("--benchmark") {
        print("Menu MiB", Double(inspectPID(getpid()).bytes) / 1_048_576)
      }
      capture(v, "actual.png")
      func expandPanel() {
        guard let expand = Probe.views.object(forKey: "expand"), expand.window === p else {
          exit(7)
        }
        clickProbe(expand, p)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
          guard self.panel == nil, self.window?.isVisible == true, nav.tab == 0 else { exit(8) }
          guard let window = self.window else { exit(5) }
          exerciseFamily(window)
        }
      }
      guard let entry = m.groups.prefix(5).first(where: { $0.manualTarget != nil }) else {
        print("No eligible running application")
        expandPanel()
        return
      }
      guard let button = Probe.views.object(forKey: ("force-" + entry.id) as NSString),
        button.window === p
      else { exit(14) }
      let original = p.frame
      clickProbe(button, p)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
        guard let cancel = Probe.views.object(forKey: "cancel-force"), cancel.window === p else {
          exit(15)
        }
        print("compact", p.frame)
        guard p.frame.height < original.height, p.frame.maxY == original.maxY else { exit(17) }
        capture(v, "force-confirm.png")
        clickProbe(cancel, p)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
          guard entry.manualTarget != nil && m.forcing.isEmpty else { exit(16) }
          guard p.frame == original else { exit(18) }
          print("Force confirmation cancelled")
          expandPanel()
        }
      }
    }
  }
}
let handler = Handler()
if preview {
  handler.show()
} else {
  handler.install()
  if smoke {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { handler.verify() }
  } else if !args.contains("--background") {
    handler.show()
  }
}
app.run()
