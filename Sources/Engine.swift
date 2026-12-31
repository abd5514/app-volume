import AppKit
import CoreAudio
import SwiftUI

struct AppSetting: Codable, Equatable {
    var volume: Float = 1
    var muted = false
    var gain: Float { muted ? 0 : volume }
}

struct SoundApp: Identifiable {
    let id: String          // path of the app
    let name: String
    let icon: NSImage
    var processes: [AudioObjectID]
    var playing: Bool
}

/// Owns the routes. Everything here runs on one background queue because Core Audio calls can block.
private final class RouteManager {
    struct Wanted { var key: RouteKey; var gain: Float }
    private let queue = DispatchQueue(label: "app-volume.routes")
    private var routes: [String: Route] = [:]
    private var failed: [String: RouteKey] = [:]

    func apply(_ wanted: [String: Wanted], report: @escaping ([String: String], Set<String>) -> Void) {
        queue.async { [self] in
            var errors: [String: String] = [:]
            for id in Array(routes.keys) where wanted[id] == nil { routes[id] = nil }
            for id in Array(failed.keys) where wanted[id] == nil { failed[id] = nil }
            for (id, want) in wanted {
                if let route = routes[id], route.key == want.key { route.gain = want.gain; continue }
                if failed[id] == want.key { errors[id] = "Couldn't control this app"; continue }
                do {
                    routes[id] = try Route(key: want.key, gain: want.gain)
                    failed[id] = nil
                } catch {
                    NSLog("App Volume: %@ failed: %@", id, "\(error)")
                    routes[id] = nil
                    failed[id] = want.key
                    errors[id] = "Couldn't control this app"
                }
            }
            let noSignal = Set(routes.filter { $0.value.peakIn == 0 }.keys)
            DispatchQueue.main.async { report(errors, noSignal) }
        }
    }

    func reset() { queue.async { self.routes = [:]; self.failed = [:] } }
}

@MainActor
final class Engine: ObservableObject {
    static let shared = Engine()

    @Published private(set) var apps: [SoundApp] = []
    @Published private(set) var errors: [String: String] = [:]
    @Published private(set) var permissionHint = false
    @Published private var settings: [String: AppSetting] = [:]

    private let manager = RouteManager()
    private var info: [String: (name: String, icon: NSImage)] = [:]
    private var silentTicks: [String: Int] = [:]
    private var timer: Timer?

    private init() {
        if let data = UserDefaults.standard.data(forKey: "settings"),
           let saved = try? JSONDecoder().decode([String: AppSetting].self, from: data) { settings = saved }

        for selector in [kAudioHardwarePropertyProcessObjectList, kAudioHardwarePropertyDefaultOutputDevice] {
            var a = address(selector)
            AudioObjectAddPropertyListenerBlock(systemObject, &a, .main) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        var restarted = address(kAudioHardwarePropertyServiceRestarted)
        AudioObjectAddPropertyListenerBlock(systemObject, &restarted, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.manager.reset(); self?.refresh() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh(countTick: true) }
        }
        refresh()
    }

    func setting(_ id: String) -> AppSetting { settings[id] ?? AppSetting() }

    func update(_ id: String, _ change: (inout AppSetting) -> Void) {
        var value = setting(id)
        change(&value)
        settings[id] = value == AppSetting() ? nil : value
        UserDefaults.standard.set(try? JSONEncoder().encode(settings), forKey: "settings")
        applyRoutes(countTick: false)
    }

    func resetAll() {
        settings = [:]
        UserDefaults.standard.removeObject(forKey: "settings")
        applyRoutes(countTick: false)
    }

    var hasChanges: Bool { !settings.isEmpty }

    private func refresh(countTick: Bool = false) {
        var groups: [String: (processes: [AudioObjectID], playing: Bool)] = [:]
        for process in readIDs(systemObject, kAudioHardwarePropertyProcessObjectList) {
            guard let raw = readUInt32(process, kAudioProcessPropertyPID) else { continue }
            let pid = pid_t(bitPattern: raw)
            guard pid != getpid(), let path = owningPath(pid) else { continue }
            var group = groups[path] ?? ([], false)
            group.processes.append(process)
            if readUInt32(process, kAudioProcessPropertyIsRunningOutput) == 1 { group.playing = true }
            groups[path] = group
        }
        let regular = Set(NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }.compactMap { $0.bundleURL?.path })

        // Open apps that haven't used sound yet are listed too, so they can be muted in advance.
        for path in regular where groups[path] == nil && path != Bundle.main.bundlePath { groups[path] = ([], false) }

        apps = groups.filter { $0.value.playing || regular.contains($0.key) || settings[$0.key] != nil }
            .map { path, group in
                let details = describe(path)
                return SoundApp(id: path, name: details.name, icon: details.icon,
                                processes: group.processes.sorted(), playing: group.playing)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        applyRoutes(countTick: countTick)
    }

    private func applyRoutes(countTick: Bool) {
        guard let output = defaultOutputUID() else { return }
        var wanted: [String: RouteManager.Wanted] = [:]
        for app in apps {
            guard let setting = settings[app.id], setting.gain < 1, !app.processes.isEmpty else { continue }
            wanted[app.id] = .init(key: RouteKey(processes: app.processes, outputUID: output, silent: setting.gain == 0),
                                   gain: setting.gain)
        }
        manager.apply(wanted) { [weak self] errors, noSignal in
            guard let self else { return }
            if self.errors != errors { self.errors = errors }
            guard countTick else { return }
            // An app that plays while we hear nothing for a while usually means permission is missing.
            for app in self.apps {
                let suspicious = app.playing && noSignal.contains(app.id) && self.setting(app.id).gain > 0
                self.silentTicks[app.id] = suspicious ? (self.silentTicks[app.id] ?? 0) + 1 : 0
            }
            let hint = self.apps.contains { (self.silentTicks[$0.id] ?? 0) >= 4 }
            if self.permissionHint != hint { self.permissionHint = hint }
        }
    }

    private func describe(_ path: String) -> (name: String, icon: NSImage) {
        if let known = info[path] { return known }
        var name = FileManager.default.displayName(atPath: path)
        if name.hasSuffix(".app") { name.removeLast(4) }
        let result = (name, NSWorkspace.shared.icon(forFile: path))
        info[path] = result
        return result
    }
}
