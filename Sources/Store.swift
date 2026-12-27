import AppKit
import Combine

struct Dictation: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var text: String
    var seconds: Double
    var words: Int { text.split(whereSeparator: \.isWhitespace).count }
}

enum Appearance: String, CaseIterable { case auto, light, dark
    var label: String { switch self { case .auto: "Auto"; case .light: "Blanc"; case .dark: "Noir" } }
}

enum App {
    // Le nom vient d'Info.plist, donc de build.sh : un seul endroit à changer.
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Dictée"
    static let bundleID = Bundle.main.bundleIdentifier ?? "local.dictee"
}

/// Réglages, dictionnaire et historique. Tout reste sur le Mac.
@MainActor final class Store: ObservableObject {
    static let historyLimit = 200

    @Published var dictationKey: Shortcut { didSet { set(dictationKey, "dictationKey") } }
    @Published var handsFreeKey: Shortcut? { didSet { set(handsFreeKey, "handsFreeKey") } }
    @Published var pasteLastKey: Shortcut? { didSet { set(pasteLastKey, "pasteLastKey") } }
    @Published var logo: LogoMark { didSet { defaults.set(logo.rawValue, forKey: "logo") } }
    @Published private(set) var customLogo: NSImage?
    @Published var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    @Published var whiteBar: Bool { didSet { defaults.set(whiteBar, forKey: "whiteBar") } }
    @Published var barOnTop: Bool { didSet { defaults.set(barOnTop, forKey: "barOnTop") } }
    @Published var liveText: Bool { didSet { defaults.set(liveText, forKey: "liveText") } }
    @Published var useModel: Bool { didSet { defaults.set(useModel, forKey: "useModel") } }
    @Published var localeID: String { didSet { defaults.set(localeID, forKey: "locale") } }
    @Published var removeFillers: Bool { didSet { defaults.set(removeFillers, forKey: "removeFillers") } }
    @Published var voiceCommands: Bool { didSet { defaults.set(voiceCommands, forKey: "voiceCommands") } }
    @Published var sounds: Bool { didSet { defaults.set(sounds, forKey: "sounds") } }
    @Published var keepHistory: Bool { didSet { defaults.set(keepHistory, forKey: "keepHistory") } }
    @Published var replacements: [Replacement] { didSet { save(replacements, "dictionnaire.json") } }
    @Published private(set) var history: [Dictation] { didSet { save(history, "historique.json") } }
    @Published var storageError: String?

    private let defaults = UserDefaults.standard
    private let folder: URL

    init() {
        let d = UserDefaults.standard
        d.register(defaults: ["removeFillers": true, "voiceCommands": true, "sounds": true, "keepHistory": true, "liveText": true, "useModel": true])
        folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(App.bundleID, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        dictationKey = Self.shortcut("dictationKey") ?? Self.oldShortcut(d.string(forKey: "hotkey")) ?? .rightCommand
        handsFreeKey = Self.shortcut("handsFreeKey")
        pasteLastKey = Self.shortcut("pasteLastKey")
        logo = LogoMark(rawValue: d.string(forKey: "logo") ?? "") ?? .brand
        customLogo = NSImage(contentsOf: folder.appendingPathComponent("logo.png"))
        appearance = Appearance(rawValue: d.string(forKey: "appearance") ?? "") ?? .auto
        whiteBar = d.bool(forKey: "whiteBar")
        barOnTop = d.bool(forKey: "barOnTop")
        liveText = d.bool(forKey: "liveText")
        useModel = d.bool(forKey: "useModel")
        localeID = d.string(forKey: "locale") ?? "fr_FR"
        removeFillers = d.bool(forKey: "removeFillers")
        voiceCommands = d.bool(forKey: "voiceCommands")
        sounds = d.bool(forKey: "sounds")
        keepHistory = d.bool(forKey: "keepHistory")
        replacements = Self.load([Replacement].self, folder.appendingPathComponent("dictionnaire.json")) ?? []
        history = Self.load([Dictation].self, folder.appendingPathComponent("historique.json")) ?? []
    }

    var textOptions: TextProcessor.Options {
        .init(language: String(localeID.prefix { $0 != "_" && $0 != "-" }), removeFillers: removeFillers,
              voiceCommands: voiceCommands, replacements: replacements)
    }

    func record(_ text: String, seconds: Double) {
        guard keepHistory else { return }
        history = Array(([Dictation(text: text, seconds: seconds)] + history).prefix(Self.historyLimit))
    }
    /// Copie l'image choisie, réduite : l'originale peut ensuite être déplacée ou supprimée.
    func importLogo(from url: URL) -> Bool {
        guard let source = NSImage(contentsOf: url), source.size.width > 0, source.size.height > 0,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 256, pixelsHigh: 256, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return false }
        let scale = min(256 / source.size.width, 256 / source.size.height)
        let size = NSSize(width: source.size.width * scale, height: source.size.height * scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        source.draw(in: NSRect(x: (256 - size.width) / 2, y: (256 - size.height) / 2, width: size.width, height: size.height))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.representation(using: .png, properties: [:]),
              (try? data.write(to: folder.appendingPathComponent("logo.png"), options: .atomic)) != nil else { return false }
        customLogo = NSImage(data: data)
        logo = .custom
        return true
    }

    func logoImage(size: CGFloat) -> NSImage {
        if logo == .custom, let copy = customLogo?.copy() as? NSImage {
            copy.size = NSSize(width: size, height: size)
            return copy
        }
        return logo.image(size: size)
    }

    private func set(_ shortcut: Shortcut?, _ key: String) {
        defaults.set(shortcut.flatMap { try? JSONEncoder().encode($0) }, forKey: key)
    }
    private static func shortcut(_ key: String) -> Shortcut? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) }
    }
    /// Réglage de la version 0.1.
    private static func oldShortcut(_ name: String?) -> Shortcut? {
        switch name { case "rightOption": .solo(61); case "fn": .solo(63); default: nil }
    }

    func delete(_ id: UUID) { history.removeAll { $0.id == id } }
    func clearHistory() { history = [] }

    private static func load<T: Decodable>(_ type: T.Type, _ url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let value = try? JSONDecoder().decode(type, from: data) { return value }
        // Fichier illisible : on le met de côté au lieu de l'écraser.
        try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("illisible-\(Int(Date().timeIntervalSince1970))"))
        return nil
    }

    private func save<T: Encodable>(_ value: T, _ file: String) {
        let url = folder.appendingPathComponent(file)
        do {
            try JSONEncoder().encode(value).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            storageError = nil
        } catch { storageError = "Enregistrement impossible : \(error.localizedDescription)" }
    }
}
