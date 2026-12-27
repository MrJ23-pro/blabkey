import AppKit
import Carbon.HIToolbox
import os

/// Écoute la touche de dictée dans toutes les applications (autorisation Accessibilité).
/// Aucune frappe n'est gardée : seuls les raccourcis choisis et Échap comptent.
final class HotkeyMonitor: @unchecked Sendable {
    static let ownEventMark: Int64 = 0x5061726C

    var onInput: (@MainActor (HotkeyMachine.Input) -> Void)?
    var onCommand: (@MainActor (KeyRouter.Command) -> Void)?
    private let router = OSAllocatedUnfairLock(initialState: KeyRouter())
    private var tap: CFMachPort?

    var isRunning: Bool { tap != nil }
    func update(_ change: @Sendable (inout KeyRouter) -> Void) { router.withLock { change(&$0) } }

    func start() -> Bool {
        if tap != nil { return true }
        let mask = (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: CGEventMask(mask), callback: { _, type, event, info in
            let monitor = Unmanaged<HotkeyMonitor>.fromOpaque(info!).takeUnretainedValue()
            return monitor.handle(type, event) ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        tap = port
        // Fil dédié : une interface occupée ne ralentit jamais le clavier.
        let thread = Thread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
            CFRunLoopRun()
        }
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }

    /// Renvoie vrai si l'événement doit être retenu (Échap pendant une dictée).
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        if event.getIntegerValueField(.eventSourceUserData) == Self.ownEventMark { return false }
        let kind: KeyRouter.Kind = type == .flagsChanged ? .flags : type == .keyDown ? .down : .up
        let code = event.getIntegerValueField(.keyboardEventKeycode), flags = event.flags.rawValue
        let result = router.withLock { $0.route(kind, code: code, flags: flags) }
        if result.input != nil || result.command != nil {
            DispatchQueue.main.async {
                if let input = result.input { self.onInput?(input) }
                if let command = result.command { self.onCommand?(command) }
            }
        }
        return result.swallow
    }
}

/// Insère le texte dans l'application active par un collage, puis rend le presse-papiers.
@MainActor enum TextInserter {
    enum Outcome { case pasted, copiedOnly }
    private static var saved: [NSPasteboardItem]?
    private static var restore: DispatchWorkItem?

    static func insert(_ text: String) -> Outcome {
        let board = NSPasteboard.general
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled() else {
            copy(text)
            return .copiedOnly
        }
        // Deux dictées rapprochées : on garde le presse-papiers d'origine, pas notre texte.
        if restore == nil { saved = snapshot(board) }
        restore?.cancel()

        let item = NSPasteboardItem()
        item.setString(needsLeadingSpace(before: text) ? " " + text : text, forType: .string)
        // Convention suivie par les gestionnaires de presse-papiers pour ignorer ce contenu.
        item.setString("", forType: .init("org.nspasteboard.TransientType"))
        board.clearContents()
        board.writeObjects([item])
        let ours = board.changeCount
        postPaste()

        let work = DispatchWorkItem {
            restore = nil
            // Si l'utilisateur a copié autre chose entre-temps, on n'y touche pas.
            if board.changeCount == ours {
                board.clearContents()
                if let items = saved, !items.isEmpty { board.writeObjects(items) }
            }
            saved = nil
        }
        restore = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
        return .pasted
    }

    static func copy(_ text: String) {
        restore?.cancel(); restore = nil; saved = nil
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private static func snapshot(_ board: NSPasteboard) -> [NSPasteboardItem] {
        (board.pasteboardItems ?? []).map { old in
            let new = NSPasteboardItem()
            for type in old.types { if let data = old.data(forType: type) { new.setData(data, forType: type) } }
            return new
        }
    }

    private static func postPaste() {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: down)
            event?.flags = .maskCommand
            event?.setIntegerValueField(.eventSourceUserData, value: HotkeyMonitor.ownEventMark)
            event?.post(tap: .cgSessionEventTap)
        }
    }

    /// Lit seulement le caractère placé avant le curseur, pour ne pas coller deux mots.
    private static func needsLeadingSpace(before text: String) -> Bool {
        guard let first = text.first, first.isLetter || first.isNumber else { return false }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.15)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return false }
        let field = value as! AXUIElement
        AXUIElementSetMessagingTimeout(field, 0.15)
        var rangeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, &rangeValue) == .success,
              let rangeValue, CFGetTypeID(rangeValue) == AXValueGetTypeID() else { return false }
        var range = CFRange()
        guard AXValueGetValue(rangeValue as! AXValue, .cfRange, &range), range.location > 0 else { return false }
        var before = CFRange(location: range.location - 1, length: 1)
        guard let parameter = AXValueCreate(.cfRange, &before) else { return false }
        var character: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(field, kAXStringForRangeParameterizedAttribute as CFString,
                                                         parameter, &character) == .success,
              let last = (character as? String)?.last else { return false }
        return !last.isWhitespace && !"([{«\"'’/-_@#".contains(last)
    }
}
