import CoreAudio

/// Is a call going on? True while some app records from a microphone (a muted call still keeps it open).
enum CallDetector {
    static func inUse() -> Bool {
        if #available(macOS 14.2, *) { return anyProcessRecording() }
        return anyInputOnlyDeviceRunning()
    }

    private static func ids(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &list) == noErr else { return [] }
        return list
    }

    private static func flag(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Bool {
        var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
        var value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &value) == noErr && value != 0
    }

    /// macOS 14.2+: every app using audio is listed, with whether it is recording right now.
    @available(macOS 14.2, *)
    private static func anyProcessRecording() -> Bool {
        ids(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList)
            .contains { flag($0, kAudioProcessPropertyIsRunningInput) }
    }

    /// Older macOS: a microphone-only device that is running. Devices that also play sound are skipped,
    /// so music in headphones never counts as a call.
    private static func anyInputOnlyDeviceRunning() -> Bool {
        ids(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices).contains { dev in
            streams(dev, kAudioObjectPropertyScopeInput) && !streams(dev, kAudioObjectPropertyScopeOutput)
                && flag(dev, kAudioDevicePropertyDeviceIsRunningSomewhere)
        }
    }

    private static func streams(_ dev: AudioObjectID, _ scope: AudioObjectPropertyScope) -> Bool {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: scope, mElement: 0)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(dev, &addr, 0, nil, &size) == noErr && size > 0
    }
}
