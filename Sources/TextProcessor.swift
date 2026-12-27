import Foundation

struct Replacement: Codable, Identifiable, Equatable {
    var id = UUID()
    var spoken: String
    var written: String
}

/// Nettoyage du texte transcrit. Tout est fait par règles, sur le Mac.
enum TextProcessor {
    struct Options {
        var language = "fr"
        var removeFillers = true
        var voiceCommands = true
        var replacements: [Replacement] = []
    }

    static func process(_ raw: String, options: Options) -> String { finish(clean(raw, options: options), options: options) }

    /// Première étape : hésitations, bafouillages et commandes vocales.
    static func clean(_ raw: String, options: Options) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }
        if options.removeFillers {
            text = SpeechRepair.clean(removeFillers(text, language: options.language), language: options.language)
        }
        if options.voiceCommands { text = applyCommands(text, language: options.language) }
        return text.trimmingCharacters(in: .whitespaces)
    }

    /// Dernière étape : le dictionnaire passe après toute réécriture.
    static func finish(_ text: String, options: Options) -> String {
        applyReplacements(text, options.replacements).trimmingCharacters(in: .whitespaces)
    }

    private static func removeFillers(_ input: String, language: String) -> String {
        let words: String
        switch language {
        case "fr": words = "euh+|heu+|hum+|hmm+"
        case "en": words = "u+m+|u+h+m*|hmm+"
        default: return input
        }
        let startedUpper = input.first?.isUppercase ?? false
        // Une hésitation qui ouvre une phrase laisse la majuscule au mot suivant.
        var text = replace(#"(^|[.!?…]\s+)(?:"# + words + #")(?![\p{L}\p{N}'’-])[,.…]*\s*(\p{L}?)"#, in: input) {
            $0[1] + $0[2].uppercased()
        }
        text = replace(#"\s*,?\s*(?<![\p{L}\p{N}'’-])(?:"# + words + #")(?![\p{L}\p{N}'’-])(?:\s*,|…|\.{3})?"#, in: text) { _ in "" }
        text = replace(#"[ \t]{2,}"#, in: text) { _ in " " }
        text = text.trimmingCharacters(in: .whitespaces)
        if !text.contains(where: { $0.isLetter || $0.isNumber }) { return "" }
        return startedUpper ? capitalizeFirst(text) : text
    }

    private static func applyCommands(_ input: String, language: String) -> String {
        let commands: [(String, String)]
        let notFollowedBy: String
        switch language {
        case "fr":
            commands = [("nouveau paragraphe", "\n\n"), ("à la ligne|nouvelle ligne|retour à la ligne", "\n")]
            notFollowedBy = #"(?!\s+(?:de|du|des|sur|pour|dans|qui|que)\b|\s+d['’])"#
        case "en":
            commands = [("new paragraph", "\n\n"), ("new line|newline", "\n")]
            notFollowedBy = #"(?!\s+(?:of|for|in|on|that|which|about)\b)"#
        default: return input
        }
        // « une nouvelle ligne », « passer à la ligne » : c'est une phrase, pas une commande.
        let notPrecededBy = #"(?<!\b(?:une|la|cette|aller|allez|passer|passe|a|the|this|each) )"#
        var text = input
        for (pattern, output) in commands {
            text = replace(#"[ \t,]*"# + notPrecededBy + #"(?<![\p{L}\p{N}])(?:"# + pattern + #")(?![\p{L}\p{N}])"# + notFollowedBy + #"[ \t]*[,.;:!?]?[ \t]*(\p{L}?)"#, in: text) {
                output + $0[1].uppercased()
            }
        }
        return text
    }

    private static func applyReplacements(_ input: String, _ items: [Replacement]) -> String {
        var text = input
        // Les expressions longues d'abord, pour qu'un mot court ne les coupe pas.
        for item in items.sorted(by: { $0.spoken.count > $1.spoken.count }) {
            let spoken = item.spoken.trimmingCharacters(in: .whitespaces)
            guard !spoken.isEmpty else { continue }
            let pattern = #"(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: spoken) + #"(?![\p{L}\p{N}])"#
            text = replace(pattern, in: text) { _ in item.written }
        }
        return text
    }

    private static func capitalizeFirst(_ s: String) -> String {
        s.prefix(1).uppercased() + s.dropFirst()
    }

    private static func replace(_ pattern: String, in text: String, with transform: ([String]) -> String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            assertionFailure("Motif invalide : \(pattern)")
            return text
        }
        let ns = text as NSString
        var result = "", cursor = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            result += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            result += transform((0..<match.numberOfRanges).map {
                let r = match.range(at: $0)
                return r.location == NSNotFound ? "" : ns.substring(with: r)
            })
            cursor = match.range.location + match.range.length
        }
        return result + ns.substring(from: cursor)
    }
}
