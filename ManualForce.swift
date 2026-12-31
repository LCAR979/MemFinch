import AppKit

extension Group {
  var manualTarget: QuitCheck? {
    guard let app = eligible, let path = app.executableURL?.path,
      let main = rows.first(where: { $0.id == app.processIdentifier }),
      main.path == path, let check = QuitCheck(app), check.born == main.born,
      let bundle = app.bundleIdentifier,
      NSRunningApplication.runningApplications(withBundleIdentifier: bundle)
        .filter({ !$0.isTerminated && $0.activationPolicy == .regular }).count == 1
    else { return nil }
    return check
  }
}

enum ManualState {
  case ready
  case waiting(String)
  case confirm(QuitCheck)
  case result(String)

  var busy: Bool {
    if case .waiting = self { return true }
    return false
  }
}

// The return value of terminate() only describes the request. Always allow time
// for the app to handle it or present a save dialog before offering force quit.
func requestManualQuit(
  request: () -> Void, exited: @escaping () -> Bool,
  finish: @escaping (Bool) -> Void,
  afterSecond: @escaping (@escaping () -> Void) -> Void = { work in
    DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
  }
) {
  request()
  func check(_ remaining: Int) {
    if exited() { return finish(true) }
    if remaining == 0 { return finish(false) }
    afterSecond { check(remaining - 1) }
  }
  check(10)
}

extension Monitor {
  func manualQuit(_ group: Group) {
    guard !preview, !manualState.busy else { return }
    if case .confirm = manualState { return }
    if platform(group.id) {
      guard group.singleMachine != nil else { return }
      manualState = .waiting(group.id)
      if smoke {
        manualState = .result(group.name + " 已退出")
        return
      }
      manualShutdown(group) { self.manualState = .result(label(group.id) + "，" + $0) }
      return
    }
    guard let target = group.manualTarget else {
      manualState = .result(group.name + " 已退出或进程已变化，已取消操作")
      return
    }
    if smoke {
      manualState = .waiting(target.path)
      requestManualQuit(
        request: {}, exited: { false },
        finish: { _ in
          self.manualState = .confirm(target)
        },
        afterSecond: { work in
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
        })
      return
    }
    quit(target, force: false)
  }

  func confirmManualForce() {
    guard case .confirm(let target) = manualState, !preview, !smoke else { return }
    quit(target, force: true)
  }

  private func quit(_ target: QuitCheck, force: Bool) {
    let name = label(target.path)
    guard !preview, !smoke, forcing.insert(target.path).inserted else {
      manualState = .result("暂时无法重复操作")
      return
    }
    manualState = .waiting(target.path)
    func finish(_ result: String) {
      forcing.remove(target.path)
      log(result)
      tick(false)
      manualState = .result(result)
    }
    let group = scan().first { $0.id == target.path }
    let current = group?.manualTarget
    guard let group, target.matches(current?.app) else {
      finish(name + " 已退出或进程已变化，已取消操作")
      return
    }
    reset(target.path)
    func report() {
      let report = ReleaseReport.inspect(group)
      let restarted = NSWorkspace.shared.runningApplications.contains {
        !$0.isTerminated && $0.bundleURL?.path == target.path && !$0.isEqual(target.app)
      }
      finish(name + (restarted ? " 已退出并重新启动" : " 已退出") + "\n" + report.detail)
    }
    if !force {
      requestManualQuit(
        request: { _ = target.app.terminate() }, exited: { target.exited },
        finish: { exited in
          if exited {
            report()
          } else if target.matches(scan().first { $0.id == target.path }?.manualTarget?.app) {
            self.reset(target.path)
            self.forcing.remove(target.path)
            self.manualState = .confirm(target)
            self.log(name + " 仍在运行，请检查保存提示")
          } else {
            finish(name + " 已退出或进程已变化，已取消操作")
          }
        })
      return
    }
    let helpers = DedicatedHelper.capture(group, root: target)
    let sent = target.force(current?.app)
    func reclaim() {
      guard sent else {
        report()
        return
      }
      let asked = helpers.filter { $0.requestStop(after: target, signal: SIGTERM) }
      guard !asked.isEmpty else {
        report()
        return
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
        for helper in asked { _ = helper.requestStop(after: target, signal: SIGKILL) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { report() }
      }
    }
    func verify(_ attempts: Int) {
      if target.exited {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { reclaim() }
      } else if !sent || attempts == 0 {
        finish(name + (sent ? " 仍在运行，未确认退出" : " 强制退出请求失败"))
      } else {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { verify(attempts - 1) }
      }
    }
    verify(12)
  }
}
