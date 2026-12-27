import SwiftUI

let glassEnabled: Bool = {
  if #available(macOS 26.0, *) {
    return !CommandLine.arguments.contains("--flat")
      && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
  }
  return false
}()
extension View {
  @ViewBuilder func lensGlass() -> some View {
    if #available(macOS 26.0, *), glassEnabled {
      glassEffect(.regular, in: .capsule)
    } else {
      self
    }
  }
  func flyoutTint(_ pressure: Int32) -> some View {
    background {
      let shape = RoundedRectangle(cornerRadius: 24)
      if glassEnabled {
        RadialGradient(
          colors: [Color(nsColor: MemoryIcon.ink(pressure)).opacity(0.12), .clear],
          center: .topLeading, startRadius: 0, endRadius: 166
        ).clipShape(shape)
      } else {
        shape.fill(inset)
      }
    }
  }
}

struct SheetGlass: NSViewRepresentable {
  func makeNSView(context: Context) -> NSView {
    flyoutSurface(NSView(), NSSize(width: 400, height: 200))
  }
  func updateNSView(_ view: NSView, context: Context) {}
}
let controlShape = RoundedRectangle(cornerRadius: 8, style: .continuous)
let warningInk = Color(
  nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(srgbRed: 1, green: 0.58, blue: 0.55, alpha: 1)
      : NSColor(srgbRed: 0.72, green: 0.12, blue: 0.10, alpha: 1)
  })
struct LensAction: ButtonStyle {
  enum Kind { case primary, destructive, tool, cancel }
  var kind: Kind = .tool
  @Environment(\.isEnabled) private var enabled
  func makeBody(configuration: Configuration) -> some View {
    let primary = kind == .primary || kind == .destructive
    let color = kind == .destructive ? warningInk : ocean
    return configuration.label.font(
      .system(size: kind == .tool ? 12 : 13, weight: primary ? .semibold : .medium)
    )
    .foregroundStyle(kind == .cancel ? Color.primary : color)
    .padding(.horizontal, primary ? 16 : 12).frame(height: kind == .tool ? 29 : 33)
    .background {
      if kind != .cancel {
        controlShape.fill(color.opacity(primary ? 0.14 : 0.065)).overlay(
          controlShape.strokeBorder(color.opacity(primary ? 0.30 : 0.18), lineWidth: 0.8))
      }
    }.contentShape(controlShape).opacity(enabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
  }
}

struct RuleChoice: View {
  @Binding var value: Bool
  let yes: String, no: String
  var danger = false
  var body: some View {
    HStack(spacing: 8) {
      ForEach([true, false], id: \.self) { flag in
        let selected = value == flag
        let tone = danger && !flag ? warningInk : ocean
        Button {
          value = flag
        } label: {
          Text(flag ? yes : no).fontWeight(selected ? .semibold : .regular).frame(
            maxWidth: .infinity
          ).frame(height: 35)
            .foregroundStyle(selected ? tone : Color.primary)
            .background(
              selected ? tone.opacity(0.12) : Color.primary.opacity(0.025),
              in: controlShape
            )
            .overlay(
              controlShape.strokeBorder(
                selected ? tone.opacity(0.42) : Color.secondary.opacity(0.19), lineWidth: 1)
            )
            .contentShape(controlShape)
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
          .checked(flag ? yes : no)
      }
    }
  }
}
