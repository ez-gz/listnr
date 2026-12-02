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
            let transport = transportType(of: deviceID)
            // Hide aggregate/virtual plumbing (e.g. CADefaultDeviceAggregate) — not real mics.
            guard transport != kAudioDeviceTransportTypeAggregate,
                  transport != kAudioDeviceTransportTypeVirtual,
                  !uid.hasPrefix("CADefaultDeviceAggregate") else { return nil }
            let sources = dataSources(of: deviceID)
            return Microphone(
                id: uid,
                deviceID: deviceID,
                name: name,
                sources: sources,
                currentSourceID: currentDataSource(of: deviceID),
                symbol: Self.symbol(forTransport: transport, name: name)
            )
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

    // MARK: Data sources (mic direction / profile)

    func dataSources(of deviceID: AudioDeviceID) -> [MicrophoneSource] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDataSources,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [UInt32](repeating: 0, count: Int(size) / MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.map { MicrophoneSource(id: $0, name: dataSourceName($0, of: deviceID) ?? "Source \($0)") }
    }

    func currentDataSource(of deviceID: AudioDeviceID) -> UInt32? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDataSource,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    func setDataSource(_ sourceID: UInt32, of microphone: Microphone) throws {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDataSource,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var value = sourceID
        let status = AudioObjectSetPropertyData(microphone.deviceID, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
        guard status == noErr else { throw AudioDeviceError.propertyWrite(status) }
    }

    private func dataSourceName(_ sourceID: UInt32, of deviceID: AudioDeviceID) -> String? {
        var sourceID = sourceID
        var name: Unmanaged<CFString>?
        var translation = AudioValueTranslation(
            mInputData: &sourceID,
            mInputDataSize: UInt32(MemoryLayout<UInt32>.size),
            mOutputData: &name,
            mOutputDataSize: UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        )
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDataSourceNameForIDCFString,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size = UInt32(MemoryLayout<AudioValueTranslation>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &translation) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }

    private func transportType(of deviceID: AudioDeviceID) -> UInt32 {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        _ = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value)
        return value
    }

    private static func symbol(forTransport transport: UInt32, name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("iphone") || lower.contains("ipad") { return "iphone" }
        if lower.contains("airpods") { return "airpods" }
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: return "laptopcomputer"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
        case kAudioDeviceTransportTypeUSB: return "mic.fill"
        default: return "mic.fill"
        }
    }

    // MARK: Change notifications

    /// Calls `onChange` (on the main queue) whenever devices appear/disappear, the default
    /// input changes, or the default input's data source changes. Returns a cancel closure.
    func observeChanges(_ onChange: @escaping @Sendable () -> Void) -> () -> Void {
        var addresses = [
            AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain),
            AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        ]
        let block: AudioObjectPropertyListenerBlock = { _, _ in onChange() }
        for i in addresses.indices {
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addresses[i], .main, block)
        }
        return {
            for i in addresses.indices {
                AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addresses[i], .main, block)
            }
        }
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
