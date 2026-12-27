import SwiftUI

func deltaText(_ d: Int) -> String { (d > 0 ? "+" : d < 0 ? "−" : "") + memory(abs(d)) }
func timestamp(_ time: Date) -> String {
  time.formatted(.dateTime.hour().minute().second().locale(Locale(identifier: "zh_CN")))
}
func intervalText(_ start: Date, _ end: Date) -> String {
  let seconds = max(1, Int(end.timeIntervalSince(start).rounded()))
  if seconds < 60 { return "\(seconds) 秒" }
  if seconds % 60 == 0 { return "\(seconds / 60) 分钟" }
  return "\(seconds / 60) 分 \(seconds % 60) 秒"
}
struct Events: View {
  let history: [Sample]
  @Binding var all: Bool
  @Binding var selected: Date?

  var body: some View {
    let spikes = all ? [] : incidents(history)
    let records = all ? Array(history.reversed()) : spikes.map(\.at)
    let active = records.first { $0.date == selected } ?? records.first
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("近 24 小时").font(.headline)
        Text("\(records.count) 条").font(.callout).foregroundStyle(.secondary).monospacedDigit()
        Spacer()
        Menu(all ? "所有采样" : "压力升高") {
          Button("压力升高") {
            all = false
            selected = nil
          }
          Button("所有采样") {
            all = true
            selected = nil
          }
        }.menuStyle(.borderlessButton).fixedSize()
      }.frame(height: 22)
      ScrollView {
        LazyVStack(spacing: 4) {
          ForEach(records) { s in
            Button {
              selected = s.date
            } label: {
              VStack(alignment: .leading, spacing: 5) {
                HStack {
                  Circle().fill(pressureColor(s.p)).frame(width: 7, height: 7)
                  Text(
                    (Calendar.current.isDateInYesterday(s.date) ? "昨天 " : "") + timestamp(s.date)
                  ).fontWeight(.medium).monospacedDigit()
                  Spacer()
                  Text(level(s.p)).font(.callout).foregroundStyle(.secondary)
                }
                if !all, let e = spikes.first(where: { $0.id == s.date }), let c = e.changes.first,
                  c.delta > 0
                {
                  HStack {
                    Text(label(c.id)).lineLimit(1)
                    Spacer()
                    Text(deltaText(c.delta)).fixedSize()
                  }.font(.callout).foregroundStyle(.secondary)
                }
              }.padding(10).background(
                active?.date == s.date ? inset : .clear, in: RoundedRectangle(cornerRadius: 10)
              ).contentShape(Rectangle())
            }.buttonStyle(.plain).help(s.date.formatted())
          }
        }
      }.scrollIndicators(.never)
    }
  }
}
struct EventDetail: View {
  @State private var showAll = preview && args.contains("--all-apps")
  let history: [Sample]
  let all: Bool
  let selected: Date?
  var event: Incident? {
    if !all {
      let spikes = incidents(history)
      return spikes.first { $0.id == selected } ?? spikes.first
    }
    guard !history.isEmpty else { return nil }
    let i = history.firstIndex { $0.date == selected } ?? history.count - 1
    let prev =
      i > 0 && history[i].date.timeIntervalSince(history[i - 1].date) <= 90 ? history[i - 1] : nil
    return compare(prev, history[i])
  }
  var body: some View {
    if let e = event {
      let changes = e.changes.filter { showAll || $0.delta != 0 }
      let includeUnknown = showAll || e.before == nil
      VStack(alignment: .leading, spacing: 10) {
        HStack(spacing: 5) {
          if let before = e.before {
            Menu(showAll ? "全部应用" : "内存有变化") {
              Button("仅看内存有变化的应用") { showAll = false }
              Button("全部应用") { showAll = true }
            }.menuStyle(.borderlessButton).fixedSize().frame(
              maxWidth: .infinity, alignment: .leading)
            Text(intervalText(before.date, e.at.date) + "前").frame(width: 79, alignment: .trailing)
            Text("当时").frame(width: 79, alignment: .trailing)
            Text("变化 ↓").frame(width: 79, alignment: .trailing)
          } else {
            Text("应用")
            Spacer()
            Text("内存占用")
          }
        }.font(.callout).foregroundStyle(.secondary).frame(height: 22)
        Divider()
        if e.before == nil { Text("没有连续的前次记录").font(.callout).foregroundStyle(.secondary) }
        if changes.isEmpty && !includeUnknown {
          Text("可对比的应用占用未变化").foregroundStyle(.secondary).padding(.top, 8)
        } else {
          ScrollView {
            LazyVStack(spacing: 4) {
              ForEach(changes) { c in
                row(c.id, c.from, c.to, c.delta, abs(e.changes.first?.delta ?? 0))
              }
              if includeUnknown {
                ForEach(e.unpaired, id: \.self) { key in
                  row(key, e.before?.apps[key], e.at.apps[key], nil, 0, e.before != nil)
                }
              }
            }
          }.id(e.id).scrollIndicators(.never)
        }
      }
    } else {
      ContentUnavailableView("暂无压力升高记录", systemImage: "waveform.path.ecg")
    }
  }
  func row(
    _ key: String, _ from: Int?, _ to: Int?, _ diff: Int?, _ maxRise: Int,
    _ eventHasBaseline: Bool = true
  ) -> some View {
    HStack(spacing: 5) {
      Badge(key, 24)
      Text(label(key)).lineLimit(1).truncationMode(.middle).frame(
        maxWidth: .infinity, alignment: .leading
      ).help(key)
      if eventHasBaseline { Text(from.map(memory) ?? "—").frame(width: 79, alignment: .trailing) }
      Text(to.map(memory) ?? "—").frame(width: 79, alignment: .trailing)
      if eventHasBaseline {
        Text(diff.map(deltaText) ?? "—").fontWeight(.medium).foregroundStyle(
          (diff ?? 0) > 0 ? ocean : Color.secondary
        ).frame(width: 79, alignment: .trailing)
      }
    }.monospacedDigit().font(.callout).padding(.vertical, 4).background(alignment: .leading) {
      if let diff, diff > 0 && maxRise > 0 {
        GeometryReader { geo in
          RoundedRectangle(cornerRadius: 6).fill(ocean.opacity(0.09)).frame(
            width: geo.size.width * CGFloat(diff) / CGFloat(maxRise))
        }
      }
    }
  }
}
