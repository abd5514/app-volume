import CoreAudio
import Darwin
import Foundation

let systemObject = AudioObjectID(kAudioObjectSystemObject)

func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
    .init(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
}

func readUInt32(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
    var a = address(selector), size = UInt32(4), value: UInt32 = 0
    return AudioObjectGetPropertyData(object, &a, 0, nil, &size, &value) == noErr ? value : nil
}

func readIDs(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
    var a = address(selector), size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(object, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / 4)
    guard AudioObjectGetPropertyData(object, &a, 0, nil, &size, &ids) == noErr else { return [] }
    return Array(ids.prefix(Int(size) / 4))
}

func readString(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    var a = address(selector), size = UInt32(MemoryLayout<CFString?>.size), value: Unmanaged<CFString>?
    let status = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(object, &a, 0, nil, &size, $0) }
    return status == noErr ? value?.takeRetainedValue() as String? : nil
}

func defaultOutputUID() -> String? {
    readUInt32(systemObject, kAudioHardwarePropertyDefaultOutputDevice).flatMap { readString($0, kAudioDevicePropertyDeviceUID) }
}

func processPath(_ pid: pid_t) -> String? {
    var buffer = [CChar](repeating: 0, count: 4096)
    return proc_pidpath(pid, &buffer, 4096) > 0 ? String(cString: buffer) : nil
}

/// "/Applications/Slack.app/.../Slack Helper.app/..." -> "/Applications/Slack.app"
func outermostApp(_ path: String) -> String? {
    path.range(of: ".app/").map { String(path[..<$0.lowerBound]) + ".app" }
}

/// Some helpers (such as Safari's) live outside their app. macOS knows which app they work for,
/// but only through a private call, so it is looked up at run time and simply skipped if missing.
private let responsiblePID: (@convention(c) (pid_t) -> pid_t)? = {
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return nil }
    return unsafeBitCast(symbol, to: (@convention(c) (pid_t) -> pid_t).self)
}()

/// The app (or bare executable) a sound-playing process belongs to.
func owningPath(_ pid: pid_t) -> String? {
    guard let path = processPath(pid) else { return nil }
    if let app = outermostApp(path) { return app }
    if let owner = responsiblePID?(pid), owner > 0, owner != pid,
       let ownerPath = processPath(owner), let app = outermostApp(ownerPath) { return app }
    return path
}
