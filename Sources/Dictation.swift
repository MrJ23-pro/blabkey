import AppKit
import AVFoundation

/// Relie la touche, le micro, la transcription et l'insertion.
@MainActor final class DictationController: ObservableObject {
    enum Phase: Equatable { case idle, listening(handsFree: Bool), working, notice(String, isError: Bool) }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var partial = ""
    @Published private(set) var levels = [Float](repeating: 0, count: 22)

    let store: Store
    let monitor = HotkeyMonitor()
    private var machine = HotkeyMachine()
    private let microphone = Microphone()
    private var session = 0
    private var startedAt = Date()
    private var task: Task<Void, Never>?
    private var noticeTimer: DispatchWorkItem?

    init(store: Store) {
        self.store = store
        monitor.onInput = { [weak self] in self?.receive($0) }
        monitor.onCommand = { [weak self] in
            switch $0 {
            case .handsFree: self?.toggleHandsFree()
            case .pasteLast: self?.pasteLast()
            }
        }
    }

    private func setActive(_ active: Bool) { monitor.update { $0.active = active } }

    func pasteLast() {
        guard let last = store.history.first else { return show("Aucune dictée à recoller", isError: false) }
        if TextInserter.insert(last.text) == .copiedOnly { show("Texte copié, colle-le avec ⌘V", isError: false) }
    }

    func receive(_ input: HotkeyMachine.Input) {
        let action = machine.handle(input, at: ProcessInfo.processInfo.systemUptime)
        setActive(machine.isActive)
        switch action {
        case .none: break
        case .start: begin()
        case .armTapTimeout:
            let current = session
            DispatchQueue.main.asyncAfter(deadline: .now() + HotkeyMachine.secondTapWindow) { [weak self] in
                guard let self, self.session == current else { return }
                self.receive(.tapTimeout)
            }
        case .enterHandsFree: if case .listening = phase { phase = .listening(handsFree: true) }
        case .finish: finish()
        case .cancel: cancel()
        }
    }

    /// Démarre ou termine une dictée mains libres.
    func toggleHandsFree() {
        if machine.isActive { receive(.keyDown); receive(.keyUp) }
        else { receive(.keyDown); receive(.keyUp); receive(.keyDown); receive(.keyUp) }
    }

    private func begin() {
        noticeTimer?.cancel()
        session += 1
        let id = session
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: break
        case .notDetermined:
            abort("Autorise le micro, puis réessaie")
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
            return
        default: return abort("Micro non autorisé (voir les réglages)")
        }
        partial = ""
        levels = levels.map { _ in 0 }
        phase = .listening(handsFree: false)
        startedAt = Date()
        let audio = microphone.start(level: { value in
            Task { @MainActor [weak self] in
                guard let self, self.session == id else { return }
                self.levels = Array(self.levels.dropFirst()) + [min(1, value * 9)]
            }
        }, failed: { error in
            Task { @MainActor [weak self] in
                guard let self, self.session == id else { return }
                self.task?.cancel()
                self.abort(error.localizedDescription)
            }
        })
        let locale = store.localeID, vocabulary = store.replacements.map(\.written).filter { $0.count < 60 }
        // Une dictée encore en transcription va au bout ; la nouvelle s'insère après elle.
        let previous = task
        let showPartial: @Sendable (String) -> Void = { [weak self] text in
            Task { @MainActor in if self?.session == id { self?.partial = text } }
        }
        let began = startedAt, options = store.textOptions
        // En mode économie d'énergie, les règles simples suffisent.
        let rewrite = store.removeFillers && store.useModel && !ProcessInfo.processInfo.isLowPowerModeEnabled
        task = Task { [weak self] in
            do {
                // Un appui bref (⌘C…) ne doit pas réveiller le modèle vocal. Le son, lui, est déjà gardé.
                try await Task.sleep(for: .milliseconds(150))
                if rewrite { Rewriter.prewarm() }
                let raw = try await Transcriber.run(audio: audio, localeID: locale, vocabulary: vocabulary, partial: showPartial)
                var text = TextProcessor.clean(raw, options: options)
                if rewrite { text = await Rewriter.clean(text, localeID: locale) }
                text = TextProcessor.finish(text, options: options)
                await previous?.value
                guard let self, !Task.isCancelled else { return }
                self.deliver(text, session: id, began: began)
            } catch {
                guard let self, !Task.isCancelled, self.session == id else { return }
                self.microphone.stop()
                self.abort(error.localizedDescription)
            }
        }
    }

    private func finish() {
        guard case .listening = phase else { return }
        phase = .working
        play("Pop")
        microphone.stop()
    }

    private func cancel() {
        guard case .listening = phase else { return }
        session += 1
        task?.cancel()
        microphone.stop()
        phase = .idle
    }

    private func abort(_ message: String) {
        machine.reset()
        setActive(false)
        show(message, isError: true)
    }

    private func deliver(_ text: String, session id: Int, began: Date) {
        let current = session == id
        guard text.contains(where: { !$0.isWhitespace }) else {
            if current { show("Rien entendu", isError: false) }
            return
        }
        store.record(text, seconds: Date().timeIntervalSince(began))
        switch TextInserter.insert(text) {
        case .pasted: if current { phase = .idle }
        case .copiedOnly: if current { show("Texte copié, colle-le avec ⌘V", isError: false) }
        }
    }

    private func show(_ message: String, isError: Bool) {
        phase = .notice(message, isError: isError)
        let work = DispatchWorkItem { [weak self] in
            if case .notice = self?.phase { self?.phase = .idle }
        }
        noticeTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }

    private func play(_ name: String) {
        guard store.sounds, let sound = NSSound(named: name) else { return }
        sound.volume = 0.25
        sound.play()
    }
}
