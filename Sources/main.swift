import CoreAudio
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    // Closing the window must not stop the mutes.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

struct AppVolumeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("App Volume", id: "mixer") { MixerView() }
            .defaultSize(width: 360, height: 460)
        MenuBarExtra("App Volume", systemImage: "slider.horizontal.3") {
            MixerView().frame(width: 360, height: 440)
        }
        .menuBarExtraStyle(.window)
    }
}

/// `--selftest <pid> <result file>`: control one process at 50% then 0% and record what was measured.
func selfTest(pid: pid_t, file: String) {
    var lines: [String] = []
    let processes = readIDs(systemObject, kAudioHardwarePropertyProcessObjectList)
        .filter { readUInt32($0, kAudioProcessPropertyPID) == UInt32(pid) }
    lines.append("processes=\(processes) owner=\(owningPath(pid) ?? "?") output=\(defaultOutputUID() ?? "?")")
    for gain in [Float(0.5), 0] {
        do {
            let route = try Route(key: RouteKey(processes: processes, outputUID: defaultOutputUID() ?? "", silent: gain == 0), gain: gain)
            Thread.sleep(forTimeInterval: 3)
            lines.append("gain=\(gain) callbacks=\(route.callbacks) peakIn=\(route.peakIn) peakOut=\(route.peakOut)")
        } catch { lines.append("gain=\(gain) error=\(error)") }
    }
    try? lines.joined(separator: "\n").write(toFile: file, atomically: true, encoding: .utf8)
}

let arguments = CommandLine.arguments
if arguments.count == 4, arguments[1] == "--selftest", let pid = pid_t(arguments[2]) {
    selfTest(pid: pid, file: arguments[3])
} else {
    AppVolumeApp.main()
}
