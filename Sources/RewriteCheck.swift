import Foundation

/// Garde-fou : un texte réécrit n'est accepté que s'il reprend les mots de la personne.
enum RewriteCheck {
    static func isFaithful(original: String, rewritten: String) -> Bool {
        let before = words(original), after = words(rewritten)
        guard !after.isEmpty, !rewritten.contains("\n"), after.count <= before.count + 1,
              Double(after.count) >= Double(before.count) * 0.3 else { return false }
        let known = Set(before)
        let added = after.filter { !known.contains($0) }
        // Aucun chiffre ni aucune négation inventés.
        let sensitive: Set = ["ne", "pas", "jamais", "rien", "aucun", "not", "never", "no", "don't", "can't", "won't"]
        guard !added.contains(where: { $0.contains(where: \.isNumber) || sensitive.contains($0) }) else { return false }
        // Une question reste une question.
        guard original.hasSuffix("?") == rewritten.hasSuffix("?") else { return false }
        return Double(added.count) <= max(1, Double(after.count) * 0.12)
    }
    private static func words(_ s: String) -> [String] {
        s.split(whereSeparator: \.isWhitespace).map { SpeechRepair.key($0) }.filter { !$0.isEmpty }
    }
}
