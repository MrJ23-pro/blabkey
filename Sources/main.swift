import AppKit
import AVFoundation
import Combine
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let store = Store()
    private let setup = SetupModel()
    private lazy var controller = DictationController(store: store)
    private var statusItem: NSStatusItem!
    private var window: NSWindow?
    private var overlay: NSPanel!
    private var bag = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = editMenu()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        makeOverlay()

        let monitor = controller.monitor
        store.$dictationKey.sink { key in monitor.update { $0.dictation = key } }.store(in: &bag)
        store.$handsFreeKey.sink { key in monitor.update { $0.handsFree = key } }.store(in: &bag)
        store.$pasteLastKey.sink { key in monitor.update { $0.pasteLast = key } }.store(in: &bag)
        store.$appearance.sink { choice in
            NSApp.appearance = choice == .auto ? nil : NSAppearance(named: choice == .dark ? .darkAqua : .aqua)
        }.store(in: &bag)
        // @Published prévient avant le changement : on relit au tour suivant.
        store.$logo.combineLatest(store.$customLogo).receive(on: DispatchQueue.main).sink { [weak self] _ in self?.updateIcon() }.store(in: &bag)
        controller.$phase.removeDuplicates().sink { [weak self] in self?.phaseChanged($0) }.store(in: &bag)

        // L'autorisation peut arriver plus tard : on réessaie jusqu'à ce que l'écoute démarre.
        Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { timer in
            MainActor.assumeIsolated {
                if AXIsProcessTrusted(), self.controller.monitor.start() { timer.invalidate() }
            }
        }.fire()
        Task {
            await setup.refresh(store.localeID)
            if !setup.ready { showWindow() }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showWindow(); return true }

    private func phaseChanged(_ phase: DictationController.Phase) {
        if phase == .idle { overlay.orderOut(nil); return }
        if overlay.isVisible { return }
        let mouse = NSEvent.mouseLocation
        if let frame = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame {
            overlay.setFrameOrigin(NSPoint(x: frame.midX - overlay.frame.width / 2, y: store.barOnTop ? frame.maxY - overlay.frame.height - 12 : frame.minY + 12))
        }
        overlay.orderFrontRegardless()
    }

    private func updateIcon() {
        let image = store.logoImage(size: 18)
        image.accessibilityDescription = App.name
        statusItem.button?.image = image
    }

    private func makeOverlay() {
        overlay = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: 110),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        overlay.isOpaque = false
        overlay.backgroundColor = .clear
        overlay.hasShadow = false
        overlay.level = .statusBar
        overlay.ignoresMouseEvents = true
        overlay.hidesOnDeactivate = false
        overlay.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        overlay.contentView = NSHostingView(rootView: OverlayView(controller: controller, store: store))
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        var listening = false
        if case .listening = controller.phase { listening = true }
        add(menu, listening ? "Terminer la dictée" : "Dicter en mains libres", #selector(toggle))
        let copy = add(menu, "Copier la dernière dictée", #selector(copyLast))
        copy.isEnabled = !store.history.isEmpty
        menu.autoenablesItems = false
        menu.addItem(.separator())
        for id in ["fr_FR", "en_US"] {
            let item = add(menu, languageName(id), #selector(pickLanguage(_:)))
            item.representedObject = id
            item.state = store.localeID == id ? .on : .off
        }
        menu.addItem(.separator())
        add(menu, "Ouvrir \(App.name)…", #selector(showWindow))
        add(menu, "Quitter", #selector(NSApplication.terminate(_:)), target: NSApp)
    }

    @discardableResult private func add(_ menu: NSMenu, _ title: String, _ action: Selector, target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = target ?? self
        menu.addItem(item)
        return item
    }

    @objc private func toggle() { controller.toggleHandsFree() }
    @objc private func copyLast() { if let last = store.history.first { TextInserter.copy(last.text) } }
    @objc private func pickLanguage(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String else { return }
        store.localeID = id
        Task { if await SpeechModels.status(id) != .ready { showWindow() } }
    }

    func windowWillClose(_ notification: Notification) { window = nil }

    @objc func showWindow() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 560),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = App.name
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: MainView(store: store, setup: setup, controller: controller))
            w.delegate = self
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Sans barre de menus visible, ⌘C, ⌘V et ⌘W ont quand même besoin d'un menu.
    private func editMenu() -> NSMenu {
        let main = NSMenu(), holder = NSMenuItem(), edit = NSMenu(title: "Édition")
        for (title, action, key) in [("Annuler", "undo:", "z"), ("Couper", "cut:", "x"), ("Copier", "copy:", "c"), ("Coller", "paste:", "v"),
                                     ("Tout sélectionner", "selectAll:", "a"), ("Fermer", "performClose:", "w"), ("Quitter", "terminate:", "q")] {
            edit.addItem(withTitle: title, action: Selector((action)), keyEquivalent: key)
        }
        holder.submenu = edit
        main.addItem(holder)
        return main
    }
}

/// Outil de vérification : transcrit un fichier audio sans ouvrir l'interface.
/// `Blabkey --transcribe fichier.wav en_US`
func transcribeFile(_ path: String, _ locale: String) async -> Int32 {
    do {
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
        let (stream, feed) = AsyncStream.makeStream(of: AVAudioPCMBuffer.self)
        while file.framePosition < file.length {
            guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096) else { break }
            try file.read(into: buffer)
            feed.yield(buffer)
        }
        feed.finish()
        let started = Date()
        let raw = try await Transcriber.run(audio: stream, localeID: locale, vocabulary: []) { _ in }
        print("brut    : \(raw)")
        print("nettoyé : \(TextProcessor.process(raw, options: .init(language: String(locale.prefix(2)))))")
        print(String(format: "durée audio %.1f s, transcrit en %.2f s", Double(file.length) / file.fileFormat.sampleRate, Date().timeIntervalSince(started)))
        return 0
    } catch { print("Erreur : \(error.localizedDescription)"); return 1 }
}

let arguments = CommandLine.arguments
if arguments.count == 4, arguments[1] == "--transcribe" {
    Task { exit(await transcribeFile(arguments[2], arguments[3])) }
    dispatchMain()
}
let delegate = MainActor.assumeIsolated { AppDelegate() }
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()
