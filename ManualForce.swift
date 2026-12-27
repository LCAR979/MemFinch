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

extension Monitor {
  func manualForce(_ target: QuitCheck, completion: @escaping (String) -> Void) {
    let name = label(target.path)
    guard !preview, !smoke, forcing.insert(target.path).inserted else {
      completion("暂时无法重复操作")
      return
    }
    func finish(_ result: String) {
      forcing.remove(target.path)
      log(result)
      tick(false)
      completion(result)
    }
    let group = scan().first { $0.id == target.path }
    let current = group?.manualTarget
    guard let group, target.matches(current?.app) else {
      finish(name + " 已退出或进程已变化，已取消操作")
      return
    }
    let helpers = DedicatedHelper.capture(group, root: target)
    let sent = target.force(current?.app)
    func report() {
      let report = ReleaseReport.inspect(group)
      let restarted = NSWorkspace.shared.runningApplications.contains {
        !$0.isTerminated && $0.bundleURL?.path == target.path && !$0.isEqual(target.app)
      }
      finish(name + (restarted ? " 已退出并重新启动" : " 已退出") + "\n" + report.detail)
    }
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
