import Foundation
import CoreGraphics
import AppKit

/// Replays recorded events through CoreGraphics, with repeat-count and
/// speed-multiplier support, plus a global emergency-stop hotkey and a
/// global trigger hotkey that works from inside any app (including games).
final class MacroPlayer: ObservableObject {

    /// Must match `MacroRecorder.selfEventTag` so playback is never re-recorded.
    private static let selfEventTag: Int64 = 0x1337

    /// Emergency-stop key codes (work from any app): F12 and Escape.
    static let stopKeyCodes: Set<UInt16> = [111, 53]

    @Published private(set) var isPlaying = false

    /// Global hotkey that toggles playback of the last primed profile.
    var triggerKeyCode: UInt16 = 103   // F11 by default

    private var playbackTask: Task<Void, Never>?
    private var isStopped = false

    private let eventSource = CGEventSource(stateID: .hidSystemState)

    private var globalStopMonitor: Any?
    private var localStopMonitor: Any?
    private var globalTriggerMonitor: Any?
    private var localTriggerMonitor: Any?

    /// Most recent (events, repeatCount, speed) — used by the trigger hotkey.
    private var lastProfile: (events: [MacroEvent], repeatCount: Int, speed: Double)?

    // MARK: - Lifecycle

    init() {
        installHotkeyMonitors()
    }

    deinit {
        NSEvent.removeMonitor(globalStopMonitor)
        NSEvent.removeMonitor(localStopMonitor)
        NSEvent.removeMonitor(globalTriggerMonitor)
        NSEvent.removeMonitor(localTriggerMonitor)
    }

    // MARK: - Profile priming

    /// Keeps the player in sync with the current UI state so the global
    /// trigger hotkey can (re)start playback of the right macro.
    func primeProfile(events: [MacroEvent], repeatCount: Int, speed: Double) {
        lastProfile = (events, repeatCount, speed)
    }

    /// Toggle playback of the primed profile (global trigger hotkey).
    func togglePlayback() {
        if isPlaying {
            stopPlayback()
        } else if let profile = lastProfile, !profile.events.isEmpty {
            play(events: profile.events,
                 repeatCount: profile.repeatCount,
                 speed: profile.speed)
        }
    }

    // MARK: - Playback

    /// Plays `events` `repeatCount` times at `speed`× rate.
    /// A repeatCount of 0 means "loop forever until stopped".
    func play(events: [MacroEvent], repeatCount: Int, speed: Double) {
        stopPlayback()
        guard !events.isEmpty else { return }
        lastProfile = (events, repeatCount, speed)
        isStopped = false
        isPlaying = true

        let loops = (repeatCount == 0) ? Int.max : max(1, repeatCount)
        let rate = max(0.05, speed)

        playbackTask = Task { [weak self] in
            var completed = 0
            while completed < loops {
                guard let self, !self.isStopped else { return }
                for event in events {
                    guard !self.isStopped else { return }

                    // Wait out the inter-event delay (scaled by speed).
                    let seconds = event.delay / rate
                    if seconds > 0 {
                        let nanoseconds = UInt64(seconds * 1_000_000_000)
                        if nanoseconds > 0 {
                            do {
                                try await Task.sleep(nanoseconds: nanoseconds)
                            } catch {
                                return   // task cancelled (emergency stop)
                            }
                            if self.isStopped { return }
                        }
                    }

                    // Pure "Delay" steps just consume their own wait.
                    guard event.type != .delay else { continue }
                    self.post(event)
                }
                completed += 1
            }
            if let self {
                Task { @MainActor in self.isPlaying = false }
            }
        }
    }

    func stopPlayback() {
        isStopped = true
        playbackTask?.cancel()
        playbackTask = nil
        isPlaying = false
    }

    // MARK: - Event posting

    private func post(_ e: MacroEvent) {
        let flags = CGEventFlags(rawValue: e.flags)
        let location = CGPoint(x: e.x, y: e.y)
        var event: CGEvent?

        switch e.type {
        case .keyDown:
            event = CGEvent(keyboardEventSource: eventSource, virtualKey: e.keyCode, keyDown: true)
        case .keyUp:
            event = CGEvent(keyboardEventSource: eventSource, virtualKey: e.keyCode, keyDown: false)
        case .flagsChanged:
            event = CGEvent(keyboardEventSource: eventSource, virtualKey: e.keyCode, keyDown: true)
        case .leftMouseDown:
            event = CGEvent(mouseEventSource: eventSource, mouseType: .leftMouseDown,
                            mouseCursorPosition: location, mouseButton: .left)
        case .leftMouseUp:
            event = CGEvent(mouseEventSource: eventSource, mouseType: .leftMouseUp,
                            mouseCursorPosition: location, mouseButton: .left)
        case .rightMouseDown:
            event = CGEvent(mouseEventSource: eventSource, mouseType: .rightMouseDown,
                            mouseCursorPosition: location, mouseButton: .right)
        case .rightMouseUp:
            event = CGEvent(mouseEventSource: eventSource, mouseType: .rightMouseUp,
                            mouseCursorPosition: location, mouseButton: .right)
        case .mouseMoved:
            event = CGEvent(mouseEventSource: eventSource, mouseType: .mouseMoved,
                            mouseCursorPosition: location, mouseButton: .left)
        case .delay:
            return
        }

        guard let event else { return }
        event.flags = flags
        // Tag so the recorder ignores our own synthetic events.
        event.setIntegerValueField(.eventSourceUserData, value: Self.selfEventTag)
        event.post(tap: .cghidEventTap)
    }

    // MARK: - Hotkey monitors

    private func installHotkeyMonitors() {
        // Emergency stop: fires regardless of which app is focused.
        globalStopMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if Self.stopKeyCodes.contains(event.keyCode) {
                self?.stopPlayback()
            }
        }
        localStopMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if Self.stopKeyCodes.contains(event.keyCode) {
                self?.stopPlayback()
                return nil   // swallow so F12/Esc don't reach the window
            }
            return event
        }

        // Trigger: start/stop the primed profile from any app.
        globalTriggerMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if let self, event.keyCode == self.triggerKeyCode {
                self.togglePlayback()
            }
        }
        localTriggerMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if let self, event.keyCode == self.triggerKeyCode {
                self.togglePlayback()
                return nil
            }
            return event
        }
    }
}
