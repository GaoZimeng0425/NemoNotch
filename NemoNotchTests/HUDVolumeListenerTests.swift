import CoreAudio
import Foundation
@testable import NemoNotch
import Testing

/// Regression tests for the 2026-12-03 2^N CoreAudio listener storm in
/// `HUDService`: `setupVolumeListener()` registered a new
/// `kAudioHardwarePropertyDefaultOutputDevice` listener on every rebind without
/// ever removing the previous one, doubling the listener count on every output
/// device change until a switch saturated the main queue and filled all 7 MB of
/// logs in ~90 seconds.
@Suite("HUDVolumeListener")
@MainActor
struct HUDVolumeListenerTests {
    @MainActor
    private final class FakeCoreAudio {
        struct Registration {
            let id: Int
            let objectID: AudioObjectID
            let selector: AudioObjectPropertySelector
            let callback: @MainActor () -> Void
        }

        var currentDevice: AudioObjectID
        var volumes: [AudioObjectID: Float] = [:]
        var registrations: [Registration] = []
        var volumeRegisterCount = 0
        private var nextID = 1

        init(currentDevice: AudioObjectID) {
            self.currentDevice = currentDevice
        }

        func makeBackend() -> CoreAudioVolumeBackend {
            CoreAudioVolumeBackend(
                defaultOutputDeviceID: { [unowned self] in
                    currentDevice
                },
                hasProperty: { _, _ in true },
                getVolume: { [unowned self] deviceID, _ in
                    (noErr, volumes[deviceID] ?? 0.5)
                },
                addListener: { [unowned self] objectID, address, onChange in
                    let id = nextID
                    nextID += 1
                    registrations.append(
                        Registration(
                            id: id,
                            objectID: objectID,
                            selector: address.mSelector,
                            callback: onChange
                        )
                    )
                    if objectID != AudioObjectID(kAudioObjectSystemObject) {
                        volumeRegisterCount += 1
                    }
                    return (noErr, { [weak self] in
                        self?.registrations.removeAll { $0.id == id }
                    })
                }
            )
        }

        func activeDefaultDeviceListenerCount() -> Int {
            registrations.count {
                $0.objectID == AudioObjectID(kAudioObjectSystemObject)
                    && $0.selector == kAudioHardwarePropertyDefaultOutputDevice
            }
        }

        func activeVolumeListenerCount(on deviceID: AudioObjectID) -> Int {
            registrations.count { $0.objectID == deviceID }
        }

        func simulateDefaultOutputDeviceChange(to newDevice: AudioObjectID) {
            currentDevice = newDevice
            // CoreAudio invokes a snapshot of every currently registered listener.
            let snapshot = registrations.filter {
                $0.objectID == AudioObjectID(kAudioObjectSystemObject)
                    && $0.selector == kAudioHardwarePropertyDefaultOutputDevice
            }
            for reg in snapshot {
                reg.callback()
            }
        }

        func simulateVolumeChange(on deviceID: AudioObjectID, to value: Float) {
            volumes[deviceID] = value
            let snapshot = registrations.filter { $0.objectID == deviceID }
            for reg in snapshot {
                reg.callback()
            }
        }
    }

    @Test("repeated default output device switches keep exactly one system listener and one device listener")
    func repeatedDeviceSwitchesDoNotMultiplyListeners() {
        let audio = FakeCoreAudio(currentDevice: 100)
        var reported: [Float] = []
        let monitor = AudioVolumeMonitor(backend: audio.makeBackend()) { reported.append($0) }

        monitor.start()
        #expect(audio.activeDefaultDeviceListenerCount() == 1)
        #expect(audio.activeVolumeListenerCount(on: 100) == 1)
        #expect(audio.volumeRegisterCount == 1)

        let switches: [AudioObjectID] = [200, 300, 200, 100, 2073]
        for device in switches {
            audio.simulateDefaultOutputDeviceChange(to: device)
        }

        // With the 2^N bug, 5 switches leave 32 system listeners and trigger 31 rebinds.
        #expect(audio.activeDefaultDeviceListenerCount() == 1)
        #expect(audio.volumeRegisterCount == 1 + switches.count)
        #expect(audio.activeVolumeListenerCount(on: 2073) == 1)
        #expect(audio.activeVolumeListenerCount(on: 100) == 0)
        #expect(audio.activeVolumeListenerCount(on: 200) == 0)
        #expect(audio.activeVolumeListenerCount(on: 300) == 0)

        audio.simulateVolumeChange(on: 2073, to: 0.75)
        #expect(reported == [0.75])
    }

    @Test("starting with no output device still listens for a future output device")
    func startsWithoutOutputDeviceAndBindsWhenDeviceAppears() {
        let audio = FakeCoreAudio(currentDevice: 0)
        let monitor = AudioVolumeMonitor(backend: audio.makeBackend()) { _ in }

        monitor.start()
        #expect(audio.activeDefaultDeviceListenerCount() == 1)
        #expect(audio.volumeRegisterCount == 0)

        audio.simulateDefaultOutputDeviceChange(to: 2073)
        #expect(audio.activeDefaultDeviceListenerCount() == 1)
        #expect(audio.activeVolumeListenerCount(on: 2073) == 1)
    }

    @Test("stop removes both the volume listener and the system default-device listener")
    func stopRemovesAllListeners() {
        let audio = FakeCoreAudio(currentDevice: 100)
        let monitor = AudioVolumeMonitor(backend: audio.makeBackend()) { _ in }

        monitor.start()
        #expect(audio.registrations.count == 2)

        monitor.stop()
        #expect(audio.registrations.isEmpty)
    }
}
