import Foundation

/// Décide quoi faire à partir des appuis sur la touche de dictée.
/// Maintenir = parler. Double appui = mains libres. Échap = annuler.
struct HotkeyMachine {
    enum Input { case keyDown, keyUp, otherKey, escape, tapTimeout }
    enum Action: Equatable { case none, start, armTapTimeout, enterHandsFree, finish, cancel }
    enum State: Equatable { case idle, holding(since: TimeInterval), awaitingSecondTap, handsFree }

    static let holdThreshold: TimeInterval = 0.30
    static let secondTapWindow: TimeInterval = 0.35

    private(set) var state: State = .idle
    var isActive: Bool { state != .idle }

    mutating func reset() { state = .idle }

    mutating func handle(_ input: Input, at now: TimeInterval) -> Action {
        switch (state, input) {
        case (.idle, .keyDown):
            state = .holding(since: now)
            return .start
        case (.holding(let since), .keyUp):
            if now - since >= Self.holdThreshold {
                state = .idle
                return .finish
            }
            state = .awaitingSecondTap
            return .armTapTimeout
        case (.holding, .otherKey):
            // La touche sert à un raccourci classique (⌘C…), pas à dicter.
            state = .idle
            return .cancel
        case (.awaitingSecondTap, .keyDown):
            state = .handsFree
            return .enterHandsFree
        case (.awaitingSecondTap, .tapTimeout), (.awaitingSecondTap, .otherKey):
            state = .idle
            return .cancel
        case (.handsFree, .keyDown):
            state = .idle
            return .finish
        case (.holding, .escape), (.awaitingSecondTap, .escape), (.handsFree, .escape):
            state = .idle
            return .cancel
        default:
            return .none
        }
    }
}
