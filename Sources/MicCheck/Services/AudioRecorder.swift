import AudioToolbox
import AVFoundation
import Foundation

enum RecordingError: LocalizedError {
    case permissionDenied
    case unavailableInput
    case deviceSelectionFailed(OSStatus)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Microphone access is required. Enable MicCheck in System Settings → Privacy & Security → Microphone."
        case .unavailableInput:
            return "The selected microphone is no longer available."
        case .deviceSelectionFailed(let status):
            return "Could not select the microphone for recording (\(status))."
        }
    }
}

final class AudioRecorder {
    func record(from microphone: Microphone, to url: URL, duration: TimeInterval) async throws {
        guard await requestPermission() else { throw RecordingError.permissionDenied }

        let engine = AVAudioEngine()
        let input = engine.inputNode
        guard let audioUnit = input.audioUnit else { throw RecordingError.unavailableInput }

        var deviceID = microphone.deviceID
        let status = AudioUnitSetProperty(
            audioUnit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &deviceID,
            UInt32(MemoryLayout<AudioDeviceID>.size)
        )
        guard status == noErr else { throw RecordingError.deviceSelectionFailed(status) }

        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw RecordingError.unavailableInput
        }

        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        input.installTap(onBus: 0, bufferSize: 1_024, format: format) { buffer, _ in
            try? file.write(from: buffer)
        }

        defer {
            engine.stop()
            input.removeTap(onBus: 0)
        }

        engine.prepare()
        try engine.start()
        do {
            try await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
        } catch is CancellationError {
            // Cancellation is the user's explicit "End Recording" action. The
            // tap is removed by defer and the completed portion remains valid.
        }
    }

    func requestPermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        default:
            return false
        }
    }
}
