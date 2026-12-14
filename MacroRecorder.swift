import Foundation
import CoreGraphics

/// Global keyboard/mouse recorder built on a CoreGraphics event tap.
///
/// The tap's mach port is attached to the main run loop, and both the
/// run-loop source and the mach port are invalidated/released in
/// `tearDownTap()`, so no dangling CF references survive a stopped session.
final class MacroRecorder: ObservableObject {

    /// Tag stamped on every synthetic event we post. Events carrying this
    /// tag are ignored by the recorder so playback is never re-recorded.
    static let selfEventTag: Int64 = 0x1337

    @Published var events: [MacroEvent] = []
    @Published private(set) var isRecording = false
    @Published var lastError = ""

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var lastTimestamp: TimeInterval?
    private var recordMouseMovement = false

    // MARK: - Session control

    func start() {
        guard !isRecording else { return }
        lastError = ""
        events.removeAll()
        lastTimestamp = nil
        guard installTap() else {
            lastError = "Could not install the event tap. Grant Accessibility permission (System Settings → Privacy & Security → Accessibility) and try again."
            return
        }
        isRecording = true
    }

    func stop() {
        guard isRecording else { return }
        tearDownTap()
        isRecording = false
    }

    /// Enables/disables mouseMoved capture. Rebuilds the tap live while recording.
    func setRecordMouseMovement(_ enabled: Bool) {
        recordMouseMovement = enabled
        guard isRecording else { return }
        tearDownTap()
        _ = installTap()
    }

    func clear() {
        events.removeAll()
        lastTimestamp = nil
    }

    // MARK: - Tap lifecycle

    private var eventMask: CGEventMask {
        var types: [CGEventType] = [
            .keyDown, .keyUp, .flagsChanged,
            .leftMouseDown, .leftMouseUp,
            .rightMouseDown, .rightMouseUp
        ]
        if recordMouseMovement {
            types.append(.mouseMoved)
        }
        return types.reduce(0) { $0 | (CGEventMask(1) << $1.rawValue) }
    }

    @discardableResult
    private func installTap() -> Bool {
        guard tap == nil else { return true }

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let callback: CGEventTapCallBack = { _, event, refcon in
            if let refcon {
                let recorder = Unmanaged<MacroRecorder>.fromOpaque(refcon).takeUnretainedValue()
                switch CGEventType(rawValue: event.type) {
                case .tapDisabledByTimeout, .tapDisabledByUserInput:
                    // The system disabled the tap; re-enable it.
                    if let tap = recorder.tap {
                        CGEventTapEnable(tap: tap, enable: true)
                    }
                default:
                    recorder.record(event)
                }
            }
            // Always pass the event through untouched (active tap, no filtering).
            return Unmanaged.passUnretained(event)
        }

        guard let newTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: callback,
            userInfo: refcon
        ) else {
            // Most common cause: Accessibility permission not granted.
            return false
        }

        tap = newTap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, newTap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEventTapEnable(tap: newTap, enable: true)
        return true
    }

    /// Disables the tap and releases the CFRunLoopSource + CFMachPort so no
    /// dangling references or run-loop registrations remain.
    private func tearDownTap() {
        if let tap {
            CGEventTapEnable(tap: tap, enable: false)
        }
        if let runLoopSource {
            CFRunLoopSourceInvalidate(runLoopSource)
        }
        runLoopSource = nil
        if let tap {
            CFMachPortInvalidate(tap)
        }
        tap = nil
    }

    // MARK: - Event capture

    private func record(_ event: CGEvent) {
        // Never record our own synthetic playback events.
        if event.getIntegerValueField(.eventSourceUserData) == Self.selfEventTag {
            return
        }

        // Exact inter-event delay from the event's system timestamp.
        let timestamp = event.timestamp
        let delay = lastTimestamp.map { max(0, timestamp - $0) } ?? 0
        lastTimestamp = timestamp

        let location = event.location
        events.append(MacroEvent(
            type: EventType(cg: event),
            keyCode: UInt16(event.getIntegerValueField(.keyboardEventKeycode)),
            flags: event.flags.rawValue,
            x: location.x,
            y: location.y,
            delay: delay
        ))
    }
}

// MARK: - Conversion

extension EventType {
    init(cg event: CGEvent) {
        switch event.type {
        case .keyDown:        self = .keyDown
        case .keyUp:          self = .keyUp
        case .flagsChanged:   self = .flagsChanged
        case .leftMouseDown:  self = .leftMouseDown
        case .leftMouseUp:    self = .leftMouseUp
        case .rightMouseDown: self = .rightMouseDown
        case .rightMouseUp:   self = .rightMouseUp
        case .mouseMoved:     self = .mouseMoved
        default:              self = .delay
        }
    }
}
