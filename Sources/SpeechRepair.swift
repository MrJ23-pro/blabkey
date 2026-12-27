import Foundation

/// Retire les bafouillages sûrs : mots répétés, début de phrase recommencé, correction annoncée
/// (« à 14 heures, non pardon, à 15 heures »). Dans le doute, le texte reste intact.
enum SpeechRepair {
    private struct Word { var text: String; var key: String }
    private struct Rules { var single: Set<String>; var cues: [[String]]; var softCues: [[String]]; var groups: [Set<String>] }

    static func clean(_ input: String, language: String) -> String {
        guard let rules = rules(language) else { return input }
        return input.components(separatedBy: "\n").map { line in
            var words = line.split(separator: " ").map { Word(text: String($0), key: key($0)) }
            guard words.count > 1 else { return line }
            words = removeCorrections(removeRepeats(words, rules), rules)
            words = removeRepeats(words, rules)
            return words.map(\.text).joined(separator: " ")
        }.joined(separator: "\n")
    }

    static func key<S: StringProtocol>(_ word: S) -> String {
        word.lowercased().replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: .punctuationCharacters.union(.symbols))
    }
    private static func endsSentence(_ w: Word) -> Bool { w.text.last.map { ".!?…".contains($0) } ?? false }

    private static func removeRepeats(_ input: [Word], _ rules: Rules) -> [Word] {
        var words = input, i = 0
        while i < words.count {
            var removed = false
            for n in stride(from: min(6, (words.count - i) / 2), through: 1, by: -1) {
                let a = words[i..<i + n], b = words[i + n..<i + 2 * n]
                guard a.map(\.key) == b.map(\.key), a.allSatisfy({ !$0.key.isEmpty && !endsSentence($0) }) else { continue }
                // Un mot seul peut être doublé exprès (« très très ») : on ne retire que les petits mots.
                if n == 1, !rules.single.contains(a[i].key) { continue }
                if n > 1, Set(a.map(\.key)).count == 1 { continue }
                drop(&words, i..<i + n)
                removed = true
                break
            }
            if !removed { i += 1 }
        }
        return words
    }

    private static func removeCorrections(_ input: [Word], _ rules: Rules) -> [Word] {
        var words = input, i = 1
        while i < words.count {
            if let (from, length) = sameKindCorrection(words, at: i, rules) {
                drop(&words, from..<i + length)
                i = from + 1
                continue
            }
            guard let length = cueLength(words, at: i, rules), i + length < words.count else { i += 1; continue }
            let next = words[i + length].key
            // On remonte au plus huit mots en arrière, sans sortir de la phrase.
            var start: Int?
            for j in stride(from: i - 1, through: max(0, i - 8), by: -1) {
                if endsSentence(words[j]) { break }
                if words[j].key == next { start = j; break }
            }
            guard let start else { i += length; continue }
            drop(&words, start..<i + length)
            i = start + 1
        }
        return words
    }

    /// « 14h non à 15h », « mardi pardon mercredi » : deux valeurs du même genre autour du mot de correction.
    /// La transcription oublie souvent les virgules, donc on ne les exige pas ici.
    private static func sameKindCorrection(_ words: [Word], at i: Int, _ rules: Rules) -> (from: Int, length: Int)? {
        guard !endsSentence(words[i - 1]),
              let cue = (rules.cues + rules.softCues).filter({ $0.count + i < words.count && zip($0, words[i...]).allSatisfy { $0 == $1.key } })
                .max(by: { $0.count < $1.count }) else { return nil }
        // « Lundi non, mardi oui » : le « non » répond, il ne corrige pas.
        if cue.count == 1, words[i].text.hasSuffix(","), !words[i - 1].text.hasSuffix(",") { return nil }
        let after = i + cue.count, old = words[i - 1].key
        func sameKind(_ new: String) -> Bool {
            (startsWithDigit(old) && startsWithDigit(new)) || rules.groups.contains { $0.contains(old) && $0.contains(new) }
        }
        if sameKind(words[after].key) { return (i - 1, cue.count) }
        if i >= 2, after + 1 < words.count, words[after].key == words[i - 2].key, sameKind(words[after + 1].key) { return (i - 2, cue.count) }
        return nil
    }

    private static func cueLength(_ words: [Word], at i: Int, _ rules: Rules) -> Int? {
        func has(_ cue: [String]) -> Bool { i + cue.count <= words.count && zip(cue, words[i...]).allSatisfy { $0 == $1.key } }
        if let cue = rules.cues.first(where: has) { return cue.count }
        // « non » ou « enfin » sont courants : il faut qu'ils soient isolés par des virgules.
        guard words[i - 1].text.hasSuffix(","), let cue = rules.softCues.first(where: has),
              words[i + cue.count - 1].text.hasSuffix(",") else { return nil }
        return cue.count
    }

    /// Supprime des mots et rend sa majuscule au nouveau début de phrase.
    private static func drop(_ words: inout [Word], _ range: Range<Int>) {
        let wasUpper = words[range.lowerBound].text.first?.isUppercase ?? false
        words.removeSubrange(range)
        guard wasUpper, range.lowerBound < words.count, range.lowerBound == 0 || endsSentence(words[range.lowerBound - 1]) else { return }
        let text = words[range.lowerBound].text
        words[range.lowerBound].text = text.prefix(1).uppercased() + text.dropFirst()
    }

    private static func startsWithDigit(_ s: String) -> Bool { s.first?.isNumber ?? false }
    private static func phrases(_ s: String) -> [[String]] {
        s.split(separator: "|").map { $0.split(separator: " ").map(String.init) }.sorted { $0.count > $1.count }
    }
    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }

    private static func rules(_ language: String) -> Rules? {
        switch language {
        case "fr":
            Rules(single: set("je j'ai tu il elle on ils elles le la les l' un une des de du d' et mais ou donc alors que qui à au aux en dans pour par sur avec ce ces cette c'est ça mon ma mes ton ta tes son sa ses parce si quand comme il y est-ce qu'est-ce"),
                  cues: phrases("non pardon|donc pardon|euh non|non je veux dire|non je voulais dire|pardon je voulais dire|pardon je veux dire|je veux dire|je voulais dire|enfin non|ah non pardon|ah non|non plutôt"),
                  softCues: phrases("non|enfin|pardon|ou plutôt"),
                  groups: [set("lundi mardi mercredi jeudi vendredi samedi dimanche"),
                           set("janvier février mars avril mai juin juillet août septembre octobre novembre décembre"),
                           set("deux trois quatre cinq six sept huit neuf dix onze douze treize quatorze quinze seize vingt trente quarante cinquante"),
                           set("matin midi après-midi soir")])
        case "en":
            Rules(single: set("i i'm i've you he she we they it it's the a an and but or so to of in on for with my your his her our their this if when because is"),
                  cues: phrases("no sorry|i mean|sorry i mean|no i mean|no wait|wait no|actually no|scratch that|or rather"),
                  softCues: phrases("no|sorry|actually"),
                  groups: [set("monday tuesday wednesday thursday friday saturday sunday"),
                           set("january february march april may june july august september october november december"),
                           set("one two three four five six seven eight nine ten eleven twelve fifteen twenty thirty forty fifty")])
        default: nil
        }
    }
}
