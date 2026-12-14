import Foundation
import CoreGraphics

// MARK: - EventType

enum EventType: String, Codable, CaseIterable {
    case keyDown
    case keyUp
    case flagsChanged
    case leftMouseDown
    case leftMouseUp
    case rightMouseDown
    case rightMouseUp
    case mouseMoved
    case delay
}

// MARK: - MacroEvent

struct MacroEvent: Identifiable, Codable, Equatable {
    let id: UUID
    var type: EventType
    var keyCode: UInt16
    var flags: UInt64
    var x: Double
    var y: Double
    /// Seconds to wait before this event fires (0 = fire immediately).
    var delay: TimeInterval

    init(id: UUID = UUID(),
         type: EventType,
         keyCode: UInt16 = 0,
         flags: UInt64 = 0,
         x: Double = 0,
         y: Double = 0,
         delay: TimeInterval = 0) {
        self.id = id
        self.type = type
        self.keyCode = keyCode
        self.flags = flags
        self.x = x
        self.y = y
        self.delay = delay
    }

    /// Human-readable description shown in the event table.
    var actionDescription: String {
        switch type {
        case .keyDown:        return "Key Down: \(Self.keyName(keyCode))"
        case .keyUp:          return "Key Up: \(Self.keyName(keyCode))"
        case .flagsChanged:   return "Modifier: \(Self.keyName(keyCode))"
        case .leftMouseDown:  return "Left Click (\(Int(x)), \(Int(y)))"
        case .leftMouseUp:    return "Left Release (\(Int(x)), \(Int(y)))"
        case .rightMouseDown: return "Right Click (\(Int(x)), \(Int(y)))"
        case .rightMouseUp:   return "Right Release (\(Int(x)), \(Int(y)))"
        case .mouseMoved:     return "Move to (\(Int(x)), \(Int(y)))"
        case .delay:          return "Delay"
        }
    }

    /// Maps common virtual key codes to display names.
    /// (Codes are layout-agnostic hardware key codes, per events.h.)
    static func keyName(_ keyCode: UInt16) -> String {
        let names: [UInt16: String] = [
            // Letters
            0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X",
            8: "C", 9: "V", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R",
            16: "Y", 17: "T", 31: "O", 32: "U", 34: "I", 35: "P", 37: "L",
            38: "J", 45: "N", 46: "M",
            // Numbers
            18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7",
            28: "8", 25: "9", 29: "0",
            // Symbols
            24: "=", 27: "-", 30: "]", 33: "[", 39: "\'", 40: ";", 41: ",",
            42: "\\", 43: "/", 44: "`", 47: ".",
            // Special keys
            36: "Return", 48: "Tab", 49: "Space", 51: "Backspace",
            53: "Escape", 55: "Command", 56: "Shift", 57: "Caps Lock",
            58: "Option", 59: "Control",
            60: "Right Shift", 61: "Right Option", 62: "Right Control",
            76: "Keypad Enter", 117: "Forward Delete",
            // Arrows
            123: "Left Arrow", 124: "Right Arrow", 125: "Down Arrow", 126: "Up Arrow",
            // Function keys
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
            98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
            116: "F13", 119: "F15", 121: "F16"
        ]
        return names[keyCode] ?? "Key 0x\(String(keyCode, radix: 16).uppercased())"
    }
}

// MARK: - MacroProfile

struct MacroProfile: Codable {
    var name: String
    var events: [MacroEvent]
    /// Number of times to loop playback. 0 = infinite (until stopped).
    var repeatCount: Int
    /// Playback speed multiplier (1.0 = real time).
    var speed: Double
}
