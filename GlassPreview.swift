import SwiftUI

// Preview the same AppKit material against a local test pattern, without capturing the desktop.
func flyoutSurface(_ host: NSView, _ size: NSSize) -> NSView {
  if let menu = host as? NSHostingView<Quick> { menu.sizingOptions = [] }
  if #available(macOS 26.0, *), glassEnabled {
    let glass = NSGlassEffectView(frame: NSRect(origin: .zero, size: size))
    glass.style = .regular
    glass.cornerRadius = 24
    host.frame = glass.bounds
    host.autoresizingMask = [.width, .height]
    glass.contentView = host
    return glass
  }
  return host
}
func menuHost(_ monitor: Monitor, _ panel: NSPanel, open: @escaping (Int, String?) -> Void)
  -> NSHostingView<Quick>
{
  let view = Quick(m: monitor, open: open) { [weak panel] height in
    DispatchQueue.main.async { [weak panel] in
      guard let panel, panel.isVisible, height > 0, panel.frame.height != height else { return }
      var frame = panel.frame
      frame.origin.y = frame.maxY - height
      frame.size.height = height
      panel.setFrame(frame, display: true)
      panel.invalidateShadow()
    }
  }
  let host = NSHostingView(rootView: view)
  return host
}
struct GlassPreview: NSViewRepresentable {
  let quick: Quick
  func makeNSView(context: Context) -> NSView {
    let backdrop = ZStack {
      LinearGradient(
        colors: [
          Color(red: 0.27, green: 0.29, blue: 0.68), Color(red: 0.69, green: 0.83, blue: 1),
          Color(red: 0.15, green: 0.69, blue: 0.77),
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
      Ellipse().fill(
        LinearGradient(
          colors: [
            Color(red: 1, green: 0.69, blue: 0.48), Color(red: 0.88, green: 0.36, blue: 0.61),
          ], startPoint: .leading, endPoint: .trailing)
      ).frame(width: 415, height: 142).rotationEffect(.degrees(-39)).offset(x: -98, y: -66)
      Ellipse().fill(
        LinearGradient(
          colors: [
            Color(red: 0.49, green: 0.87, blue: 1), Color(red: 0.17, green: 0.24, blue: 0.83),
          ], startPoint: .topLeading, endPoint: .bottom)
      ).frame(width: 534, height: 209).rotationEffect(.degrees(-32)).offset(x: 120, y: 104)
    }.frame(width: 394, height: 343).clipped()
    let base = NSView(frame: NSRect(x: 0, y: 0, width: 394, height: 343))
    let image = NSHostingView(rootView: backdrop)
    image.frame = base.bounds
    base.addSubview(image)
    let host = NSHostingView(rootView: quick)
    let glass = flyoutSurface(host, host.fittingSize)
    glass.frame.origin = NSPoint(
      x: (394 - glass.frame.width) / 2, y: (343 - glass.frame.height) / 2)
    glass.wantsLayer = true
    glass.shadow = NSShadow()
    base.addSubview(glass)
    return base
  }
  func updateNSView(_ nsView: NSView, context: Context) {}
}
