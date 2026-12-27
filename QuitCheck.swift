import AppKit

struct QuitCheck {
  let app: NSRunningApplication
  let path: String
  let pid: pid_t
  let born: UInt64
  init?(_ app: NSRunningApplication) {
    let pid = app.processIdentifier
    guard pid > 1, pid != getpid(), !app.isTerminated, app.activationPolicy == .regular,
      let path = app.bundleURL?.path, let bundle = app.bundleIdentifier,
      !bundle.hasPrefix("com.apple."),
      let executable = app.executableURL?.path,
      executable.hasPrefix(path + "/Contents/MacOS/")
    else { return nil }
    let info = inspectPID(pid)
    guard info.mine == 1, info.born != 0 else { return nil }
    self.app = app
    self.path = path
    self.pid = pid
    self.born = info.born
  }

  func matches(_ other: NSRunningApplication?) -> Bool {
    guard let other, let fresh = QuitCheck(other) else { return false }
    return !app.isTerminated && fresh.pid == pid && fresh.born == born && fresh.path == path
      && other.bundleIdentifier == app.bundleIdentifier && app.isEqual(other)
  }

  func force(_ current: NSRunningApplication?) -> Bool {
    guard matches(current) else { return false }
    return app.forceTerminate()
  }

  var exited: Bool {
    if app.isTerminated { return true }
    let info = inspectPID(pid)
    if info.born != 0 { return info.born != born }
    return kill(pid, 0) == -1 && errno == ESRCH
  }
}
