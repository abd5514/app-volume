import CoreAudio
import Foundation

struct RouteKey: Equatable {
    var processes: [AudioObjectID]
    var outputUID: String
    var silent: Bool
}

struct RouteError: Error { let step: String; let status: OSStatus }

/// Takes over the sound of a set of processes and plays it back at a chosen volume.
/// Releasing it hands the sound back to the app untouched.
final class Route {
    /// Shared with the audio thread, which must not lock or allocate.
    private struct Shared { var target: Float; var current: Float; var peakIn: Float; var peakOut: Float; var callbacks: Int }

    let key: RouteKey
    private let shared = UnsafeMutablePointer<Shared>.allocate(capacity: 1)
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var ioProc: AudioDeviceIOProcID?

    var gain: Float {
        get { shared.pointee.target }
        set { shared.pointee.target = newValue }
    }
    var peakIn: Float { shared.pointee.peakIn }
    var peakOut: Float { shared.pointee.peakOut }
    var callbacks: Int { shared.pointee.callbacks }

    init(key: RouteKey, gain: Float) throws {
        self.key = key
        shared.initialize(to: Shared(target: gain, current: gain, peakIn: 0, peakOut: 0, callbacks: 0))

        let description = CATapDescription(stereoMixdownOfProcesses: key.processes)
        description.name = "App Volume"
        description.isPrivate = true
        // At volume 0 the app stays silent even if our playback stops. Otherwise the app's own
        // sound returns by itself if our playback ever fails.
        description.muteBehavior = key.silent ? .muted : .mutedWhenTapped
        try check("create tap", AudioHardwareCreateProcessTap(description, &tap))

        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: "App Volume",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: key.outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: key.outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: description.uuid.uuidString,
                kAudioSubTapDriftCompensationKey: true,
            ]],
        ]
        try check("create device", AudioHardwareCreateAggregateDevice(settings as CFDictionary, &device))

        let shared = self.shared
        try check("create player", AudioDeviceCreateIOProcIDWithBlock(&ioProc, device, nil) { _, input, _, output, _ in
            Route.render(input, output, shared)
        })
        try check("start", AudioDeviceStart(device, ioProc))
    }

    deinit {
        if device != kAudioObjectUnknown {
            if let ioProc {
                AudioDeviceStop(device, ioProc)
                AudioDeviceDestroyIOProcID(device, ioProc)
            }
            AudioHardwareDestroyAggregateDevice(device)
        }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        shared.deallocate()
    }

    private func check(_ step: String, _ status: OSStatus) throws {
        if status != noErr { throw RouteError(step: step, status: status) }
    }

    private static func render(_ input: UnsafePointer<AudioBufferList>, _ output: UnsafeMutablePointer<AudioBufferList>,
                               _ shared: UnsafeMutablePointer<Shared>) {
        let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outputs = UnsafeMutableAudioBufferListPointer(output)
        for buffer in outputs { if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) } }
        shared.pointee.callbacks += 1

        // The device's own inputs come first; the tap is always the last stream.
        guard let source = inputs.last, let sourceData = source.mData, source.mNumberChannels > 0 else { return }
        let sourceChannels = Int(source.mNumberChannels)
        let sourceFrames = Int(source.mDataByteSize) / 4 / sourceChannels
        let samples = sourceData.assumingMemoryBound(to: Float.self)

        // Glide to a new volume instead of jumping, which would click.
        let start = shared.pointee.current
        let target = shared.pointee.target
        var peakIn = shared.pointee.peakIn, peakOut = shared.pointee.peakOut
        var firstChannel = 0
        for buffer in outputs {
            let channels = Int(buffer.mNumberChannels)
            defer { firstChannel += channels }
            guard let data = buffer.mData, channels > 0, firstChannel < 2 else { continue }
            let out = data.assumingMemoryBound(to: Float.self)
            let frames = min(sourceFrames, Int(buffer.mDataByteSize) / 4 / channels)
            guard frames > 0 else { continue }
            let step = (target - start) / Float(frames)
            for channel in 0..<channels where firstChannel + channel < 2 {
                let from = min(firstChannel + channel, sourceChannels - 1)
                var gain = start
                for frame in 0..<frames {
                    gain += step
                    let sample = samples[frame * sourceChannels + from]
                    let result = sample * gain
                    out[frame * channels + channel] = result
                    peakIn = max(peakIn, abs(sample))
                    peakOut = max(peakOut, abs(result))
                }
            }
        }
        shared.pointee.current = target
        shared.pointee.peakIn = peakIn
        shared.pointee.peakOut = peakOut
    }
}
