import SwiftUI
import AVFoundation
import ServiceManagement
import UniformTypeIdentifiers

/// Petite barre flottante affichée pendant la dictée.
struct OverlayView: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var store: Store
    private var ink: Color { store.whiteBar ? .black : .white }
    private var paper: Color { store.whiteBar ? .white : .black }

    var body: some View {
        ZStack {
            if controller.phase != .idle {
                content
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .foregroundStyle(ink)
                    .background(paper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(ink.opacity(0.22)))
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: store.barOnTop ? .top : .bottom)
    }

    @ViewBuilder private var content: some View {
        switch controller.phase {
        case .idle: EmptyView()
        case .listening(let handsFree):
            VStack(spacing: 8) {
                if store.liveText, !controller.partial.isEmpty {
                    Text(controller.partial).lineLimit(2).truncationMode(.head).multilineTextAlignment(.center).frame(maxWidth: 420)
                }
                HStack(spacing: 12) {
                    Waveform(levels: controller.levels, color: ink)
                    if handsFree { Text("Échap pour annuler").font(.system(size: 11)).opacity(0.6) }
                }
            }
        case .working: Text("Un instant…")
        case .notice(let message, _): Text(message)
        }
    }
}

/// Dessinée d'un seul trait plutôt qu'en vues séparées : moins de travail à chaque image.
struct Waveform: View {
    var levels: [Float]
    var color: Color
    var body: some View {
        Canvas { context, size in
            var path = Path()
            for (i, level) in levels.enumerated() {
                let h = 3 + (size.height - 3) * CGFloat(level)
                path.addRoundedRect(in: CGRect(x: CGFloat(i) * 6, y: (size.height - h) / 2, width: 3, height: h), cornerSize: CGSize(width: 1.5, height: 1.5))
            }
            context.fill(path, with: .color(color))
        }.frame(width: CGFloat(levels.count) * 6 - 3, height: 20).accessibilityLabel("Écoute en cours")
    }
}

@MainActor final class SetupModel: ObservableObject {
    @Published var microphone = false
    @Published var accessibility = false
    @Published var askedAccessibility = false
    @Published var language: SpeechModels.Status?
    @Published var progress: Double?
    @Published var installError: String?

    var ready: Bool { microphone && accessibility && language == .ready }

    func refresh(_ locale: String) async {
        microphone = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        accessibility = AXIsProcessTrusted()
        language = await SpeechModels.status(locale)
    }
    func askMicrophone() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { ok in Task { @MainActor in self.microphone = ok } }
        } else { open("Privacy_Microphone") }
    }
    func askAccessibility() {
        askedAccessibility = true
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        if !AXIsProcessTrustedWithOptions([key: true] as CFDictionary) { open("Privacy_Accessibility") }
    }
    private func open(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
    func install(_ locale: String) async {
        progress = 0
        installError = nil
        var watcher: Task<Void, Never>?
        do {
            let (stream, feed) = AsyncStream.makeStream(of: Progress.self)
            watcher = Task {
                for await p in stream {
                    while !Task.isCancelled, !p.isFinished {
                        progress = p.fractionCompleted
                        try? await Task.sleep(for: .milliseconds(300))
                    }
                }
            }
            defer { feed.finish() }
            try await SpeechModels.install(locale) { feed.yield($0) }
        } catch { installError = error.localizedDescription }
        watcher?.cancel()
        progress = nil
        await refresh(locale)
    }
}

enum Tab: String, CaseIterable {
    case home = "Accueil", dictionary = "Dictionnaire", history = "Historique", personalize = "Personnaliser", settings = "Réglages"
    var symbol: String {
        switch self {
        case .home: "house"
        case .dictionary: "book.closed"
        case .history: "clock"
        case .personalize: "paintbrush"
        case .settings: "gearshape"
        }
    }
}

struct MainView: View {
    @ObservedObject var store: Store
    @ObservedObject var setup: SetupModel
    var controller: DictationController
    @State var tab = Tab.home

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 9) {
                    LogoView(store: store, size: 22)
                    Text(App.name).font(.system(size: 15, weight: .bold))
                }.padding(.leading, 10).padding(.bottom, 18)
                ForEach(Tab.allCases, id: \.self) { item in
                    Button { tab = item } label: {
                        HStack(spacing: 9) {
                            Image(systemName: item.symbol).font(.system(size: 12)).frame(width: 18)
                            Text(item.rawValue).font(.system(size: 13, weight: .medium))
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10).frame(height: 32)
                        .foregroundStyle(tab == item ? Theme.paper : Theme.ink)
                        .background(tab == item ? Theme.ink : .clear, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(tab == item ? .isSelected : [])
                }
                Spacer()
            }
            .padding(.horizontal, 12).padding(.top, 52).frame(width: 184)
            Theme.line.frame(width: 1)
            Group {
                switch tab {
                case .home: HomeTab(store: store, setup: setup)
                case .dictionary: DictionaryTab(store: store)
                case .history: HistoryTab(store: store)
                case .personalize: PersonalizeTab(store: store, controller: controller)
                case .settings: SettingsTab(store: store)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 720, minHeight: 500)
        .foregroundStyle(Theme.ink).background(Theme.paper).tint(Theme.ink).toggleStyle(InkToggle())
        .ignoresSafeArea()
        .task(id: store.localeID) {
            // On ne surveille les autorisations que tant qu'il en manque une.
            repeat {
                await setup.refresh(store.localeID)
                if setup.ready { return }
                try? await Task.sleep(for: .seconds(2))
            } while !Task.isCancelled
        }
    }
}

private struct HomeTab: View {
    @ObservedObject var store: Store
    @ObservedObject var setup: SetupModel
    @State private var trial = ""

    var body: some View {
        Page(title: "Parle, ça s'écrit.") {
            HStack(spacing: 8) {
                Text("Maintiens")
                Keycap(label: store.dictationKey.label)
                Text("parle, puis relâche.")
            }.font(.system(size: 14))
            Text("Double appui pour garder les mains libres. Échap pour annuler.")
                .font(.system(size: 12)).foregroundStyle(Theme.soft).padding(.top, 8)

            if !setup.ready, setup.language != nil {
                SectionTitle(text: "À terminer")
                if !setup.microphone {
                    Row(title: "Micro", detail: "Pour entendre ta voix") {
                        Button("Autoriser") { setup.askMicrophone() }.buttonStyle(SolidButton())
                    }
                }
                if !setup.accessibility {
                    Row(title: "Accessibilité", detail: accessibilityDetail) {
                        Button("Autoriser") { setup.askAccessibility() }.buttonStyle(SolidButton())
                    }
                }
                if setup.language != .ready {
                    Row(title: languageName(store.localeID), detail: languageDetail) {
                        if let p = setup.progress { ProgressView(value: p).frame(width: 110) }
                        else if setup.language != .unsupported {
                            Button("Télécharger") { Task { await setup.install(store.localeID) } }.buttonStyle(SolidButton())
                        }
                    }
                }
            }

            SectionTitle(text: "Essaie ici")
            TextEditor(text: $trial).font(.system(size: 14)).scrollContentBackground(.hidden).padding(10).frame(height: 130)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.ink.opacity(0.25))).padding(.top, 6)
            Text("Ta voix est transcrite sur ce Mac et n'est jamais envoyée.")
                .font(.system(size: 12)).foregroundStyle(Theme.soft).padding(.top, 12)
        }
    }

    private var accessibilityDetail: String {
        setup.askedAccessibility
            ? "Déjà cochée ? Retire \(App.name) de la liste avec « − », puis autorise à nouveau"
            : "Pour détecter ta touche et écrire dans tes applis"
    }
    private var languageDetail: String {
        if let error = setup.installError { return error }
        return setup.language == .unsupported ? "Langue non disponible sur ce Mac" : "Gratuit, fourni par Apple, à télécharger une fois"
    }
}

func languageName(_ id: String) -> String {
    (Locale(identifier: "fr_FR").localizedString(forIdentifier: id) ?? id).capitalized(with: Locale(identifier: "fr_FR"))
}

struct Keycap: View {
    var label: String
    var body: some View {
        Text(label).font(.system(size: 12, weight: .semibold)).padding(.horizontal, 9).frame(height: 26)
            .foregroundStyle(Theme.paper).background(Theme.ink, in: RoundedRectangle(cornerRadius: 7))
    }
}

private struct DictionaryTab: View {
    @ObservedObject var store: Store
    @State private var spoken = ""
    @State private var written = ""

    var body: some View {
        Page(title: "Dictionnaire") {
            Text("Noms mal compris, abréviations, phrases toutes faites : choisis ce qui doit s'écrire.")
                .font(.system(size: 13)).foregroundStyle(Theme.soft).padding(.bottom, 16)
            HStack(spacing: 8) {
                Field(prompt: "Quand je dis", text: $spoken)
                Field(prompt: "Écrire", text: $written).onSubmit(add)
                Button("Ajouter", action: add).buttonStyle(SolidButton()).disabled(!valid)
            }.padding(.bottom, 10)
            ForEach(store.replacements) { item in
                Row(title: item.spoken, detail: item.written) {
                    IconButton(title: "Supprimer", symbol: "trash") { store.replacements.removeAll { $0.id == item.id } }
                }
            }
        }
    }
    private var valid: Bool {
        !spoken.trimmingCharacters(in: .whitespaces).isEmpty && !written.trimmingCharacters(in: .whitespaces).isEmpty
    }
    private func add() {
        guard valid else { return }
        let key = spoken.trimmingCharacters(in: .whitespaces)
        store.replacements.removeAll { $0.spoken.caseInsensitiveCompare(key) == .orderedSame }
        store.replacements.append(.init(spoken: key, written: written))
        spoken = ""; written = ""
    }
}

private struct HistoryTab: View {
    @ObservedObject var store: Store
    @State private var confirmClear = false

    var body: some View {
        Page(title: "Historique") {
            Row(title: "Garder mes dictées", detail: "Les \(Store.historyLimit) dernières, sur ce Mac uniquement") {
                if !store.history.isEmpty { Button("Tout effacer") { confirmClear = true }.buttonStyle(SolidButton(filled: false)) }
                Toggle("Garder mes dictées", isOn: $store.keepHistory)
            }
            if store.history.isEmpty {
                Text("Tes dictées apparaîtront ici.").font(.system(size: 13)).foregroundStyle(Theme.soft).padding(.top, 20)
            }
            LazyVStack(spacing: 0) {
                ForEach(store.history) { item in
                    HStack(alignment: .top, spacing: 2) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.text).font(.system(size: 13)).textSelection(.enabled)
                            Text(item.date.formatted(.dateTime.day().month().hour().minute().locale(Locale(identifier: "fr_FR"))))
                                .font(.system(size: 11)).foregroundStyle(Theme.soft)
                        }
                        Spacer(minLength: 12)
                        IconButton(title: "Copier", symbol: "doc.on.doc") { TextInserter.copy(item.text) }
                        IconButton(title: "Supprimer", symbol: "trash") { store.delete(item.id) }
                    }.padding(.vertical, 12).overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
                }
            }
        }
        .confirmationDialog("Effacer tout l'historique ?", isPresented: $confirmClear) {
            Button("Tout effacer", role: .destructive) { store.clearHistory() }
            Button("Annuler", role: .cancel) {}
        }
    }
}

private struct PersonalizeTab: View {
    @ObservedObject var store: Store
    var controller: DictationController
    @State private var logoError = false

    var body: some View {
        Page(title: "Personnaliser") {
            SectionTitle(text: "Raccourcis").padding(.top, -26)
            Row(title: "Dicter", detail: "À maintenir pendant que tu parles") {
                ShortcutRecorder(shortcut: Binding(get: { store.dictationKey }, set: { if let s = $0 { store.dictationKey = s } }),
                                 allowsSolo: true, others: [store.handsFreeKey, store.pasteLastKey], monitor: controller.monitor)
            }
            if store.dictationKey.keyCode == 63 {
                Text("Dans Réglages Système › Clavier, mets « Appuyer sur 🌐 » sur « Ne rien faire ».")
                    .font(.system(size: 12)).foregroundStyle(Theme.soft).padding(.top, 8)
            }
            Row(title: "Mains libres", detail: "Un appui pour commencer, un autre pour finir") {
                ShortcutRecorder(shortcut: $store.handsFreeKey, allowsSolo: false, others: [store.dictationKey, store.pasteLastKey], monitor: controller.monitor)
            }
            Row(title: "Recoller la dernière dictée") {
                ShortcutRecorder(shortcut: $store.pasteLastKey, allowsSolo: false, others: [store.dictationKey, store.handsFreeKey], monitor: controller.monitor)
            }

            SectionTitle(text: "Logo")
            HStack(spacing: 10) {
                ForEach(LogoMark.allCases, id: \.self) { mark in
                    Button { choose(mark) } label: {
                        VStack(spacing: 8) {
                            logoPreview(mark).frame(width: 34, height: 34)
                            Text(mark.label).font(.system(size: 11, weight: .medium)).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity).frame(height: 84)
                        .foregroundStyle(store.logo == mark ? Theme.paper : Theme.ink)
                        .background(store.logo == mark ? Theme.ink : Theme.fill, in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(store.logo == mark ? .isSelected : [])
                }
            }.padding(.top, 8)
            Text(logoError ? "Cette image n'a pas pu être lue." : "Il s'affiche ici et dans la barre de menus.")
                .font(.system(size: 12)).foregroundStyle(Theme.soft).padding(.top, 10)

            SectionTitle(text: "Apparence")
            Row(title: "Thème") { Segments(options: Appearance.allCases.map { ($0, $0.label) }, selection: $store.appearance) }
            Row(title: "Barre de dictée") { Segments(options: [(false, "Noire"), (true, "Blanche")], selection: $store.whiteBar) }
            Row(title: "Position de la barre") { Segments(options: [(false, "En bas"), (true, "En haut")], selection: $store.barOnTop) }
            Row(title: "Afficher le texte pendant que je parle") { Toggle("Afficher le texte pendant que je parle", isOn: $store.liveText) }
        }
    }

    @ViewBuilder private func logoPreview(_ mark: LogoMark) -> some View {
        if mark != .custom { Image(nsImage: mark.image(size: 34)).resizable() }
        else if let image = store.customLogo { Image(nsImage: image).resizable() }
        else { Image(systemName: "plus").font(.system(size: 18)) }
    }

    private func choose(_ mark: LogoMark) {
        logoError = false
        // Un premier clic reprend l'image déjà importée, un second permet d'en changer.
        guard mark == .custom, store.logo == .custom || store.customLogo == nil else { store.logo = mark; return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = "Choisis une image, de préférence carrée"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        logoError = !store.importLogo(from: url)
    }
}

/// Bouton qui enregistre le prochain raccourci tapé.
struct ShortcutRecorder: View {
    @Binding var shortcut: Shortcut?
    var allowsSolo: Bool
    var others: [Shortcut?]
    var monitor: HotkeyMonitor
    @State private var recording = false
    @State private var hint: String?
    @State private var solo: Shortcut?
    @State private var listener: Any?

    var body: some View {
        HStack(spacing: 4) {
            if let hint { Text(hint).font(.system(size: 11)).foregroundStyle(Theme.soft) }
            Button(recording ? "Tape le raccourci…" : shortcut?.label ?? "Choisir") { recording ? stop() : start() }
                .buttonStyle(SolidButton(filled: recording))
            if !allowsSolo, shortcut != nil, !recording {
                IconButton(title: "Retirer le raccourci", symbol: "xmark") { shortcut = nil; hint = nil }
            }
        }
        .onDisappear(perform: stop)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    private func start() {
        recording = true
        hint = nil
        solo = nil
        monitor.update { $0.paused = true }
        listener = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            receive(event)
            return nil
        }
    }
    private func stop() {
        guard recording else { return }
        recording = false
        if let listener { NSEvent.removeMonitor(listener) }
        listener = nil
        monitor.update { $0.paused = false }
    }
    private func receive(_ event: NSEvent) {
        let code = Int64(event.keyCode), flags = UInt64(event.modifierFlags.rawValue)
        if event.type == .flagsChanged {
            guard allowsSolo, let candidate = Shortcut.solo(code), let flag = Shortcut.soloKeys[code]?.flag else { return }
            // Une touche de modification n'est retenue qu'au relâchement, si rien d'autre n'a été tapé.
            if flags & flag != 0 { solo = candidate } else if solo == candidate { save(candidate) }
            return
        }
        solo = nil
        if code == 53 { return stop() }
        guard let combo = Shortcut.combo(code: code, flags: flags, character: event.charactersIgnoringModifiers ?? "") else {
            hint = "Ajoute ⌘, ⌥ ou ⌃"
            return
        }
        save(combo)
    }
    private func save(_ new: Shortcut) {
        if others.contains(new) { hint = "Déjà utilisé"; return }
        shortcut = new
        hint = nil
        stop()
    }
}

private struct SettingsTab: View {
    @ObservedObject var store: Store
    @State private var locales: [String] = []
    @State private var model = Rewriter.Status.unsupported
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Page(title: "Réglages") {
            Row(title: "Langue parlée") {
                Menu(languageName(store.localeID)) {
                    ForEach(locales, id: \.self) { id in Button(languageName(id)) { store.localeID = id } }
                }.menuStyle(.button).buttonStyle(SolidButton(filled: false)).fixedSize()
            }
            Row(title: "Phrases propres", detail: "Retire les « euh », les répétitions et les phrases recommencées") {
                Toggle("Phrases propres", isOn: $store.removeFillers)
            }
            if store.removeFillers {
                Row(title: "Relecture par l'IA d'Apple", detail: modelDetail) {
                    if model == .turnedOff {
                        Button("Activer") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension")!) }
                            .buttonStyle(SolidButton(filled: false))
                    } else if model != .unsupported { Toggle("Relecture par l'IA d'Apple", isOn: $store.useModel) }
                }
            }
            Row(title: "Commandes vocales", detail: "« À la ligne » et « nouveau paragraphe »") { Toggle("Commandes vocales", isOn: $store.voiceCommands) }
            Row(title: "Son à la fin de la dictée") { Toggle("Son à la fin de la dictée", isOn: $store.sounds) }
            Row(title: "Ouvrir au démarrage du Mac") { Toggle("Ouvrir au démarrage du Mac", isOn: Binding(get: { atLogin }, set: setLogin)) }
            if let message = loginError ?? store.storageError { Text(message).font(.system(size: 12, weight: .medium)).padding(.top, 12) }
        }
        .task(id: store.localeID) {
            if locales.isEmpty { locales = await SpeechModelsList.identifiers() }
            model = Rewriter.status(store.localeID)
        }
    }

    private var modelDetail: String {
        switch model {
        case .ready: "Garde ta dernière formulation, sur ce Mac. En pause en mode économie d'énergie"
        case .turnedOff: "Gratuite et sur ce Mac. Demande d'activer Apple Intelligence"
        case .downloading: "macOS prépare le modèle"
        case .unsupported: "Non disponible sur ce Mac ou dans cette langue"
        }
    }
    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch { loginError = error.localizedDescription }
        atLogin = SMAppService.mainApp.status == .enabled
    }
}
