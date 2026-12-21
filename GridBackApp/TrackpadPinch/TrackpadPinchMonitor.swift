import AppKit
import Darwin
import Foundation
import GridBackCore
import os

/// Watches four- and five-finger pinches through MultitouchSupport.
///
/// The framework is loaded with `dlopen` at runtime. Nothing is linked in the
/// Xcode project. If the framework, a symbol, or a trackpad is missing, the
/// monitor stays quiet and GridBack keeps working from the shortcut and menu.
///
/// Contact-frame callbacks arrive on a hardware thread. Touch points are copied
/// there, then the state machine runs on the main queue. Stopping bumps a
/// generation so a late callback cannot touch a monitor that has already shut down.
final class TrackpadPinchMonitor {
    private let machine = TrackpadPinchStateMachine()
    private let log = Logger(subsystem: "com.jimmythefallony.GridBack", category: "pinch")
    private var onTrigger: (TrackpadPinchTrigger) -> Void = { _ in }
    private var enabled = false
    private var running = false
    private var generation: UInt64 = 0
    private var library: MultitouchLibrary?
    private var deviceList: CFArray?
    private var startedDevices: [UnsafeMutableRawPointer] = []
    private var sleepObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?

    init() {
        machine.isOpenSuppressed = { TrackpadPinchMonitor.frontmostAppIsFullscreen }
        TrackpadPinchMonitorBridge.shared.attach(self)
        observeSleepAndWake()
    }

    func apply(
        enabled: Bool,
        gridIsOpen: Bool,
        onTrigger: @escaping (TrackpadPinchTrigger) -> Void
    ) {
        self.onTrigger = onTrigger
        machine.gridIsOpen = gridIsOpen
        self.enabled = enabled
        if enabled {
            startIfNeeded()
        } else {
            stopDevices()
            machine.reset()
        }
    }

    func noteGridIsOpen(_ open: Bool) {
        machine.gridIsOpen = open
    }

    func tearDown() {
        enabled = false
        stopDevices()
        machine.reset()
        if let sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)
            self.sleepObserver = nil
        }
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        TrackpadPinchMonitorBridge.shared.detach(self)
    }

    deinit {
        tearDown()
    }

    /// Called on the main queue with points already copied off the hardware thread.
    fileprivate func handleFrame(
        touches: [TrackpadTouchPoint],
        timestamp: TimeInterval,
        generation: UInt64
    ) {
        guard enabled, running, generation == self.generation else { return }
        guard let trigger = machine.process(touches: touches, at: timestamp) else { return }
        onTrigger(trigger)
    }

    private func startIfNeeded() {
        guard enabled, !running else { return }
        guard let library = loadLibrary() else { return }
        guard let list = library.createDeviceList()?.takeRetainedValue() else {
            log.info("Trackpad pinch idle: no multitouch device list")
            return
        }
        let devices = selectedDevices(in: list, library: library)
        guard !devices.isEmpty else {
            log.info("Trackpad pinch idle: no trackpad to watch")
            return
        }

        generation += 1
        TrackpadPinchMonitorBridge.shared.setGeneration(generation)
        var started: [UnsafeMutableRawPointer] = []
        for device in devices {
            library.registerCallback(device, trackpadPinchFrameCallback)
            library.startDevice(device, 0)
            started.append(device)
        }
        deviceList = list
        startedDevices = started
        running = true
        self.library = library
        log.info("Trackpad pinch watching \(started.count, privacy: .public) device(s)")
    }

    private func stopDevices() {
        generation += 1
        TrackpadPinchMonitorBridge.shared.setGeneration(generation)
        running = false
        if let library {
            for device in startedDevices {
                library.unregisterCallback?(device, trackpadPinchFrameCallback)
                library.stopDevice(device)
            }
        }
        startedDevices = []
        deviceList = nil
    }

    private func loadLibrary() -> MultitouchLibrary? {
        if let library { return library }
        guard let loaded = MultitouchLibrary.load() else {
            log.info("Trackpad pinch idle: MultitouchSupport is unavailable")
            return nil
        }
        library = loaded
        return loaded
    }

    /// Built-in trackpads first. A desktop Mac with only an external trackpad uses every listed device.
    private func selectedDevices(in list: CFArray, library: MultitouchLibrary) -> [UnsafeMutableRawPointer] {
        let count = CFArrayGetCount(list)
        var all: [UnsafeMutableRawPointer] = []
        var builtIn: [UnsafeMutableRawPointer] = []
        for index in 0..<count {
            guard let raw = CFArrayGetValueAtIndex(list, index) else { continue }
            let device = UnsafeMutableRawPointer(mutating: raw)
            all.append(device)
            if library.isBuiltIn?(device) == true {
                builtIn.append(device)
            }
        }
        return builtIn.isEmpty ? all : builtIn
    }

    private func observeSleepAndWake() {
        let center = NSWorkspace.shared.notificationCenter
        sleepObserver = center.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.stopDevices()
            self?.machine.reset()
        }
        wakeObserver = center.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.startIfNeeded()
        }
    }

    /// Native fullscreen hides the menu bar and Dock. This needs no extra permission.
    private static var frontmostAppIsFullscreen: Bool {
        NSApp.currentSystemPresentationOptions.contains(.fullScreen)
    }
}

/// Copies one hardware frame and hops to the main queue. The callback itself captures nothing.
private func trackpadPinchFrameCallback(
    _ device: UnsafeMutableRawPointer?,
    _ touches: UnsafeMutableRawPointer?,
    _ count: Int32,
    _ timestamp: Double,
    _ frame: Int32
) {
    TrackpadPinchMonitorBridge.shared.receive(
        touches: touches,
        count: count,
        timestamp: timestamp
    )
}

/// Process-wide hop from the MultitouchSupport thread onto the main queue.
private final class TrackpadPinchMonitorBridge: @unchecked Sendable {
    static let shared = TrackpadPinchMonitorBridge()

    private let lock = NSLock()
    private weak var monitor: TrackpadPinchMonitor?
    private var generation: UInt64 = 0

    func attach(_ monitor: TrackpadPinchMonitor) {
        lock.lock()
        self.monitor = monitor
        lock.unlock()
    }

    func detach(_ monitor: TrackpadPinchMonitor) {
        lock.lock()
        if self.monitor === monitor {
            self.monitor = nil
        }
        lock.unlock()
    }

    func setGeneration(_ generation: UInt64) {
        lock.lock()
        self.generation = generation
        lock.unlock()
    }

    func receive(touches: UnsafeMutableRawPointer?, count: Int32, timestamp: Double) {
        let points = Self.copyTouches(touches, count: count)
        lock.lock()
        let monitor = self.monitor
        let generation = self.generation
        lock.unlock()
        guard let monitor else { return }
        DispatchQueue.main.async {
            monitor.handleFrame(touches: points, timestamp: timestamp, generation: generation)
        }
    }

    /// Reads `state` and normalized x/y from the 96-byte record. A wild count is dropped.
    private static func copyTouches(
        _ touches: UnsafeMutableRawPointer?,
        count: Int32
    ) -> [TrackpadTouchPoint] {
        let total = Int(count)
        guard let touches, total > 0, total <= MultitouchTouchLayout.maximumTouchesPerFrame else {
            return []
        }
        var points: [TrackpadTouchPoint] = []
        points.reserveCapacity(total)
        for index in 0..<total {
            let record = touches.advanced(by: index * MultitouchTouchLayout.stride)
            let state = record.loadUnaligned(
                fromByteOffset: MultitouchTouchLayout.stateOffset,
                as: Int32.self
            )
            guard MultitouchTouchLayout.isTouching(state: state) else { continue }
            let x = record.loadUnaligned(
                fromByteOffset: MultitouchTouchLayout.normalizedXOffset,
                as: Float.self
            )
            let y = record.loadUnaligned(
                fromByteOffset: MultitouchTouchLayout.normalizedYOffset,
                as: Float.self
            )
            guard x.isFinite, y.isFinite else { continue }
            points.append(TrackpadTouchPoint(x: Double(x), y: Double(y)))
        }
        return points
    }
}

/// Symbols resolved from MultitouchSupport. Missing optional symbols stay nil.
private struct MultitouchLibrary {
    typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
    typealias RegisterCallback = @convention(c) (
        UnsafeMutableRawPointer,
        TrackpadPinchFrameCallback
    ) -> Void
    typealias UnregisterCallback = @convention(c) (
        UnsafeMutableRawPointer,
        TrackpadPinchFrameCallback
    ) -> Void
    typealias StartDevice = @convention(c) (UnsafeMutableRawPointer, Int32) -> Int32
    typealias StopDevice = @convention(c) (UnsafeMutableRawPointer) -> Int32
    typealias IsBuiltIn = @convention(c) (UnsafeMutableRawPointer) -> Bool

    let createDeviceList: CreateList
    let registerCallback: RegisterCallback
    let unregisterCallback: UnregisterCallback?
    let startDevice: StartDevice
    let stopDevice: StopDevice
    let isBuiltIn: IsBuiltIn?

    static func load() -> MultitouchLibrary? {
        let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        guard let handle = dlopen(path, RTLD_LAZY) else { return nil }
        guard
            let createSymbol = dlsym(handle, "MTDeviceCreateList"),
            let registerSymbol = dlsym(handle, "MTRegisterContactFrameCallback"),
            let startSymbol = dlsym(handle, "MTDeviceStart"),
            let stopSymbol = dlsym(handle, "MTDeviceStop")
        else {
            return nil
        }
        let unregister = dlsym(handle, "MTUnregisterContactFrameCallback").map {
            unsafeBitCast($0, to: UnregisterCallback.self)
        }
        let builtIn = dlsym(handle, "MTDeviceIsBuiltIn").map {
            unsafeBitCast($0, to: IsBuiltIn.self)
        }
        return MultitouchLibrary(
            createDeviceList: unsafeBitCast(createSymbol, to: CreateList.self),
            registerCallback: unsafeBitCast(registerSymbol, to: RegisterCallback.self),
            unregisterCallback: unregister,
            startDevice: unsafeBitCast(startSymbol, to: StartDevice.self),
            stopDevice: unsafeBitCast(stopSymbol, to: StopDevice.self),
            isBuiltIn: builtIn
        )
    }
}

private typealias TrackpadPinchFrameCallback = @convention(c) (
    UnsafeMutableRawPointer?,
    UnsafeMutableRawPointer?,
    Int32,
    Double,
    Int32
) -> Void
