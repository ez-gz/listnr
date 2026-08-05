import CoreAudio
import Foundation

enum AudioDeviceError: LocalizedError {
    case propertyRead(OSStatus)
    case propertyWrite(OSStatus)
    case missingProperty

    var errorDescription: String? {
        switch self {
        case .propertyRead(let status):
            return "Could not read an audio device property (\(status))."
        case .propertyWrite(let status):
            return "Could not change the default microphone (\(status))."
        case .missingProperty:
            return "The microphone did not provide the required device information."
        }
    }
}

struct AudioDeviceService {
    private let systemObject = AudioObjectID(kAudioObjectSystemObject)

    func availableInputs() throws -> [Microphone] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var byteCount: UInt32 = 0
        var status = AudioObjectGetPropertyDataSize(systemObject, &address, 0, nil, &byteCount)
        guard status == noErr else { throw AudioDeviceError.propertyRead(status) }

        let count = Int(byteCount) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = [AudioDeviceID](repeating: 0, count: count)
        status = AudioObjectGetPropertyData(systemObject, &address, 0, nil, &byteCount, &deviceIDs)
        guard status == noErr else { throw AudioDeviceError.propertyRead(status) }

        return try deviceIDs.compactMap { deviceID in
            guard try inputChannelCount(for: deviceID) > 0 else { return nil }
            let name = try stringProperty(kAudioObjectPropertyName, of: deviceID)
            let uid = try stringProperty(kAudioDevicePropertyDeviceUID, of: deviceID)
            return Microphone(id: uid, deviceID: deviceID, name: name)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func defaultInputID() throws -> AudioDeviceID {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(systemObject, &address, 0, nil, &size, &value)
        guard status == noErr else { throw AudioDeviceError.propertyRead(status) }
        return value
    }

    func setDefaultInput(_ microphone: Microphone) throws {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value = microphone.deviceID
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectSetPropertyData(systemObject, &address, 0, nil, size, &value)
        guard status == noErr else { throw AudioDeviceError.propertyWrite(status) }
    }

    private func stringProperty(_ selector: AudioObjectPropertySelector, of deviceID: AudioDeviceID) throws -> String {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: CFString = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, $0)
        }
        guard status == noErr else { throw AudioDeviceError.propertyRead(status) }
        return value as String
    }

    private func inputChannelCount(for deviceID: AudioDeviceID) throws -> Int {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        var status = AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size)
        guard status == noErr else { throw AudioDeviceError.propertyRead(status) }

        let storage = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size),
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { storage.deallocate() }

        status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, storage)
        guard status == noErr else { throw AudioDeviceError.propertyRead(status) }

        let list = storage.assumingMemoryBound(to: AudioBufferList.self)
        return UnsafeMutableAudioBufferListPointer(list).reduce(0) { partial, buffer in
            partial + Int(buffer.mNumberChannels)
        }
    }
}
