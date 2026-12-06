import CoreAudio
import Foundation
import OSLog

/// Listens to everything the Mac plays, except Sapphire itself, through a Core Audio process tap, and turns it into
/// bass levels. Nothing is recorded or kept: each buffer is measured and dropped.
///
/// The tap is read through a private aggregate device clocked by the default output, so it's built again when the
/// output changes, such as when AirPods connect.
@available(macOS 14.2, *)
final class SystemAudioTap: @unchecked Sendable {
    // Safe to share: every stored property is only touched on `queue`, and the analyzer only on `ioQueue`.
    private let queue = DispatchQueue(label: "dev.patrikrepkovsky.sapphire.bass.control")
    private let ioQueue = DispatchQueue(label: "dev.patrikrepkovsky.sapphire.bass.io", qos: .userInteractive)
    private let onFrame: @Sendable (BassFrame) -> Void
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var isRunning = false
    private var outputListener: AudioObjectPropertyListenerBlock?
    private let log = Logger(subsystem: "dev.patrikrepkovsky.sapphire", category: "BassMeter")

    private static let defaultOutputAddress = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                                         mScope: kAudioObjectPropertyScopeGlobal,
                                                                         mElement: kAudioObjectPropertyElementMain)

    init(onFrame: @escaping @Sendable (BassFrame) -> Void) {
        self.onFrame = onFrame
    }

    func start() {
        queue.async { [self] in
            guard !isRunning else { return }
            isRunning = true
            build()
            listenForOutputChanges()
        }
    }

    func stop() {
        queue.async { [self] in
            guard isRunning else { return }
            isRunning = false
            stopListeningForOutputChanges()
            tearDown()
        }
    }

    private func build() {
        do {
            let description = CATapDescription(stereoGlobalTapButExcludeProcesses: Self.ownProcessObject().map { [$0] } ?? [])
            description.uuid = UUID()
            description.name = "Sapphire Bass Chart"
            description.isPrivate = true
            description.muteBehavior = .unmuted
            try check(AudioHardwareCreateProcessTap(description, &tapID), "Creating the tap")

            let format: AudioStreamBasicDescription = try Self.property(of: tapID, kAudioTapPropertyFormat)
            guard format.mFormatID == kAudioFormatLinearPCM, format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
                  format.mBitsPerChannel == 32
            else { throw TapError("The tap's sound isn't 32-bit float") }

            let outputUID = try Self.defaultOutputUID()
            let aggregate: [String: Any] = [
                kAudioAggregateDeviceNameKey: "Sapphire Bass Chart",
                kAudioAggregateDeviceUIDKey: UUID().uuidString,
                kAudioAggregateDeviceMainSubDeviceKey: outputUID,
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceIsStackedKey: false,
                kAudioAggregateDeviceTapAutoStartKey: true,
                kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
                kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true,
                                                   kAudioSubTapUIDKey: description.uuid.uuidString]],
            ]
            try check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID), "Creating the aggregate device")

            let analyzer = BassAnalyzer(sampleRate: format.mSampleRate)
            let isInterleaved = format.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0
            let onFrame = onFrame
            try check(AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, ioQueue) { _, input, _, _, _ in
                // Planar sound comes one channel to a buffer: the first is enough to measure the bass.
                guard let buffer = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input)).first,
                      let data = buffer.mData
                else { return }
                let channels = isInterleaved ? Int(buffer.mNumberChannels) : 1
                let samples = UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self),
                                                  count: Int(buffer.mDataByteSize) / MemoryLayout<Float>.size)
                if let frame = analyzer.add(samples, channels: channels) { onFrame(frame) }
            }, "Creating the IO callback")
            try check(AudioDeviceStart(aggregateID, procID), "Starting the aggregate device")
            log.notice("Listening at \(format.mSampleRate, privacy: .public) Hz, \(format.mChannelsPerFrame, privacy: .public) channels")
        } catch {
            log.error("Couldn't listen to what's playing: \(String(describing: error), privacy: .public)")
            tearDown()
        }
    }

    private func tearDown() {
        if aggregateID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(aggregateID, procID)
                AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        procID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    private func listenForOutputChanges() {
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self, self.isRunning else { return }
            self.log.notice("The output changed; listening again")
            self.tearDown()
            self.build()
        }
        outputListener = listener
        var address = Self.defaultOutputAddress
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, listener)
    }

    private func stopListeningForOutputChanges() {
        guard let outputListener else { return }
        var address = Self.defaultOutputAddress
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, outputListener)
        self.outputListener = nil
    }

    /// Sapphire's own sounds, such as the focus timer's, left out of the tap. `nil` until Sapphire has played any.
    private static func ownProcessObject() -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var pid = ProcessInfo.processInfo.processIdentifier
        var object = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                                UInt32(MemoryLayout<pid_t>.size), &pid, &size, &object)
        return status == noErr && object != kAudioObjectUnknown ? object : nil
    }

    private static func defaultOutputUID() throws -> String {
        let device: AudioObjectID = try property(of: AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice)
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var uid: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid)
        guard status == noErr, let uid else { throw TapError("Reading the output's UID", status) }
        return uid.takeRetainedValue() as String
    }

    private static func property<Value>(of object: AudioObjectID, _ selector: AudioObjectPropertySelector) throws -> Value {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<Value>.size)
        let value = UnsafeMutablePointer<Value>.allocate(capacity: 1)
        defer { value.deallocate() }
        let status = AudioObjectGetPropertyData(object, &address, 0, nil, &size, value)
        guard status == noErr else { throw TapError("Reading property \(selector)", status) }
        return value.pointee
    }

    private func check(_ status: OSStatus, _ step: String) throws {
        guard status == noErr else { throw TapError(step, status) }
    }
}

struct TapError: Error, CustomStringConvertible {
    let description: String

    init(_ step: String, _ status: OSStatus? = nil) {
        description = status.map { "\(step) failed (\($0))" } ?? step
    }
}
