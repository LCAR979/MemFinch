import SwiftUI

func pressureColor(_ p: Int32) -> Color {
  p == 4 ? .red : p == 2 ? .orange : p == 1 ? .green : .gray
}
let bluePath = "/Applications/BlueStacks.app"
func platform(_ id: String) -> Bool { id == "sim" || id == "android" }
func label(_ id: String) -> String {
  switch id {
  case "sim": return "iOS 模拟器"
  case "android": return "Android 模拟器"
  default: return Group(id: id, rows: []).name
  }
}
struct Target: Identifiable {
  let id: String, bundle: String
  init(_ id: String, _ bundle: String) {
    self.id = id
    self.bundle = bundle
  }
}
func target(_ g: Group) -> Target? {
  if platform(g.id) { return Target(g.id, g.id) }
  guard let bid = g.eligible?.bundleIdentifier else { return nil }
  return Target(g.id, bid)
}
struct Amount: View {
  let n: Int
  init(_ n: Int) { self.n = n }
  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 4) {
      Text(n >= 1024 ? String(format: "%.2f", Double(n) / 1024) : String(n)).monospacedDigit()
        .frame(width: 43, alignment: .trailing)
      Text(n >= 1024 ? "GiB" : "MiB").foregroundStyle(.secondary).frame(
        width: 25, alignment: .trailing)
    }.fixedSize()
  }
}
final class Navigation: ObservableObject {
  @Published var tab = 0
  @Published var selected: String?
  @Published var query = ""
}
struct Panel: View {
  @ObservedObject var m: Monitor
  @ObservedObject var nav: Navigation
  @State var editing: Target?
  @State var all = false
  @State var eventTime: Date?
  var matches: [Group] {
    let q = nav.query
    return m.groups.filter { g in
      q.isEmpty || label(g.id).localizedCaseInsensitiveContains(q)
        || g.rows.contains { $0.name.localizedCaseInsensitiveContains(q) || String($0.id) == q }
    }
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 37) {
        HStack(spacing: 2) {
          ForEach(0..<3, id: \.self) { index in
            Button {
              nav.tab = index
            } label: {
              Label(
                ["实时", "历史", "规则"][index],
                systemImage: ["waveform.path.ecg", "clock", "slider.horizontal.3"][index]
              )
              .font(.callout.weight(.medium)).frame(maxWidth: .infinity).frame(height: 28)
              .foregroundStyle(nav.tab == index ? ocean : .secondary)
              .background(
                nav.tab == index ? ocean.opacity(0.1) : Color.clear, in: Capsule(style: .circular)
              )
              .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(nav.tab == index ? .isSelected : [])
          }
        }.padding(3).frame(width: 236).lensGlass()
        if nav.tab == 0 {
          Summary(m: m).padding(.trailing, 8)
        } else {
          Spacer()
        }
      }.padding(.horizontal, 14).frame(height: 56).background(
        LinearGradient(
          colors: [ocean.opacity(0.13), Color.teal.opacity(0.055), .clear], startPoint: .topLeading,
          endPoint: .trailing))
      Divider()
      if !m.error.isEmpty { Text(m.error).foregroundStyle(warningInk) }
      HStack(spacing: 0) {
        if nav.tab != 2 {
          VStack(alignment: .leading, spacing: 12) {
            if nav.tab == 0 {
              HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索应用、进程或 PID", text: $nav.query).textFieldStyle(.plain)
                if !nav.query.isEmpty {
                  Button {
                    nav.query = ""
                  } label: {
                    Image(systemName: "xmark.circle.fill")
                  }.buttonStyle(.plain)
                }
              }.padding(.horizontal, 10).frame(height: 31).background(
                inset, in: controlShape
              ).overlay(
                controlShape.strokeBorder(
                  Color.secondary.opacity(0.15), lineWidth: 0.8))
              ranking
            } else if nav.tab == 1 {
              Events(history: m.history, all: $all, selected: $eventTime)
            }
          }.padding(14).frame(width: 264).frame(maxHeight: .infinity).background(
            Color.secondary.opacity(0.055))
          Divider()
        }
        VStack(alignment: .leading, spacing: 14) {
          switch nav.tab {
          case 1: EventDetail(history: m.history, all: all, selected: eventTime)
          case 2: rules
          default:
            if let g = matches.first(where: { $0.id == nav.selected }) ?? matches.first {
              details(g).id(g.id)
            } else {
              ContentUnavailableView("没有匹配项", systemImage: "magnifyingglass")
            }
          }
        }.padding(.horizontal, 22).padding(.top, nav.tab == 0 ? 22 : 14).padding(
          .bottom, nav.tab == 2 ? 12 : 22
        ).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
          .background(inset)
      }
    }.frame(minWidth: 744, minHeight: 498)
      .sheet(item: $editing) { t in Editor(m: m, t: t).presentationBackground(.clear) }
      .environment(\.locale, Locale(identifier: "zh_CN"))
  }
  var ranking: some View {
    let list = matches
    let current = list.contains(where: { $0.id == nav.selected }) ? nav.selected : list.first?.id
    return ScrollView {
      LazyVStack(spacing: 2) {
        ForEach(list) { g in
          Button {
            nav.selected = g.id
          } label: {
            Ranking(group: g).padding(8)
              .background(
                current == g.id ? ocean.opacity(0.105) : .clear,
                in: RoundedRectangle(cornerRadius: 9)
              )
              .overlay(
                RoundedRectangle(cornerRadius: 9).strokeBorder(
                  current == g.id ? ocean.opacity(0.16) : .clear))
          }.buttonStyle(.plain).help(g.id)
        }
      }
    }.scrollIndicators(.never)
  }
  func details(_ g: Group) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 10) {
        Badge(g.id, 38)
        VStack(alignment: .leading, spacing: 3) {
          Text(label(g.id)).font(.title2.bold()).lineLimit(1).truncationMode(.middle).help(g.id)
          Text("\(g.rows.count) 个进程").foregroundStyle(.secondary)
        }
        Spacer()
        if let t = target(g) {
          Button {
            editing = t
          } label: {
            Text(m.rules[g.id] == nil ? "添加规则" : "编辑规则")
          }.buttonStyle(LensAction()).fixedSize()
        }
      }
      Trend(g: g, samples: m.history)

      HStack {
        Text("进程与用途")
        Spacer()
        Text("内存占用")
      }.font(.callout.weight(.medium)).foregroundStyle(.secondary)
      ScrollView {
        LazyVStack(spacing: 10) {
          ForEach(g.families) { family in
            ProcessLine(family: family, query: nav.query)
            Divider()
          }
        }
      }.scrollIndicators(.never)
    }
  }
  var rules: some View {
    let saved = m.rules.keys.sorted().compactMap { id in m.rules[id].map { Target(id, $0.bundle) } }
    let running = m.groups.compactMap(target).sorted {
      label($0.id).localizedStandardCompare(label($1.id)) == .orderedAscending
    }
    var seen = Set<String>()
    let items =
      (saved + pinned.filter { !platform($0.id) } + pinned.filter { platform($0.id) } + running)
      .filter { seen.insert($0.id).inserted }
    return ScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        ForEach(items) { t in
          let r = m.rules[t.id]
          HStack(spacing: 12) {
            Badge(t.id, 30)
            Text(label(t.id)).fontWeight(.medium).lineLimit(1).truncationMode(.middle).help(t.id)
            Spacer(minLength: 6)
            if let r {
              Text(ruleDetail(t.id, r)).font(.callout).foregroundStyle(.secondary).fixedSize()
            }
            Button(r == nil ? "添加规则" : "编辑规则") { editing = t }
              .buttonStyle(RuleListAction()).checked("edit-" + t.id).fixedSize()
          }.padding(.vertical, 7)
          if t.id != items.last?.id { Divider().padding(.leading, 42) }
        }
        if !m.events.isEmpty {
          Divider().padding(.top, 14)
          Text("最近操作").font(.headline).padding(.top, 12).padding(.bottom, 4)
          ForEach(m.events.indices, id: \.self) { i in
            ActionRow(raw: m.events[i], items: items)
            if i + 1 < m.events.count { Divider().padding(.leading, 42) }
          }
        }
      }
    }
  }
  func ruleDetail(_ id: String, _ r: Rule?) -> String {
    if let r {
      let action = platform(id) ? "关闭设备" : r.force ? "强制退出" : "请求退出"
      let trigger = r.minutes > 0 ? "闲置 \(r.minutes) 分钟" : "危急且占用 ≥ " + memory(r.limit)
      let elapsed = r.minutes > 0 ? m.elapsed[id].map { "，已计 \($0/60) 分钟" } ?? "" : ""
      return trigger + "后" + action + elapsed
    }
    return "未设置"
  }
}

struct ProcessLine: View {
  let family: ProcessFamily
  let query: String
  @State private var expanded = false
  var body: some View {
    let row = family.members[0]
    let many = family.members.count > 1
    let match = !query.isEmpty && family.members.contains { String($0.id) == query }
    let showing = expanded || match
    let line =
      VStack(alignment: .leading, spacing: 5) {
        HStack(spacing: 6) {
          Text(row.name).lineLimit(1).truncationMode(.middle).fontWeight(.medium)
          if many {
            Text("×" + String(family.members.count)).monospacedDigit().foregroundStyle(ocean)
              .fixedSize()
            Image(systemName: showing ? "chevron.down" : "chevron.right").font(.caption.bold())
              .foregroundStyle(.secondary)
          }
          Spacer(minLength: 4)
          Amount(family.total)
        }
        HStack(spacing: 8) {
          if !many { Text("PID " + String(row.id)).monospacedDigit() }
          Text(row.role)
        }.font(.callout).foregroundStyle(.secondary)
      }.contentShape(Rectangle()).help(many ? family.id : row.path + "\n父进程 " + String(row.parent))
    if many && !match {
      Button {
        expanded.toggle()
      } label: {
        line
      }
      .buttonStyle(.plain).accessibilityValue(expanded ? "已展开" : "已折叠")
      .checked("family-" + family.id)
    } else {
      line
    }
    if many && showing {
      ForEach(family.members) { item in
        HStack {
          Text("PID " + String(item.id)).monospacedDigit().foregroundStyle(
            String(item.id) == query ? ocean : Color.secondary)
          Spacer()
          Amount(item.size)
        }.font(.callout).padding(.leading, 16).help("父进程 " + String(item.parent)).checked(
          "member-" + String(item.id))
      }
    }
  }
}

struct ActionRecord {
  let time: String
  let subject: String
  let status: String
  let amount: String
  let note: String
  static let legacy: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_GB")
    f.dateFormat = "dd/MM/yyyy, HH:mm"
    return f
  }()
  init(_ raw: String) {
    let parts = raw.range(of: "  ")
    let stamp = parts.map { String(raw[..<$0.lowerBound]) } ?? ""
    let content = parts.map { String(raw[$0.upperBound...]) } ?? raw
    let lines = content.components(separatedBy: "\n")
    let first = lines[0]
    if let date = (try? Date(stamp, strategy: Date.FormatStyle(date: .numeric, time: .shortened)))
      ?? Self.legacy.date(from: stamp)
    {
      let c = Calendar.current.dateComponents([.month, .day, .hour, .minute], from: date)
      let clock = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
      time =
        Calendar.current.isDateInToday(date) ? clock : "\(c.month ?? 0)月\(c.day ?? 0)日 " + clock
    } else {
      time = stamp
    }
    let suffixes = [
      " 已退出并重新启动", " 主进程已退出", " 原进程已退出", " 已退出", " 强制退出请求失败", " 仍在运行，未确认退出", " 仍在运行，请检查保存提示",
      " 已退出或进程已变化，已取消操作",
    ]
    if let suffix = suffixes.first(where: { first.hasSuffix($0) }) {
      subject = String(first.dropLast(suffix.count))
      status = suffix.contains("进程已退出") ? "已退出" : String(suffix.dropFirst())
    } else {
      subject = first
      status = ""
    }
    amount = lines.count > 1 ? lines[1] : ""
    note = lines.dropFirst(2).filter { !["未发现残留进程", "相关进程均已退出"].contains($0) }.joined(
      separator: "\n")
  }
}
struct ActionRow: View {
  let raw: String
  let items: [Target]
  var body: some View {
    let r = ActionRecord(raw)
    let item = items.first { label($0.id) == r.subject }
    HStack(spacing: 12) {
      if let item { Badge(item.id, 30) } else { Color.clear.frame(width: 30, height: 30) }
      VStack(alignment: .leading, spacing: 4) {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
          Text(r.subject).fontWeight(.medium).lineLimit(2).truncationMode(.middle)
          if !r.status.isEmpty {
            Text(r.status).foregroundStyle(r.status.contains("失败") ? warningInk : .secondary)
          }
          Spacer(minLength: 4)
          Text(r.time).font(.callout).monospacedDigit().foregroundStyle(.secondary)
          if !r.amount.isEmpty {
            if r.amount.hasPrefix("估计释放 ") {
              HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text("约释放").foregroundStyle(.secondary).font(.callout)
                Text(String(r.amount.dropFirst("估计释放 ".count))).fontWeight(.semibold)
                  .monospacedDigit()
              }.fixedSize().frame(minWidth: 130, alignment: .trailing)
            } else {
              Text(r.amount).font(.callout).foregroundStyle(.secondary)
            }
          }
        }
        if !r.note.isEmpty { Text(r.note).font(.callout).foregroundStyle(.secondary) }
      }
    }.padding(.vertical, 8).help(raw)
  }
}

struct RuleListAction: ButtonStyle {
  @State private var hovering = false
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.callout.weight(.medium))
      .foregroundStyle(hovering ? ocean : Color.primary.opacity(0.78))
      .frame(width: 72, height: 29)
      .background(controlShape.fill(hovering ? ocean.opacity(0.08) : Color.clear))
      .overlay(
        controlShape.strokeBorder(
          hovering ? ocean.opacity(0.32) : Color.secondary.opacity(0.22), lineWidth: 0.8)
      )
      .contentShape(controlShape).onHover { hovering = $0 }.opacity(
        configuration.isPressed ? 0.55 : 1)
  }
}
