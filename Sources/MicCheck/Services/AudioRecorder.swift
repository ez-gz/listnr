import AudioToolbox
import AVFoundation
import Foundation

enum RecordingError: LocalizedError {
    case permissionDenied
    case emptyRecording
    case unavailableInput
    case deviceSelectionFailed(OSStatus)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Microphone access is required. Enable MicCheck in System Settings → Privacy & Security → Microphone."
        case .emptyRecording:
            return "The microphone produced no audio. Try recording again."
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

        let writer = try RecordingWriter(url: url, format: format)
        input.installTap(onBus: 0, bufferSize: 1_024, format: format) { buffer, _ in
            writer.write(buffer)
        }

        var tapInstalled = true
        defer {
            engine.stop()
            if tapInstalled { input.removeTap(onBus: 0) }
            try? writer.finish()
        }

        engine.prepare()
        try engine.start()
        do {
            try await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
        } catch is CancellationError {
            // End Recording preserves the captured portion.
        }
        engine.stop()
        input.removeTap(onBus: 0)
        tapInstalled = false
        try writer.finish()
        // Reopen only after releasing the write handle so the CAF header is finalized.
        guard try AVAudioFile(forReading: url).length > 0 else {
            throw RecordingError.emptyRecording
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

/// Serializes tap writes with finalization and releases the file before it is read.
final class RecordingWriter {
    private let lock = NSLock()
    private var file: AVAudioFile?
    private var writeError: Error?

    init(url: URL, format: AVAudioFormat) throws {
        file = try AVAudioFile(forWriting: url, settings: format.settings,
            commonFormat: format.commonFormat, interleaved: format.isInterleaved)
    }

    func write(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard writeError == nil else { return }
        do {
            try file?.write(from: buffer)
        } catch {
            writeError = error
        }
    }

    func finish() throws {
        lock.lock()
        defer { lock.unlock() }
        file = nil
        if let writeError { throw writeError }
    }
}
