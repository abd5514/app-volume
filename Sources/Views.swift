import ServiceManagement
import SwiftUI

struct AppRow: View {
    @ObservedObject var engine: Engine
    let app: SoundApp

    var body: some View {
        let setting = engine.setting(app.id)
        HStack(spacing: 10) {
            Image(nsImage: app.icon).resizable().frame(width: 28, height: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).lineLimit(1)
                if let error = engine.errors[app.id] { Text(error).font(.caption).foregroundStyle(.red) }
                Slider(value: Binding(
                    get: { setting.muted ? 0 : setting.volume },
                    set: { value in engine.update(app.id) { $0.volume = value; $0.muted = false } }
                ), in: 0...1)
                .controlSize(.small)
                .accessibilityLabel("\(app.name) volume")
            }
            Text("\(Int((setting.gain * 100).rounded()))%")
                .font(.caption).monospacedDigit().foregroundStyle(.secondary).frame(width: 38, alignment: .trailing)
            Button {
                engine.update(app.id) {
                    if $0.gain == 0 { $0.muted = false; if $0.volume == 0 { $0.volume = 1 } } else { $0.muted = true }
                }
            } label: {
                Image(systemName: setting.gain == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .foregroundStyle(setting.gain == 0 ? Color.red : Color.primary)
                    .frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help(setting.gain == 0 ? "Unmute \(app.name)" : "Mute \(app.name)")
            .accessibilityLabel(setting.gain == 0 ? "Unmute \(app.name)" : "Mute \(app.name)")
        }
        .padding(.vertical, 4)
    }
}

struct MixerView: View {
    @ObservedObject var engine = Engine.shared
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if engine.permissionHint { permissionBanner }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    section("Playing now", engine.apps.filter(\.playing), empty: "Nothing is playing")
                    section("Other apps", engine.apps.filter { !$0.playing }, empty: nil)
                }
                .padding(14)
            }
            Divider()
            HStack {
                Toggle("Open at login", isOn: $openAtLogin)
                    .onChange(of: openAtLogin) { _, on in
                        do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
                        catch { openAtLogin = SMAppService.mainApp.status == .enabled }
                    }
                Spacer()
                Button("Reset all") { engine.resetAll() }.disabled(!engine.hasChanges)
                Button("Quit") { NSApp.terminate(nil) }
            }
            .controlSize(.small)
            .padding(10)
        }
        .frame(minWidth: 340, idealWidth: 360, minHeight: 300, idealHeight: 460)
    }

    @ViewBuilder private func section(_ title: String, _ apps: [SoundApp], empty: String?) -> some View {
        if !apps.isEmpty || empty != nil {
            Text(title).font(.headline).padding(.top, 6)
            if apps.isEmpty, let empty { Text(empty).foregroundStyle(.secondary).padding(.vertical, 6) }
            ForEach(apps) { AppRow(engine: engine, app: $0) }
        }
    }

    private var permissionBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("An app is playing, but App Volume can't hear it. If it has gone silent, allow App Volume under System Audio Recording.")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            Button("Open privacy settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.yellow.opacity(0.2))
    }
}
