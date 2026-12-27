import Foundation

/// Un raccourci : une touche de modification seule (⌘ droite…) ou une touche avec ⌘, ⌥, ⌃, ⇧.
struct Shortcut: Codable, Equatable {
    var keyCode: Int64
    var modifiers: UInt64 = 0
    var label: String

    static let command: UInt64 = 0x100000, option: UInt64 = 0x80000, control: UInt64 = 0x40000, shift: UInt64 = 0x20000
    static let allModifiers = command | option | control | shift
    static let rightCommand = Shortcut(keyCode: 54, label: "⌘ droite")

    /// Touches utilisables seules, avec le bit qui distingue la gauche de la droite.
    /// ⇧ est absente : elle déclencherait le micro à chaque majuscule.
    static let soloKeys: [Int64: (flag: UInt64, label: String)] = [
        54: (0x10, "⌘ droite"), 55: (0x8, "⌘ gauche"), 61: (0x40, "⌥ droite"), 58: (0x20, "⌥ gauche"),
        62: (0x2000, "⌃ droite"), 59: (0x1, "⌃ gauche"), 63: (0x800000, "fn 🌐"),
    ]
    static let namedKeys: [Int64: String] = [
        49: "Espace", 36: "↩", 48: "⇥", 51: "⌫", 117: "⌦", 123: "←", 124: "→", 125: "↓", 126: "↑",
        115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10",
        103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
    ]

    var isSolo: Bool { Self.soloKeys[keyCode] != nil }

    static func solo(_ code: Int64) -> Shortcut? { soloKeys[code].map { Shortcut(keyCode: code, label: $0.label) } }

    /// Nil si la touche seule gênerait la frappe normale.
    static func combo(code: Int64, flags: UInt64, character: String) -> Shortcut? {
        let mods = flags & allModifiers
        let isFunctionKey = namedKeys[code]?.first == "F"
        guard isFunctionKey || mods & (command | option | control) != 0 else { return nil }
        let symbols = [(control, "⌃"), (option, "⌥"), (shift, "⇧"), (command, "⌘")].filter { mods & $0.0 != 0 }.map(\.1).joined()
        return Shortcut(keyCode: code, modifiers: mods, label: symbols + (namedKeys[code].map { $0.count > 1 ? " " + $0 : $0 } ?? character.uppercased()).trimmingCharacters(in: symbols.isEmpty ? .whitespaces : []))
    }

    func matches(_ code: Int64, _ flags: UInt64) -> Bool { !isSolo && code == keyCode && flags & Self.allModifiers == modifiers }
    static func == (a: Shortcut, b: Shortcut) -> Bool { a.keyCode == b.keyCode && a.modifiers == b.modifiers }
}

/// Traduit les événements du clavier. Séparé du système pour pouvoir être testé.
struct KeyRouter {
    enum Kind { case flags, down, up }
    enum Command { case handsFree, pasteLast }
    struct Result: Equatable {
        var input: HotkeyMachine.Input?
        var command: Command?
        var swallow = false
    }

    var dictation = Shortcut.rightCommand { didSet { isDown = false } }
    var handsFree: Shortcut?
    var pasteLast: Shortcut?
    var active = false
    var paused = false
    private var isDown = false
    private var held = Set<Int64>()

    mutating func route(_ kind: Kind, code: Int64, flags: UInt64) -> Result {
        if kind == .up, held.remove(code) != nil {
            // La touche a été retenue à l'appui : son relâchement l'est aussi.
            guard isDown, !dictation.isSolo, code == dictation.keyCode else { return Result(swallow: true) }
            isDown = false
            return Result(input: .keyUp, swallow: true)
        }
        if paused { return Result() }
        switch kind {
        case .up: return Result()
        case .flags:
            guard dictation.isSolo else { return Result() }
            guard code == dictation.keyCode, let flag = Shortcut.soloKeys[code]?.flag else {
                return Result(input: active ? .otherKey : nil)
            }
            let down = flags & flag != 0
            guard down != isDown else { return Result() }
            isDown = down
            return Result(input: down ? .keyDown : .keyUp)
        case .down:
            if held.contains(code) { return Result(swallow: true) } // répétition automatique
            if dictation.matches(code, flags) {
                held.insert(code)
                isDown = true
                return Result(input: .keyDown, swallow: true)
            }
            for (shortcut, command) in [(handsFree, Command.handsFree), (pasteLast, .pasteLast)] where shortcut?.matches(code, flags) == true {
                held.insert(code)
                return Result(input: isDown ? .otherKey : nil, command: command, swallow: true)
            }
            if code == 53, active { return Result(input: .escape, swallow: true) }
            // 179 : événement que la touche 🌐 émet en plus de fn.
            return Result(input: (active || isDown) && code != 179 ? .otherKey : nil)
        }
    }
}
