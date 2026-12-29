import SwiftUI

// The same DIMM outline, contact gap and chip remain visible at every level.
// Draw in points so AppKit can rasterize at the current display scale.
enum MemoryIcon {
  static let states: [Int32] = [1, 2, 4, 0]
  private static let images = Dictionary(uniqueKeysWithValues: states.map { ($0, draw($0)) })
  static func image(_ p: Int32) -> NSImage { images[p] ?? images[0]! }

  static func ink(_ p: Int32) -> NSColor {
    switch p {
    case 1: return NSColor(srgbRed: 0.05, green: 0.72, blue: 0.36, alpha: 1)
    case 2: return NSColor(srgbRed: 0.97, green: 0.59, blue: 0.04, alpha: 1)
    case 4: return NSColor(srgbRed: 0.96, green: 0.21, blue: 0.24, alpha: 1)
    default: return .systemGray
    }
  }
  private static func draw(_ p: Int32) -> NSImage {
    let image = NSImage(size: NSSize(width: 18, height: 14), flipped: false) { _ in
      guard let c = NSGraphicsContext.current?.cgContext else { return false }
      c.saveGState()
      defer { c.restoreGState() }
      func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) {
        c.addPath(
          CGPath(
            roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r,
            transform: nil))
        c.fillPath()
      }
      c.setFillColor(ink(p).cgColor)
      box(0, 3, 18, 10, 2)
      for x: CGFloat in [2, 4.5, 7, 11.5, 14] { box(x, 1, 1.5, 3, 0.45) }
      c.setBlendMode(.clear)
      box(2, 5.5, 3.5, 5, 0.7)
      if p == 0 {
        box(8, 7.25, 7, 1.5, 0.7)
      } else {
        box(7.25, 5.5, 3.5, 5, 0.7)
        if p == 1 {
          box(12.5, 5.5, 3.5, 5, 0.7)
        } else if p == 2 {
          box(12.5, 5.5, 3.5, 2, 0.7)
        } else {
          box(13, 7.5, 2, 4, 0.8)
          box(13, 4.5, 2, 2, 1)
        }
      }
      return true
    }
    image.isTemplate = false
    image.accessibilityDescription = "内存压力" + level(p)
    return image
  }
}
struct IconPreview: View {
  var body: some View {
    VStack(spacing: 0) {
      ForEach([false, true], id: \.self) { dark in
        HStack(spacing: 20) {
          ForEach(MemoryIcon.states, id: \.self) { p in
            Image(nsImage: MemoryIcon.image(p)).renderingMode(.original)
          }
        }.padding(.horizontal, 14).frame(height: 30).foregroundStyle(dark ? Color.white : .black)
          .background(dark ? Color.black : .white)
      }
    }
  }
}
