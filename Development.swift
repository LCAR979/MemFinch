import Foundation

func simulatorOption(
  _ option: String, _ value: String, knownDevice: (UUID) -> Bool = isIOSDevice
) -> Bool {
  switch option {
  case "-destination":
    let fields = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
    if let platform = fields.first(where: {
      $0.hasPrefix("platform=") || $0.hasPrefix("generic/platform=")
    }) {
      return platform == "platform=iOS Simulator" || platform == "generic/platform=iOS Simulator"
    }
    guard let id = fields.first(where: { $0.hasPrefix("id=") }),
      let uuid = UUID(uuidString: String(id.dropFirst(3)))
    else { return false }
    return knownDevice(uuid)
  case "-target", "--target", "-triple":
    return value.contains("-apple-ios") && value.hasSuffix("-simulator")
  case "-sdk", "-isysroot", "--sysroot", "SDKROOT":
    let name = (value as NSString).lastPathComponent.lowercased()
    return name.wholeMatch(of: #/iphonesimulator[0-9.]*(\.sdk)?/#) != nil
  default: return false
  }
}

private func isIOSDevice(_ id: UUID) -> Bool {
  let device = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Developer/CoreSimulator/Devices/\(id.uuidString)/device.plist")
  guard let data = try? Data(contentsOf: device),
    let info = try? PropertyListSerialization.propertyList(from: data, format: nil)
      as? [String: Any],
    let runtime = info["runtime"] as? String
  else { return false }
  return runtime.hasPrefix("com.apple.CoreSimulator.SimRuntime.iOS-")
}

func buildTargetsSimulator(_ row: ProcessRow) -> Bool {
  guard row.born != 0, inspectPID(row.id).born == row.born else { return false }
  return hasSimulatorTarget(row.id) { key, value in
    guard let key, let value else { return 0 }
    return simulatorOption(String(cString: key), String(cString: value)) ? 1 : 0
  } != 0 && inspectPID(row.id).born == row.born
}

func protectedTargets(
  _ groups: [Group], targetsSimulator: (ProcessRow) -> Bool = buildTargetsSimulator
) -> Set<String> {
  var targets = Set<String>()
  let owner = getpid()
  var electronCount = 0
  for group in groups {
    for row in group.rows where row.mine && row.parent != owner {
      let path = row.path
      if path.contains(".app/Contents/Developer/") {
        switch row.name {
        case "simctl":
          targets.insert("sim")
        case "xcodebuild", "swift-frontend", "clang", "swiftc", "swift-driver":
          if !targets.contains("sim") && targetsSimulator(row) { targets.insert("sim") }
        case "xctest":
          if path.contains("/iPhoneSimulator.platform/") { targets.insert("sim") }
        default: break
        }
      } else if path.contains("/CoreSimulator/") && path.contains(".app/") {
        let runner = path.hasSuffix("-Runner") && path.contains("-Runner.app/")
        if runner
          || (path.contains("/Containers/Bundle/Application/") && inspectPID(row.id).traced != 0)
        {
          targets.insert("sim")
        }
      } else if path == androidSDK + "/platform-tools/adb" {
        // The normal daemon is reparented to launchd. A client can address either emulator.
        if row.parent > 1 { targets.formUnion(["android", bluePath]) }
      } else if path == bluePath + "/Contents/MacOS/hd-adb" {
        if row.parent > 1 { targets.insert(bluePath) }
      } else if path.hasPrefix(androidSDK + "/build-tools/")
        && ["aapt", "zipalign"].contains(row.name)
      {
        targets.formUnion(["android", bluePath])
      } else if path == devTools + "/Contents/MacOS/Electron" {
        // Both WeChat CLI launchers run a second copy of the GUI executable as Node.
        electronCount += 1
        if electronCount > 1 { targets.insert(devTools) }
      } else if path.hasPrefix(devTools + "/Contents/")
        && (path.hasSuffix("/wcc-exec/wcc") || path.hasSuffix("/wcc-exec/wcsc"))
      {
        targets.insert(devTools)
      }
    }
  }
  return targets
}

// A short simctl launch can end between samples. The new app instance still
// marks activity, but leaving the same app open should not block cleanup.
struct SimulatorLaunches {
  private var previous: Set<UInt64>?
  mutating func changed(_ groups: [Group]) -> Bool {
    let current = Set(
      groups.first(where: { $0.id == "sim" })?.rows.compactMap {
        row -> UInt64? in
        guard row.mine, row.born != 0, row.path.contains("/Containers/Bundle/Application/"),
          row.path.contains(".app/"), !row.path.contains(".appex/")
        else { return nil }
        return row.born
      } ?? [])
    defer { previous = current }
    guard let previous else { return false }
    return !current.isSubset(of: previous)
  }
}
