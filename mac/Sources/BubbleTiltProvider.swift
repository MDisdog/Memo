import AppKit
import CoreGraphics
import Foundation
import IOKit
import IOKit.hid
import SwiftUI

// MARK: - Tilt Source

enum BubbleTiltSource: String, Equatable {
    case hardwareSensor
    case virtualTilt

    var title: String {
        switch self {
        case .hardwareSensor: "Live Motion Sensor"
        case .virtualTilt: "Virtual Tilt Pad"
        }
    }

    var subtitle: String {
        switch self {
        case .hardwareSensor:
            "Tilt your MacBook to roll bubbles with gravity. Resting flat keeps bubbles weightless."
        case .virtualTilt:
            "Resting flat (0°) keeps bubbles weightless. Drag the tilt pad below to incline the desktop."
        }
    }
}

// MARK: - Tilt & Gravity Provider

/// Provides a 2D gravity vector (`+x` right, `+y` up, magnitude `0...1`) for desktop bubbles.
///
/// Strategy:
/// 1. Wakes Apple Silicon's `AppleSPUHIDDriver` accelerometer (`0xFF00` / `3`) via I/O Registry
///    properties (`SensorPropertyReportingState`, `SensorPropertyPowerState`, `ReportInterval`)
///    and opens the corresponding `AppleSPUHIDDevice` to stream 22-byte Q16.16 reports (`1g = 65536`).
/// 2. Applies EMA smoothing, flat dead-zone, optional level calibration, and noise-gated publishing
///    so a resting MacBook keeps bubbles weightless and allows zero-CPU display-link sleep.
/// 3. Falls back cleanly to the interactive 2D Virtual Tilt Pad when no IMU is available or when
///    the user explicitly chooses the virtual pad.
@MainActor
final class BubbleTiltProvider: ObservableObject {
    /// Quantized gravity vector published for UI observers (suppresses idle jitter).
    @Published private(set) var gravityVector: CGVector = .zero
    /// Continuous, unquantized 100 Hz gravity vector read directly by the 120 Hz physics loop.
    private(set) var liveGravityVector: CGVector = .zero
    @Published private(set) var isHardwareTiltAvailable: Bool = false
    @Published private(set) var source: BubbleTiltSource = .virtualTilt
    /// Remains `true` once live SPU hardware is detected, even if the user switches to Virtual Pad.
    @Published private(set) var hasHardwareSensor: Bool = false
    @Published private(set) var calibrationOffset: CGVector = .zero
    @Published private(set) var tiltAngleDegrees: Double = 0

    /// Direct wake hook for the physics controller when gravity crosses out of rest/dead-zone.
    var onGravityWakeNeeded: (() -> Void)?

    var isCalibrated: Bool {
        hypot(calibrationOffset.dx, calibrationOffset.dy) > 0.001
    }

    static let probeTimeoutSeconds: TimeInterval = 2.5
    static let reportIntervalMicroseconds: Int32 = 10_000
    static let smoothingAlpha: CGFloat = 0.16
    /// Accelerometer lateral incline below `0.06 g` (~3.4°) counts as flat on a desk.
    static let flatDeadZoneG: CGFloat = 0.06
    /// Lateral g span from dead-zone edge to full `1.0` gravity (~33° tilt).
    static let fullGravitySpanG: CGFloat = 0.48
    /// Suppresses sub-threshold sensor jitter so Combine observers and display link stay asleep at rest.
    static let publishEpsilon: CGFloat = 0.012

    private var virtualVector: CGVector = .zero
    private var lastWakeGravity: CGVector = .zero
    private var smoothedHardware: CGVector = .zero
    private var latestRawAccel: CGVector = .zero
    private var hidDevice: IOHIDDevice?
    private var reportBuffer: UnsafeMutablePointer<UInt8>?
    private let reportBufferSize = 64
    private var didWakeDriver = false
    private var isStarted = false
    private var shouldUseHardware = true
    private var wakeObserver: NSObjectProtocol?
    private var timeoutTask: Task<Void, Never>?
    private var receivedLiveHardwareReport = false

    init(virtualVector: CGVector = .zero) {
        self.virtualVector = virtualVector
        self.gravityVector = virtualVector
        self.liveGravityVector = virtualVector
        self.lastWakeGravity = virtualVector
    }

    deinit {
        timeoutTask?.cancel()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        if let device = hidDevice {
            if let buffer = reportBuffer {
                IOHIDDeviceRegisterInputReportCallback(device, buffer, reportBufferSize, nil, nil)
            }
            IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        reportBuffer?.deallocate()
    }

    // MARK: Virtual Tilt & Settings Sync

    func syncVirtualTilt(from settings: BubbleSettings) {
        virtualVector = settings.virtualTiltVector
        let desiredHardware = settings.bubblesEnabled
            && settings.physicsEnabled
            && settings.gravityEnabled
            && !settings.preferVirtualTilt
        shouldUseHardware = desiredHardware

        if isStarted {
            if desiredHardware {
                if hidDevice == nil {
                    startHardwareProbe()
                }
            } else if hidDevice != nil || didWakeDriver || source == .hardwareSensor {
                teardownHardware(sleepDriver: true)
            }
        }

        if source == .virtualTilt {
            let changed = liveGravityVector != virtualVector
            liveGravityVector = virtualVector
            if gravityVector != virtualVector {
                gravityVector = virtualVector
            }
            if changed {
                lastWakeGravity = virtualVector
                onGravityWakeNeeded?()
            }
        }
    }

    func setVirtualTilt(_ vector: CGVector) {
        let mag = hypot(vector.dx, vector.dy)
        if mag < 0.015 {
            virtualVector = .zero
        } else if mag > 1.0 {
            virtualVector = CGVector(dx: vector.dx / mag, dy: vector.dy / mag)
        } else {
            virtualVector = vector
        }
        if source == .virtualTilt {
            let changed = liveGravityVector != virtualVector
            liveGravityVector = virtualVector
            if gravityVector != virtualVector {
                gravityVector = virtualVector
            }
            if changed {
                lastWakeGravity = virtualVector
                onGravityWakeNeeded?()
            }
        }
    }

    // MARK: Level Calibration

    func calibrateFlat() {
        calibrationOffset = latestRawAccel
        smoothedHardware = .zero
        if tiltAngleDegrees != 0 {
            tiltAngleDegrees = 0
        }
        if source == .hardwareSensor {
            liveGravityVector = .zero
            lastWakeGravity = .zero
            if gravityVector != .zero {
                gravityVector = .zero
            }
        }
    }

    func resetCalibration() {
        calibrationOffset = .zero
        smoothedHardware = .zero
    }

    // MARK: Hardware Probe Lifecycle

    func start() {
        isStarted = true
        if wakeObserver == nil {
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.handleSystemDidWake()
                }
            }
        }
        if shouldUseHardware {
            startHardwareProbe()
        }
    }

    func stop() {
        isStarted = false
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        teardownHardware(sleepDriver: true)
    }

    private func handleSystemDidWake() {
        guard isStarted, shouldUseHardware else { return }
        let woke = setSPUDriverState(enabled: true)
        didWakeDriver = didWakeDriver || woke
        if hidDevice == nil {
            startHardwareProbe()
        }
    }

    private func startHardwareProbe() {
        guard hidDevice == nil else { return }
        timeoutTask?.cancel()
        receivedLiveHardwareReport = false

        let woke = setSPUDriverState(enabled: true)
        didWakeDriver = woke

        guard openAccelerometerDevice() else {
            teardownHardware(sleepDriver: true)
            return
        }

        timeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.probeTimeoutSeconds))
            guard !Task.isCancelled, let self else { return }
            if !self.receivedLiveHardwareReport {
                self.teardownHardware(sleepDriver: true)
            }
        }
    }

    private func teardownHardware(sleepDriver: Bool) {
        timeoutTask?.cancel()
        timeoutTask = nil

        if let device = hidDevice {
            if let buffer = reportBuffer {
                IOHIDDeviceRegisterInputReportCallback(device, buffer, reportBufferSize, nil, nil)
            }
            IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
            hidDevice = nil
        }
        reportBuffer?.deallocate()
        reportBuffer = nil

        if sleepDriver && didWakeDriver {
            _ = setSPUDriverState(enabled: false)
            didWakeDriver = false
        }

        if isHardwareTiltAvailable {
            isHardwareTiltAvailable = false
        }
        receivedLiveHardwareReport = false
        smoothedHardware = .zero
        if tiltAngleDegrees != 0 {
            tiltAngleDegrees = 0
        }
        if source != .virtualTilt {
            source = .virtualTilt
        }
        let changed = liveGravityVector != virtualVector
        liveGravityVector = virtualVector
        lastWakeGravity = virtualVector
        if gravityVector != virtualVector {
            gravityVector = virtualVector
        }
        if changed {
            onGravityWakeNeeded?()
        }
    }

    private func setSPUDriverState(enabled: Bool) -> Bool {
        guard let matching = IOServiceMatching("AppleSPUHIDDriver") else { return false }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return false
        }
        defer { IOObjectRelease(iterator) }

        var configured = false
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer { IOObjectRelease(service) }
            let usagePage = IORegistryEntryCreateCFProperty(
                service,
                "PrimaryUsagePage" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? Int
            let usage = IORegistryEntryCreateCFProperty(
                service,
                "PrimaryUsage" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? Int

            if usagePage == 0xFF00 && usage == 3 {
                let reporting: CFNumber = (enabled ? 1 : 0) as CFNumber
                let power: CFNumber = (enabled ? 1 : 0) as CFNumber
                let interval: CFNumber = (enabled ? Self.reportIntervalMicroseconds : 0) as CFNumber

                let r1 = IORegistryEntrySetCFProperty(service, "SensorPropertyReportingState" as CFString, reporting)
                let r2 = IORegistryEntrySetCFProperty(service, "SensorPropertyPowerState" as CFString, power)
                let r3 = IORegistryEntrySetCFProperty(service, "ReportInterval" as CFString, interval)
                if r1 == KERN_SUCCESS && r2 == KERN_SUCCESS && r3 == KERN_SUCCESS {
                    configured = true
                }
            }
            service = IOIteratorNext(iterator)
        }
        return configured
    }

    private func openAccelerometerDevice() -> Bool {
        guard hidDevice == nil else { return true }
        guard let matching = IOServiceMatching("AppleSPUHIDDevice") else { return false }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return false
        }
        defer { IOObjectRelease(iterator) }

        var preferredService: io_service_t = 0
        var fallbackService: io_service_t = 0
        defer {
            if preferredService != 0 { IOObjectRelease(preferredService) }
            if fallbackService != 0 { IOObjectRelease(fallbackService) }
        }

        var service = IOIteratorNext(iterator)
        while service != 0 {
            let usagePage = IORegistryEntryCreateCFProperty(
                service,
                "PrimaryUsagePage" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? Int
            let usage = IORegistryEntryCreateCFProperty(
                service,
                "PrimaryUsage" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? Int
            let product = (IORegistryEntryCreateCFProperty(
                service,
                "Product" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? String ?? "").lowercased()

            if usagePage == 0xFF00 && usage == 3 {
                if product == "accel" || product.contains("accelerometer") {
                    if preferredService == 0 {
                        IOObjectRetain(service)
                        preferredService = service
                    }
                } else if fallbackService == 0 {
                    IOObjectRetain(service)
                    fallbackService = service
                }
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }

        let targetService = preferredService != 0 ? preferredService : fallbackService
        guard targetService != 0,
              let device = IOHIDDeviceCreate(kCFAllocatorDefault, targetService) else {
            return false
        }

        let openStatus = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        guard openStatus == kIOReturnSuccess else {
            return false
        }

        if reportBuffer == nil {
            reportBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: reportBufferSize)
        }
        guard let buffer = reportBuffer else {
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
            return false
        }

        IOHIDDeviceRegisterInputReportCallback(
            device,
            buffer,
            reportBufferSize,
            Self.inputReportCallback,
            Unmanaged.passUnretained(self).toOpaque()
        )
        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        hidDevice = device
        return true
    }

    // MARK: Sample Decoding & Filtering

    func ingestHardwareAcceleration(ax: CGFloat, ay: CGFloat) {
        guard ax.isFinite, ay.isFinite else { return }
        receivedLiveHardwareReport = true
        latestRawAccel = CGVector(dx: ax, dy: ay)

        // Apple SPU reports gravity in device coordinates (+x right, +y toward hinge, flat z = -1g),
        // so downhill screen gravity is (+ax, +ay) relative to calibration offset.
        let rawDownhill = CGVector(
            dx: ax - calibrationOffset.dx,
            dy: ay - calibrationOffset.dy
        )
        let smoothed = CGVector(
            dx: smoothedHardware.dx + (rawDownhill.dx - smoothedHardware.dx) * Self.smoothingAlpha,
            dy: smoothedHardware.dy + (rawDownhill.dy - smoothedHardware.dy) * Self.smoothingAlpha
        )
        smoothedHardware = smoothed

        if !hasHardwareSensor { hasHardwareSensor = true }
        if !isHardwareTiltAvailable { isHardwareTiltAvailable = true }
        if source != .hardwareSensor { source = .hardwareSensor }

        let mag = hypot(smoothed.dx, smoothed.dy)
        let nextGravity: CGVector
        let nextAngle: Double
        if mag <= Self.flatDeadZoneG {
            // Laptop is resting flat: zero lateral gravity
            nextGravity = .zero
            nextAngle = 0
        } else {
            // Smoothly ramp strength from 0 at dead-zone edge to 1.0 at ~33° tilt
            let normalizedStrength = min(1.0, (mag - Self.flatDeadZoneG) / Self.fullGravitySpanG)
            nextGravity = CGVector(
                dx: (smoothed.dx / mag) * normalizedStrength,
                dy: (smoothed.dy / mag) * normalizedStrength
            )
            nextAngle = asin(min(1.0, Double(mag))) * 180.0 / .pi
        }

        liveGravityVector = nextGravity

        let wakeZeroMismatch = (nextGravity == .zero) != (lastWakeGravity == .zero)
        let wakeDelta = hypot(nextGravity.dx - lastWakeGravity.dx, nextGravity.dy - lastWakeGravity.dy)
        if wakeZeroMismatch || wakeDelta >= Self.publishEpsilon {
            lastWakeGravity = nextGravity
            onGravityWakeNeeded?()
        }

        let zeroMismatch = (nextGravity == .zero) != (gravityVector == .zero)
        let delta = hypot(nextGravity.dx - gravityVector.dx, nextGravity.dy - gravityVector.dy)
        if zeroMismatch || delta >= Self.publishEpsilon {
            gravityVector = nextGravity
        }

        if abs(nextAngle - tiltAngleDegrees) >= 0.5 || (nextAngle == 0 && tiltAngleDegrees != 0) {
            tiltAngleDegrees = nextAngle
        }
    }

    /// Decodes an Apple Silicon SPU accelerometer HID input report into `(ax, ay)` in `g`.
    static func decodeReport(_ report: UnsafePointer<UInt8>, length: Int) -> CGVector? {
        guard length >= 6 else { return nil }
        let bytes = Array(UnsafeBufferPointer(start: report, count: min(length, 64)))

        // 1. Native Apple Silicon SPU `accel` 22-byte report:
        //    6-byte header followed by three signed little-endian Q16.16 Int32 values (1g = 65536).
        if bytes.count >= 18 {
            func readInt32LE(_ offset: Int) -> Int32 {
                let b0 = UInt32(bytes[offset])
                let b1 = UInt32(bytes[offset + 1]) << 8
                let b2 = UInt32(bytes[offset + 2]) << 16
                let b3 = UInt32(bytes[offset + 3]) << 24
                return Int32(bitPattern: b0 | b1 | b2 | b3)
            }
            let x = CGFloat(readInt32LE(6)) / 65_536.0
            let y = CGFloat(readInt32LE(10)) / 65_536.0
            let z = CGFloat(readInt32LE(14)) / 65_536.0
            let norm3D = sqrt(x * x + y * y + z * z)
            if norm3D >= 0.55 && norm3D <= 1.85 {
                return CGVector(dx: x, dy: y)
            }
        }

        // 2. Fallback 3 × Float32 (12 bytes)
        if bytes.count >= 12 {
            func readFloat32LE(_ offset: Int) -> Float {
                let b0 = UInt32(bytes[offset])
                let b1 = UInt32(bytes[offset + 1]) << 8
                let b2 = UInt32(bytes[offset + 2]) << 16
                let b3 = UInt32(bytes[offset + 3]) << 24
                return Float(bitPattern: b0 | b1 | b2 | b3)
            }
            let fx = readFloat32LE(0)
            let fy = readFloat32LE(4)
            let fz = readFloat32LE(8)
            if fx.isFinite && fy.isFinite && fz.isFinite {
                let norm3D = sqrt(fx * fx + fy * fy + fz * fz)
                if norm3D >= 0.55 && norm3D <= 1.85 {
                    return CGVector(dx: CGFloat(fx), dy: CGFloat(fy))
                }
            }
        }

        return nil
    }

    // MARK: IOHID Callbacks

    private static let inputReportCallback: IOHIDReportCallback = { context, _, _, _, _, report, length in
        guard let context else { return }
        guard let reading = BubbleTiltProvider.decodeReport(report, length: length) else { return }
        let provider = Unmanaged<BubbleTiltProvider>.fromOpaque(context).takeUnretainedValue()
        let ax = reading.dx
        let ay = reading.dy
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                provider.ingestHardwareAcceleration(ax: ax, ay: ay)
            }
        } else {
            Task { @MainActor in
                provider.ingestHardwareAcceleration(ax: ax, ay: ay)
            }
        }
    }
}
