import SwiftUI

struct Editor: View {
  @Environment(\.dismiss) var dismiss
  @ObservedObject var m: Monitor
  let t: Target
  @State var minutes: String
  @State var limit: Int
  @State var timed: Bool
  @State var critical: Bool
  @State var confirm = false
  init(m: Monitor, t: Target) {
    self.m = m
    self.t = t
    let old = m.rules[t.id]
    _timed = State(initialValue: (old?.minutes ?? 30) > 0)
    _minutes = State(initialValue: String((old?.minutes ?? 0) > 0 ? old!.minutes : 30))
    _limit = State(initialValue: old?.limit ?? 2048)
    _critical = State(initialValue: old?.critical ?? false)
  }
  var validTime: Bool { !timed || (1...1440).contains(Int(minutes) ?? 0) }
  var valid: Bool { (timed || critical) && validTime }
  var rule: Rule {
    Rule(limit: limit, critical: critical, bundle: t.bundle, minutes: timed ? Int(minutes) ?? 0 : 0)
  }
  @FocusState private var typing: Bool
  private let levels = [512, 1024, 2048, 3072, 4096, 6144, 8192, 10240, 12288]
  private var index: Int { levels.firstIndex(of: limit) ?? 2 }
  func adjust(_ d: Int, timed: Bool) -> some View {
    let next = min(1441, max(0, Int(minutes) ?? 0)) + d
    return Button {
      if timed {
        minutes = String(next)
      } else if levels.indices.contains(index + d) {
        limit = levels[index + d]
      }
    } label: {
      Image(systemName: d > 0 ? "plus" : "minus").font(.system(size: 13, weight: .medium))
        .foregroundStyle(ocean).frame(width: 32, height: 32)
        .contentShape(Rectangle())
    }.buttonStyle(.plain).disabled(
      timed ? !(1...1440).contains(next) : !levels.indices.contains(index + d)
    )
    .accessibilityLabel(d > 0 ? "增加" : "减少").checked(
      (timed ? "idle-" : "memory-") + (d > 0 ? "plus" : "minus"))
  }
  func field(timed: Bool) -> some View {
    let title = timed ? "连续后台" : "内存危急"
    let enabled = timed ? $timed : $critical
    return GridRow {
      Toggle(title, isOn: enabled).toggleStyle(.checkbox).checked(title)
      VStack(alignment: .leading, spacing: 5) {
        HStack(spacing: 8) {
          adjust(-1, timed: timed)
          Spacer(minLength: 0)
          if timed {
            TextField("分钟", text: $minutes).multilineTextAlignment(.trailing)
              .textFieldStyle(.plain).font(.system(size: 18, weight: .medium, design: .rounded))
              .monospacedDigit()
              .frame(width: max(28, CGFloat(min(4, minutes.count)) * 12 + 4)).focused($typing)
              .accessibilityLabel("连续在后台的分钟数")
            Text("分钟").foregroundStyle(.secondary).padding(.trailing, 3)
          } else {
            Text("占用至少").foregroundStyle(.secondary)
            Menu {
              ForEach(levels, id: \.self) { n in Button(memory(n)) { limit = n } }
            } label: {
              Text(memory(limit)).monospacedDigit()
            }
            .menuStyle(.borderlessButton).fixedSize()
          }
          Spacer(minLength: 0)
          adjust(1, timed: timed)
        }.padding(.horizontal, 6).frame(height: 38).background(
          Color.primary.opacity(0.025), in: controlShape
        )
        .overlay(
          controlShape.strokeBorder(
            timed && !validTime
              ? warningInk
              : typing && timed ? ocean.opacity(0.48) : Color.secondary.opacity(0.24),
            lineWidth: typing && timed ? 1.4 : 1))
        if timed && !validTime {
          Text("请输入 1 到 1440 之间的整数").foregroundStyle(warningInk).font(.callout)
        }
      }.disabled(!enabled.wrappedValue).opacity(enabled.wrappedValue ? 1 : 0.55)
    }
  }
  var fields: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(timed || critical ? "满足任一条件时退出" : "请至少选择一个退出条件")
        .foregroundStyle(timed || critical ? Color.primary : warningInk)
      Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
        field(timed: true)
        field(timed: false)
      }
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      Text(label(t.id)).font(.system(size: 17, weight: .semibold)).fixedSize(
        horizontal: false, vertical: true)
      if confirm {
        Text(summary).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
        HStack {
          Spacer()
          Button("返回修改") { confirm = false }.buttonStyle(LensAction(kind: .cancel)).checked("back")
            .keyboardShortcut(.cancelAction)
          Button(m.rules[t.id] == nil ? "启用规则" : "更新规则") {
            guard !smoke, !preview, valid else { return }
            m.set(t.id, rule)
            dismiss()
          }.buttonStyle(LensAction(kind: platform(t.id) ? .primary : .destructive))
        }
      } else {
        fields
        Divider()
        HStack(spacing: 6) {
          if m.rules[t.id] != nil {
            Button("删除规则", role: .destructive) {
              guard !smoke, !preview else { return }
              m.set(t.id, nil)
              dismiss()
            }.buttonStyle(.plain).foregroundStyle(warningInk)
          }
          Spacer()
          Button("取消") { dismiss() }.buttonStyle(LensAction(kind: .cancel)).checked("cancel")
            .keyboardShortcut(.cancelAction)
          Button {
            typing = false
            confirm = true
          } label: {
            Text("下一步")
          }
          .buttonStyle(LensAction(kind: .primary)).checked("review").keyboardShortcut(
            .defaultAction
          ).disabled(!valid)
        }
      }
    }.padding(24).frame(width: 400).tint(ocean).flyoutTint(m.p).background {
      SheetGlass().allowsHitTesting(false)
    }
  }
  var summary: String {
    let condition = rule.condition + "时，"
    if platform(t.id) { return condition + "退出唯一运行的模拟设备。调试和测试会中断。" }
    let risk: String
    switch t.id {
    case devTools: risk = "可能中断小程序调试。"
    case chrome: risk = "所有窗口都会关闭，下载可能中断。"
    case codex: risk = "可能中断 Codex 任务。"
    case bluePath: risk = "可能中断所有运行中的实例。"
    default: risk = "可能中断后台任务。"
    }
    return condition + "先请求应用退出，10 秒后仍在后台运行则强制退出。未保存的内容可能丢失。" + risk
  }
}
