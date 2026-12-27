import AppKit

// A name or a shared app directory alone cannot prove ownership.
func dedicatedHelper(_ row: ProcessRow, root: ProcessRow, appPath: String) -> Bool {
  let prefix = appPath + "/Contents/Frameworks/"
  guard row.mine, root.mine, root.born > 0, row.born > root.born,
    row.id > 1, row.id != root.id, row.parent == root.id,
    row.path.hasPrefix(prefix), root.path.hasPrefix(appPath + "/Contents/MacOS/")
  else { return false }
  let parts = row.path.dropFirst(prefix.count).split(
    separator: "/", omittingEmptySubsequences: false
  ).map(String.init)
  let name = row.name
  guard parts.suffix(4).elementsEqual([name + ".app", "Contents", "MacOS", name]) else {
    return false
  }
  let roles = ["Renderer", "GPU", "Aperitif Renderer", "Aperitif GPU"]
  if parts.count == 4 {
    // Electron places each dedicated helper directly inside Frameworks.
    return roles.contains { name == root.name + " Helper (" + $0 + ")" }
  }
  guard parts.count == 8, parts[1] == "Versions", !parts[2].isEmpty, parts[3] == "Helpers" else {
    return false
  }
  let stem: String
  switch (root.name, parts[0]) {
  case ("Google Chrome", "Google Chrome Framework.framework"): stem = "Google Chrome Helper"
  case ("ChatGPT", "Codex Framework.framework"): stem = "Codex"
  default: return false
  }
  return roles.contains { name == stem + " (" + $0 + ")" }
}

struct DedicatedHelper {
  let row: ProcessRow
  private let identity: audit_token_t

  static func capture(_ group: Group, root: QuitCheck) -> [Self] {
    guard let main = group.rows.first(where: { $0.id == root.pid && $0.born == root.born }) else {
      return []
    }
    return group.rows.compactMap { row in
      guard dedicatedHelper(row, root: main, appPath: group.id) else { return nil }
      var token = audit_token_t()
      guard helperIdentity(row.id, &token) == 1 else { return nil }
      let current = inspectPID(row.id)
      guard current.born == row.born, current.parent == root.pid, current.mine == 1 else {
        return nil
      }
      return Self(row: row, identity: token)
    }
  }

  // Signal the original OS instance only. Never fall back to signalling by PID.
  func requestStop(after root: QuitCheck, signal: Int32) -> Bool {
    guard root.exited, let bundle = root.app.bundleIdentifier,
      !NSRunningApplication.runningApplications(withBundleIdentifier: bundle).contains(where: {
        !$0.isTerminated && !$0.isEqual(root.app)
      })
    else { return false }
    var current = inspectPID(row.id)
    guard current.mine == 1, current.born == row.born, current.parent == 1,
      withUnsafeBytes(
        of: &current.path, { String(cString: $0.baseAddress!.assumingMemoryBound(to: CChar.self)) })
        == row.path
    else { return false }
    var token = identity
    return proc_signal_with_audittoken(&token, signal) == 0
  }
}
