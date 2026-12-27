import SwiftUI

struct Editor: View {
  @Environment(\.dismiss) var dismiss
  @ObservedObject var m: Monitor
  let t: Target
  @State var minutes: String
  @State var limit: Int
  @State var timed: Bool
  @State var force: Bool
  @State var confirm = false
  init(m: Monitor, t: Target) {
    self.m = m
    self.t = t
    let old = m.rules[t.id]
    _timed = State(initialValue: (old?.minutes ?? 30) > 0)
    _minutes = State(initialValue: String((old?.minutes ?? 0) > 0 ? old!.minutes : 30))
    _limit = State(initialValue: old?.limit ?? 2048)
    _force = State(initialValue: !platform(t.id) && old?.force == true)
  }
  var valid: Bool { !timed || (1...1440).contains(Int(minutes) ?? 0) }
  var action: String { platform(t.id) ? "关闭模拟设备" : force ? "强制退出" : "请求退出" }
  @FocusState private var typing: Bool
  private let levels = [512, 1024, 2048, 3072, 4096, 6144, 8192, 10240, 12288]
  private var index: Int { levels.firstIndex(of: limit) ?? 2 }
  func adjust(_ d: Int) -> some View {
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
    .accessibilityLabel(d > 0 ? "增加" : "减少").checked(d > 0 ? "plus" : "minus")
  }
  var fields: some View {
    Grid(alignment: .leading, horizontalSpacing: 21, verticalSpacing: 19) {
      GridRow {
        Text("触发条件")
        RuleChoice(value: $timed, yes: "后台闲置", no: "内存危急")
      }
      GridRow {
        Text(timed ? "闲置时间" : "占用至少")
        VStack(alignment: .leading, spacing: 5) {
          HStack(spacing: 8) {
            adjust(-1)
            Spacer(minLength: 0)
            if timed {
              TextField("分钟", text: $minutes).multilineTextAlignment(.trailing)
                .textFieldStyle(.plain).font(.system(size: 18, weight: .medium, design: .rounded))
                .monospacedDigit()
                .frame(width: max(28, CGFloat(min(4, minutes.count)) * 12 + 4)).focused($typing)
                .accessibilityLabel("闲置分钟数")
              Text("分钟").foregroundStyle(.secondary).padding(.trailing, 3)
            } else {
              Menu {
                ForEach(levels, id: \.self) { n in Button(memory(n)) { limit = n } }
              } label: {
                Text(memory(limit)).monospacedDigit()
              }
              .menuStyle(.borderlessButton).fixedSize()
            }
            Spacer(minLength: 0)
            adjust(1)
          }.padding(.horizontal, 6).frame(height: 38).background(
            Color.primary.opacity(0.025), in: controlShape
          )
          .overlay(
            controlShape.strokeBorder(
              !valid
                ? warningInk
                : typing && timed ? ocean.opacity(0.48) : Color.secondary.opacity(0.24),
              lineWidth: typing && timed ? 1.4 : 1))
          if !valid { Text("请输入 1 到 1440 之间的整数").foregroundStyle(warningInk).font(.callout) }
        }
      }
      GridRow {
        Text("执行操作")
        if platform(t.id) {
          Text(action).frame(height: 35)
        } else {
          RuleChoice(
            value: Binding(get: { !force }, set: { force = !$0 }), yes: "请求退出", no: "强制退出",
            danger: true)
        }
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
            m.set(
              t.id,
              Rule(limit: limit, force: force, bundle: t.bundle, minutes: timed ? Int(minutes)! : 0)
            )
            dismiss()
          }.buttonStyle(LensAction(kind: force ? .destructive : .primary))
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
    let condition = timed ? "后台闲置 " + minutes + " 分钟后" : "内存压力危急且后台占用达到 " + memory(limit) + " 时"
    if platform(t.id) { return condition + "，关闭唯一运行的模拟设备。调试和测试会中断。" }
    if force { return condition + "，强制退出应用。未保存的内容可能丢失。" }
    let risk: String
    switch t.id {
    case devTools: risk = "可能中断小程序调试。"
    case chrome: risk = "所有窗口都会关闭，下载可能中断。"
    case codex: risk = "可能中断 Codex 任务。"
    case bluePath: risk = "可能中断所有运行中的实例。"
    default: risk = "可能中断后台任务。"
    }
    return condition + "，请求应用退出。" + risk
  }
}
