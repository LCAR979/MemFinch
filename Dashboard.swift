import SwiftUI

let devTools = "/Applications/wechatwebdevtools.app"
let chrome = "/Applications/Google Chrome.app"
let codex = "/Applications/ChatGPT.app"
let pinned: [Target] =
  ["sim", "android"].map { Target($0, $0) }
  + [bluePath, devTools, chrome, codex].compactMap { path in
    guard let bundle = Bundle(path: path)?.bundleIdentifier else { return nil }
    return Target(path, bundle)
  }
let ocean = Color(
  nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(srgbRed: 0.40, green: 0.77, blue: 1, alpha: 1)
      : NSColor(srgbRed: 0.025, green: 0.38, blue: 0.69, alpha: 1)
  })
let liveSpan: TimeInterval = 3600
struct LiveAxis: View {
  var body: some View {
    HStack {
      Text("1 小时前")
      Spacer()
      Text("现在")
    }.font(.caption).foregroundStyle(.secondary)
  }
}
let inset = Color(nsColor: .controlBackgroundColor)
struct Badge: View {
  let id: String
  let size: CGFloat
  init(_ id: String, _ size: CGFloat = 28) {
    self.id = id
    self.size = size
  }
  @ViewBuilder var body: some View {
    if id.hasSuffix(".app") && id.hasPrefix("/") {
      Image(nsImage: NSWorkspace.shared.icon(forFile: id)).resizable().interpolation(.high).frame(
        width: size, height: size)
    } else {
      let shade: Color = id == "android" ? .green : id == "sim" ? .blue : .secondary
      Image(systemName: platform(id) ? "iphone" : "cpu").font(
        .system(size: size * 0.52, weight: .medium)
      ).foregroundStyle(shade).frame(width: size * 0.82, height: size * 0.82).background(
        shade.opacity(0.12), in: RoundedRectangle(cornerRadius: size * 0.2)
      ).frame(width: size, height: size)
    }
  }
}
struct Strip: View {
  let samples: [Sample]
  let now: Date
  var body: some View {
    let start = now.addingTimeInterval(-liveSpan)
    let points = Array(samples.suffix(whileAfter: start))
    Canvas { ctx, s in
      for (i, row) in points.enumerated() {
        let from = row.date.timeIntervalSince(start) / liveSpan * s.width
        let until = min(
          i + 1 < points.count ? points[i + 1].date : now, row.date.addingTimeInterval(80))
        let end = until.timeIntervalSince(start) / liveSpan * s.width
        if end >= from {
          ctx.fill(
            Path(CGRect(x: from, y: 0, width: max(1, end - from + 0.5), height: s.height)),
            with: .color(Color(nsColor: MemoryIcon.ink(row.p))))
        }
      }
    }.frame(height: 5).background(Color.secondary.opacity(0.13)).clipShape(Capsule())
      .accessibilityLabel("近一小时内存压力，灰色为无记录")
  }
}
extension Array where Element == Sample {
  func suffix(whileAfter start: Date) -> ArraySlice<Sample> {
    var i = count
    while i > 0 && self[i - 1].date >= start { i -= 1 }
    return self[i...]
  }
}
struct SystemAmounts: View {
  let m: Monitor
  let compact: Bool
  var body: some View {
    let swap = compact ? String(format: "%.1f GiB", Double(m.swap) / 1024) : memory(m.swap)
    let hint = m.usageLabel + "，交换空间 " + memory(m.swap)
    HStack(alignment: .firstTextBaseline, spacing: compact ? 12 : 20) {
      VStack(alignment: .leading, spacing: 3) {
        if !compact { Text("系统内存").font(.caption).foregroundStyle(.secondary) }
        HStack(alignment: .firstTextBaseline, spacing: 3) {
          Text(m.usedText).fontWeight(.semibold)
          Text("/ " + m.totalText).foregroundStyle(.secondary)
        }
      }
      VStack(alignment: .leading, spacing: 3) {
        if !compact { Text("交换空间").font(.caption).foregroundStyle(.secondary) }
        Text(swap).foregroundStyle(compact ? Color.secondary : Color.primary)
      }
    }.font(compact ? .callout : .body).monospacedDigit().fixedSize()
      .help(hint).accessibilityElement(children: .ignore).accessibilityLabel(hint)
  }
}

struct Summary: View {
  @ObservedObject var m: Monitor
  var body: some View {
    HStack(spacing: 16) {
      HStack(spacing: 10) {
        Image(nsImage: MemoryIcon.image(m.p))
        VStack(spacing: 5) {
          Strip(samples: m.history, now: Date())
          LiveAxis()
        }
      }.help("内存压力" + level(m.p) + "，灰色为未记录时段")
        .accessibilityElement(children: .ignore).accessibilityLabel("内存压力" + level(m.p))
      SystemAmounts(m: m, compact: false)
    }
  }
}
struct Ranking: View {
  let group: Group
  var body: some View {
    HStack(spacing: 7) {
      Badge(group.id, 23)
      Text(label(group.id)).lineLimit(1).truncationMode(.middle)
      Spacer(minLength: 0)
      Amount(group.size).font(.callout)
    }.contentShape(Rectangle())
  }
}
struct Quick: View {
  @ObservedObject var m: Monitor
  let open: (Int, String?) -> Void
  var resize: (CGFloat) -> Void = { _ in }
  @State private var hover: String?
  var body: some View {
    ZStack {
      if case .confirm(let target) = m.manualState {
        confirmation(target)
      } else {
        list
      }
    }.frame(width: 332).fixedSize(horizontal: false, vertical: true).flyoutTint(m.p)
      .onGeometryChange(for: CGFloat.self) {
        ceil($0.size.height)
      } action: {
        resize($0)
      }
  }

  func confirmation(_ target: QuitCheck) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("强制退出" + label(target.path) + "？").font(.title3.bold()).lineLimit(2).truncationMode(
        .middle)
      Text("应用在 10 秒后仍未退出。请先检查保存提示，强制退出可能丢失未保存的内容。")
        .fixedSize(horizontal: false, vertical: true)
      HStack {
        Spacer()
        Button("取消") { m.manualState = .ready }.buttonStyle(LensAction(kind: .cancel)).checked(
          "cancel-force")
        Button("强制退出") { m.confirmManualForce() }
          .buttonStyle(LensAction(kind: .destructive)).disabled(smoke || preview)
      }
    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(
      .vertical, 17)
  }

  var usageHeader: some View {
    let hint = m.usageLabel + "，内存压力" + level(m.p) + "，查看历史"
    return Button {
      open(1, nil)
    } label: {
      HStack(spacing: 10) {
        Image(nsImage: MemoryIcon.image(m.p))
        Strip(samples: m.history, now: Date())
      }.frame(height: 28).contentShape(Rectangle())
    }.buttonStyle(.plain).help(hint).accessibilityLabel(hint)
      .padding(.leading, 19).padding(.trailing, 16).padding(.top, 12).padding(.bottom, 6)
  }

  var list: some View {
    VStack(spacing: 0) {
      usageHeader
      ForEach(m.groups.prefix(5)) { g in
        let canQuit = platform(g.id) ? g.singleMachine != nil : g.manualTarget != nil
        let unavailable = platform(g.id) ? "仅支持关闭唯一运行的模拟设备" : "无法确认第三方应用的主进程"
        let action = (platform(g.id) ? "关闭" : "退出") + label(g.id)
        HStack(spacing: 4) {
          Button {
            open(0, g.id)
          } label: {
            HStack(spacing: 6) {
              Badge(g.id, 22)
              Text(label(g.id)).lineLimit(1).truncationMode(.middle)
              Spacer(minLength: 0)
              if let s = m.history.last(where: { $0.date.timeIntervalSinceNow <= -120 }),
                s.date.timeIntervalSinceNow > -240, let n = s.apps[g.id], g.size - n >= 128
              {
                Text(deltaText(g.size - n)).font(.caption2).foregroundStyle(ocean).fixedSize()
              }
              Amount(g.size).font(.callout.weight(.medium))
            }.frame(height: 33).contentShape(Rectangle())
          }.buttonStyle(.plain)
          Button {
            m.manualQuit(g)
          } label: {
            Image(systemName: "xmark.circle").font(.system(size: 14)).frame(width: 26, height: 30)
              .contentShape(Rectangle())
          }.buttonStyle(.plain).foregroundStyle(
            canQuit ? Color.secondary : Color.secondary.opacity(0.35)
          )
          .disabled(!canQuit || m.manualState.busy || m.forcing.contains(g.id))
          .help(canQuit ? action : unavailable)
          .accessibilityLabel(action).checked("quit-" + g.id)
        }.padding(.leading, 8).padding(.trailing, 3)
          .background(hover == g.id ? Color.secondary.opacity(0.105) : .clear, in: controlShape)
          .onHover { inside in hover = inside ? g.id : nil }.padding(.horizontal, 8)
      }
      if case .waiting(let id) = m.manualState {
        HStack {
          ProgressView().controlSize(.small)
          Text("正在退出" + label(id) + "…").lineLimit(1).truncationMode(.middle)
          Spacer()
        }.padding(.horizontal, 16).padding(.top, 7).checked("quit-waiting")
      } else if case .result(let message) = m.manualState {
        HStack(alignment: .top) {
          QuitResult(message: message)
          Spacer(minLength: 0)
          Button { m.manualState = .ready } label: {
            Image(systemName: "xmark").frame(width: 26, height: 22)
          }.buttonStyle(.plain).accessibilityLabel("收起退出结果").checked("dismiss-result")
        }.padding(.leading, 16).padding(.trailing, 11).padding(.top, 7)
      }
      Divider().padding(.horizontal, 16).padding(.top, 7)
      HStack(spacing: 10) {
        SystemAmounts(m: m, compact: true)
        Spacer(minLength: 0)
        Button {
          open(0, nil)
        } label: {
          Image(systemName: "waveform.path.ecg").font(.system(size: 15, weight: .medium)).frame(
            width: 28, height: 28
          ).contentShape(Rectangle())
        }.help("查看实时图表").accessibilityLabel("查看实时图表").checked("expand")
        Button {
          open(2, nil)
        } label: {
          Image(systemName: "slider.horizontal.3").frame(width: 28, height: 28).contentShape(
            Rectangle())
        }.help("规则").accessibilityLabel("规则").checked("rules")
        Button(action: { AboutWindow.shared.present() }) {
          Image(systemName: "info.circle").frame(width: 28, height: 28).contentShape(Rectangle())
        }.help("关于 MemFinch").accessibilityLabel("关于 MemFinch")
        Button {
          NSApp.terminate(nil)
        } label: {
          Image(systemName: "power").frame(width: 28, height: 28).contentShape(Rectangle())
        }.help("退出内存透镜").accessibilityLabel("退出内存透镜")
      }.buttonStyle(.plain).padding(.leading, 19).padding(.trailing, 14).frame(height: 41).padding(
        .bottom, 3)
    }
  }
}
struct Trend: View {
  let g: Group
  let samples: [Sample]
  var body: some View {
    let now = Date()
    let rows = samples.suffix(whileAfter: now.addingTimeInterval(-liveSpan))
    let values = rows.compactMap { $0.apps[g.id] }
    let start = now.addingTimeInterval(-liveSpan)
    let peak = max(g.size, values.max() ?? 0)
    let delta = g.size - (values.first ?? g.size)
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .firstTextBaseline, spacing: 10) {
        Text(memory(g.size)).font(.system(size: 23, weight: .semibold, design: .rounded))
          .foregroundStyle(ocean)
        if values.count > 1 {
          Text(deltaText(delta)).font(.callout.weight(.medium)).foregroundStyle(.secondary)
          Spacer()
          Text("峰值 " + memory(peak)).font(.callout).foregroundStyle(.secondary)
        } else {
          Spacer()
        }
      }.monospacedDigit()
      if values.count > 1 {
        Canvas { ctx, s in
          let lower = Double(min(values.min() ?? g.size, g.size))
          let span = max(64, Double(peak) - lower)
          let floor = max(0, lower - span * 0.18)
          let range = max(64, Double(peak) - floor) * 1.14
          var prev: CGPoint?
          var lastDate: Date?
          let seconds = liveSpan
          func point(_ date: Date, _ n: Int) -> CGPoint {
            CGPoint(
              x: 2 + date.timeIntervalSince(start) / seconds * (s.width - 5),
              y: s.height * (1 - (Double(n) - floor) / range))
          }
          for a in [0.25, 0.5, 0.75] {
            var line = Path()
            line.move(to: CGPoint(x: 0, y: s.height * a))
            line.addLine(to: CGPoint(x: s.width, y: s.height * a))
            ctx.stroke(
              line, with: .color(.secondary.opacity(0.2)),
              style: StrokeStyle(lineWidth: 0.6, dash: [3, 4]))
          }
          var path = Path()
          var origin: CGPoint?
          func finish() {
            guard let first = origin, let end = prev else { return }
            var area = path
            area.addLine(to: CGPoint(x: end.x, y: s.height))
            area.addLine(to: CGPoint(x: first.x, y: s.height))
            area.closeSubpath()
            ctx.fill(
              area,
              with: .linearGradient(
                Gradient(colors: [ocean.opacity(0.22), ocean.opacity(0.01)]), startPoint: .zero,
                endPoint: CGPoint(x: 0, y: s.height)))
            ctx.stroke(
              path, with: .color(ocean),
              style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            path = Path()
            origin = nil
            prev = nil
          }
          func add(_ date: Date, _ value: Int) {
            let p = point(date, value)
            if let lastDate, date.timeIntervalSince(lastDate) > 90 { finish() }
            if origin == nil {
              path.move(to: p)
              origin = p
            } else {
              path.addLine(to: p)
            }
            prev = p
            lastDate = date
          }
          for row in rows {
            if let value = row.apps[g.id] { add(row.date, value) } else { finish() }
          }
          add(now, g.size)
          finish()
          let end = point(now, g.size)
          ctx.fill(
            Path(ellipseIn: CGRect(x: end.x - 3, y: end.y - 3, width: 6, height: 6)),
            with: .color(ocean))
        }.frame(minHeight: 42, idealHeight: 58, maxHeight: 68)
        LiveAxis()
      } else {
        Text("正在积累趋势数据").foregroundStyle(.secondary).font(.callout)
      }
    }.padding(15).background(
      LinearGradient(
        colors: [ocean.opacity(0.058), Color.teal.opacity(0.035)], startPoint: .topLeading,
        endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 15)
    )
    .help("最近一小时内的占用变化，缺少记录时留空。进程合计含压缩内存，可能超过物理内存。")
  }
}

struct QuitResult: View {
  let message: String
  var body: some View {
    let lines = message.components(separatedBy: "\n")
    VStack(alignment: .leading, spacing: 7) {
      Text(lines[0]).font(.headline).lineLimit(2).truncationMode(.middle)
      if lines.count > 1 { Text(lines[1]).font(.title3.weight(.semibold)).monospacedDigit() }
      if lines.count > 2 { Text(lines[2]).foregroundStyle(.secondary).monospacedDigit() }
    }
  }
}
