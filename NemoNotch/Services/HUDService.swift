import AppKit
import AudioToolbox
import CoreAudio
import CoreGraphics
import IOKit.ps
import SwiftUI

/// One transient power-source event for the notch capsule. `id` is fresh per
/// event so a rapid plug→unplug swaps the capsule's content (fade + re-fit)
/// rather than silently editing the showing text.
struct ChargingCapsuleEvent: Equatable {
    let id = UUID()
    let percent: Int
    let isCharging: Bool
    /// Adapter present — distinct from `isCharging`, which macOS drops when
    /// the battery is full while still plugged in; edges key on this.
    let externalConnected: Bool

    /// Capsule label, e.g. "正在充电 · 87%". Keys are format strings in the
    /// String Catalog (managed via scripts/xcstrings.py, not extracted).
    var text: String {
        let key: String = if externalConnected {
            isCharging ? "charging.connected %d%%" : "charging.plugged %d%%"
        } else {
            "charging.disconnected %d%%"
        }
        return String(format: String(localized: String.LocalizationValue(key)), percent)
    }
}

@MainActor
@Observable
final class HUDService {
    enum HUDType: Equatable {
        case volume
        case brightness
        case battery(charging: Bool)
    }

    var activeHUD: HUDType?
    var hudValue: Float = 0

    /// Dynamic-Island-style charging capsule at the notch; nil = hidden.
    /// Owned here because the IOPS runloop subscription (below) already
    /// delivers the power-source edges that drive it.
    private(set) var chargingCapsule: ChargingCapsuleEvent?

    private let settings: AppSettings
    private var chargingCapsuleDismissTask: Task<Void, Never>?
    private var dismissTask: Task<Void, Never>?
    private var volumeMonitor: AudioVolumeMonitor?

    // Brightness
    private var brightnessTimer: Timer?
    private var lastBrightness: Float = -1
    private var displayServicesHandle: UnsafeMutableRawPointer?

    // Battery
    private var batteryRunLoopSource: CFRunLoopSource?
    private var lastPowerReading: PowerSourceReading?

    init(settings: AppSettings) {
        self.settings = settings
        LogService.info("HUDService init start", category: "HUD")
        let monitor = AudioVolumeMonitor(backend: .live) { [weak self] volume in
            self?.showHUD(.volume, value: volume)
        }
        volumeMonitor = monitor
        monitor.start()
        setupBrightnessMonitoring()
        setupBatteryMonitoring()
        LogService.info("HUDService init complete", category: "HUD")
    }

    deinit {
        MainActor.assumeIsolated {
            brightnessTimer?.invalidate()
            if let handle = displayServicesHandle {
                dlclose(handle)
            }
            chargingCapsuleDismissTask?.cancel()

            if let source = batteryRunLoopSource {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
            }

            volumeMonitor?.stop()
        }
    }

    // MARK: - Brightness

    private func setupBrightnessMonitoring() {
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            DispatchQueue.main.async {
                self?.readBrightness()
            }
        }
        brightnessTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func getBrightness() -> Float? {
        if displayServicesHandle == nil {
            displayServicesHandle = dlopen(
                "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
                RTLD_LAZY | RTLD_NOW
            )
        }
        guard let handle = displayServicesHandle else {
            LogService.warn("Failed to load DisplayServices framework", category: "HUD")
            return nil
        }

        typealias GetBrightnessFunc = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
        guard let sym = dlsym(handle, "DisplayServicesGetBrightness") else {
            LogService.warn("DisplayServicesGetBrightness symbol not found", category: "HUD")
            return nil
        }
        let funcPtr = unsafeBitCast(sym, to: GetBrightnessFunc.self)

        var brightness: Float = 0
        let result = funcPtr(CGMainDisplayID(), &brightness)
        guard result == 0 else {
            LogService.warn("DisplayServicesGetBrightness call failed (code: \(result))", category: "HUD")
            return nil
        }
        return brightness
    }

    private func readBrightness() {
        // 亮度轮询会在检测到变化时从 1s 提速到 0.1s，再自行回落。
        // 若长期停留在高频（看命中频率），说明回落逻辑没生效。
        let probe = PerfProbe.begin()
        defer { PerfProbe.end("HUDService.readBrightness", probe) }
        guard let brightness = getBrightness() else { return }

        if lastBrightness >= 0, abs(brightness - lastBrightness) > 0.01 {
            LogService.info("Brightness changed: \(brightness)", category: "HUD")
            showHUD(.brightness, value: brightness)
            // Speed up polling while brightness is changing
            brightnessTimer?.invalidate()
            let timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                DispatchQueue.main.async {
                    self?.readBrightness()
                }
            }
            brightnessTimer = timer
            RunLoop.main.add(timer, forMode: .common)
        } else if lastBrightness >= 0,
                  // No change — slow back down
                  let timer = brightnessTimer, timer.timeInterval < 1.0 {
            timer.invalidate()
            let slowTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                DispatchQueue.main.async {
                    self?.readBrightness()
                }
            }
            brightnessTimer = slowTimer
            RunLoop.main.add(slowTimer, forMode: .common)
        }

        lastBrightness = brightness
    }

    // MARK: - Battery

    private func setupBatteryMonitoring() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let unmanagedSource = IOPSNotificationCreateRunLoopSource(
            { context in
                guard let context else { return }
                let service = Unmanaged<HUDService>.fromOpaque(context).takeUnretainedValue()
                DispatchQueue.main.async {
                    service.readBattery()
                }
            },
            context
        ) else { return }

        let source = unmanagedSource.takeRetainedValue() as CFRunLoopSource
        batteryRunLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
    }

    private func readBattery() {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return }

        // Get rule: the description dictionary is owned by `blob`, not the
        // caller — takeRetainedValue over-releases it and SIGSEGVs later
        // (bit us 2026-04 and again 2026-09, keep this takeUnretained).
        let descriptions = sources.compactMap {
            IOPSGetPowerSourceDescription(blob, $0)?.takeUnretainedValue() as? [String: Any]
        }
        guard let reading = PowerSourceEdge.trackedReading(in: descriptions) else { return }
        let previous = lastPowerReading
        lastPowerReading = reading
        guard let change = PowerSourceEdge.change(from: previous, to: reading) else { return }

        LogService.info(
            "Battery changed: \(reading.capacity)% charging=\(reading.isCharging) external=\(reading.externalConnected)",
            category: "HUD"
        )

        if change.powerEdge {
            showChargingCapsule(
                percent: reading.capacity,
                isCharging: reading.isCharging,
                externalConnected: reading.externalConnected
            )
        }
        // 10%-milestone pills stay; power/charging edges pop the pill only
        // when the notch capsule is disabled (otherwise double prompts).
        if reading.capacity % 10 == 0
            || ((change.powerEdge || change.chargingChanged) && !settings.chargingCapsuleEnabled) {
            // Round to nearest 10 for consistent look
            let displayLevel = Int((Double(reading.capacity) / 10.0).rounded()) * 10
            showHUD(.battery(charging: reading.isCharging), value: Float(min(max(displayLevel, 0), 100)) / 100.0)
        }
    }

    // MARK: - Charging capsule

    /// Hides the charging capsule immediately (no dwell remainder). Called by
    /// NotchView when the notch opens, so the expanding panel never fights
    /// the capsule.
    func hideChargingCapsule() {
        chargingCapsuleDismissTask?.cancel()
        guard chargingCapsule != nil else { return }
        chargingCapsule = nil
    }

    private func showChargingCapsule(percent: Int, isCharging: Bool, externalConnected: Bool) {
        guard settings.chargingCapsuleEnabled else { return }
        chargingCapsule = ChargingCapsuleEvent(
            percent: percent,
            isCharging: isCharging,
            externalConnected: externalConnected
        )
        chargingCapsuleDismissTask?.cancel()
        chargingCapsuleDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(NotchConstants.notchCapsuleDwell))
            guard let self, !Task.isCancelled else { return }
            chargingCapsule = nil
        }
    }

    // MARK: - Common

    private func showHUD(_ type: HUDType, value: Float) {
        activeHUD = type
        hudValue = value
        restartDismissTimer()
    }

    private func restartDismissTimer() {
        dismissTask?.cancel()
        dismissTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(NotchConstants.hudDismissDelay))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: NotchConstants.hudDismissDuration)) {
                activeHUD = nil
            }
        }
    }
}

// MARK: - CoreAudio Volume Listener

@MainActor
struct CoreAudioVolumeBackend {
    typealias Cancellation = () -> Void

    var defaultOutputDeviceID: () -> AudioObjectID
    var hasProperty: (AudioObjectID, AudioObjectPropertyAddress) -> Bool
    var getVolume: (AudioObjectID, AudioObjectPropertyAddress) -> (OSStatus, Float)
    var addListener: (
        AudioObjectID,
        AudioObjectPropertyAddress,
        @escaping @MainActor () -> Void
    ) -> (OSStatus, Cancellation)

    static let live = CoreAudioVolumeBackend(
        defaultOutputDeviceID: {
            var deviceID: AudioObjectID = 0
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var size = UInt32(MemoryLayout<AudioObjectID>.size)
            AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                0,
                nil,
                &size,
                &deviceID
            )
            return deviceID
        },
        hasProperty: { deviceID, address in
            var addr = address
            return AudioObjectHasProperty(deviceID, &addr)
        },
        getVolume: { deviceID, address in
            var addr = address
            var volume: Float = 0
            var size = UInt32(MemoryLayout<Float>.size)
            let status = AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &volume)
            return (status, volume)
        },
        addListener: { objectID, address, onChange in
            var addr = address
            let block: @convention(block) (UInt32, UnsafePointer<AudioObjectPropertyAddress>) -> Void = { _, _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        onChange()
                    }
                }
            }
            let status = AudioObjectAddPropertyListenerBlock(objectID, &addr, DispatchQueue.main, block)
            let cancel: Cancellation = {
                var removeAddr = addr
                AudioObjectRemovePropertyListenerBlock(objectID, &removeAddr, DispatchQueue.main, block)
            }
            return (status, cancel)
        }
    )
}

@MainActor
final class AudioVolumeMonitor {
    private let backend: CoreAudioVolumeBackend
    private let onVolumeChanged: (Float) -> Void

    private var cancelVolumeListener: CoreAudioVolumeBackend.Cancellation?
    private var cancelDefaultDeviceListener: CoreAudioVolumeBackend.Cancellation?
    private var volumeAddress: AudioObjectPropertyAddress?
    private var volumeDeviceID: AudioObjectID?

    init(backend: CoreAudioVolumeBackend, onVolumeChanged: @escaping (Float) -> Void) {
        self.backend = backend
        self.onVolumeChanged = onVolumeChanged
    }

    func start() {
        bindVolumeListener()
        registerDefaultOutputDeviceListener()
    }

    func stop() {
        cancelVolumeListener?()
        cancelVolumeListener = nil
        cancelDefaultDeviceListener?()
        cancelDefaultDeviceListener = nil
        volumeDeviceID = nil
        volumeAddress = nil
    }

    private func bindVolumeListener() {
        cancelVolumeListener?()
        cancelVolumeListener = nil
        volumeDeviceID = nil
        volumeAddress = nil

        let deviceID = backend.defaultOutputDeviceID()
        guard deviceID != 0 else {
            LogService.warn("No default output device", category: "HUD")
            return
        }

        // Try VirtualMasterVolume first (works on most macOS 26 devices),
        // fall back to VolumeScalar for older devices
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if !backend.hasProperty(deviceID, address) {
            address.mSelector = kAudioDevicePropertyVolumeScalar
        }
        volumeAddress = address
        volumeDeviceID = deviceID

        let (status, cancel) = backend.addListener(deviceID, address) { [weak self] in
            self?.readVolume()
        }
        if status != noErr {
            LogService.warn("Failed to register volume listener: \(status)", category: "HUD")
        } else {
            cancelVolumeListener = cancel
            LogService.info("Volume listener registered on device \(deviceID)", category: "HUD")
        }

        // Diagnostic: try reading volume directly
        let (diagStatus, diagVolume) = backend.getVolume(deviceID, address)
        LogService.info(
            "Volume diagnostic: status=\(diagStatus), value=\(diagVolume), device=\(deviceID)",
            category: "HUD"
        )
    }

    /// 系统默认输出设备变更监听只在生命周期内注册一次:以前放在每次重绑都会
    /// 执行的 setupVolumeListener 里且从不移除,导致每次切设备监听数 2^N 翻倍,
    /// 最终在某次切换时引发主队列风暴与日志刷爆(2026-12-03 事故)。
    private func registerDefaultOutputDeviceListener() {
        guard cancelDefaultDeviceListener == nil else { return }
        let devChangeAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let (status, cancel) = backend
            .addListener(AudioObjectID(kAudioObjectSystemObject), devChangeAddr) { [weak self] in
                self?.rebindVolumeListener()
            }
        if status != noErr {
            LogService.warn("Failed to register default output device listener: \(status)", category: "HUD")
        } else {
            cancelDefaultDeviceListener = cancel
        }
    }

    private func rebindVolumeListener() {
        bindVolumeListener()
    }

    private func readVolume() {
        let deviceID = volumeDeviceID ?? backend.defaultOutputDeviceID()
        guard deviceID != 0 else { return }
        let address = volumeAddress ?? AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let (status, volume) = backend.getVolume(deviceID, address)
        guard status == noErr else { return }

        LogService.info("Volume changed: \(volume)", category: "HUD")
        onVolumeChanged(volume)
    }
}
