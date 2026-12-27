import Foundation

var failures = 0, count = 0
func check<T: Equatable>(_ got: T, _ want: T, _ name: String) {
    count += 1
    if got != want { failures += 1; print("ÉCHEC \(name)\n  obtenu  : \(got)\n  attendu : \(want)") }
}
func fr(_ s: String, _ r: [Replacement] = []) -> String { TextProcessor.process(s, options: .init(language: "fr", replacements: r)) }
func en(_ s: String) -> String { TextProcessor.process(s, options: .init(language: "en")) }

check(fr("Euh, bonjour à tous."), "Bonjour à tous.", "hésitation au début")
check(fr("Je voudrais, euh, partir demain."), "Je voudrais partir demain.", "hésitation au milieu")
check(fr("C'est fini. Euh, on y va."), "C'est fini. On y va.", "hésitation après un point")
check(fr("Je pense euh que oui euh."), "Je pense que oui.", "hésitations sans virgule")
check(fr("Un humain heureux."), "Un humain heureux.", "mots proches gardés")
check(fr("Euh"), "", "hésitation seule")
check(fr("Bonjour Paul, à la ligne, merci pour ton message."), "Bonjour Paul\nMerci pour ton message.", "à la ligne")
check(fr("Première idée. Nouveau paragraphe. deuxième idée."), "Première idée.\n\nDeuxième idée.", "paragraphe")
check(fr("Nous lançons une nouvelle ligne de produits."), "Nous lançons une nouvelle ligne de produits.", "phrase, pas commande")
check(fr("Il faut passer à la ligne ici."), "Il faut passer à la ligne ici.", "phrase, pas commande 2")
check(fr("J'utilise clode code.", [.init(spoken: "clode", written: "Claude")]), "J'utilise Claude code.", "dictionnaire")
check(fr("mon mail", [.init(spoken: "mail", written: "$1 a@b.fr")]), "mon $1 a@b.fr", "remplacement littéral")
check(fr("chaton chat", [.init(spoken: "chat", written: "chien")]), "chaton chien", "mot entier")
check(fr("  "), "", "vide")
check(en("Um, hello, uh, world."), "Hello world.", "anglais")
check(en("The umbrella is uhuru."), "The umbrella is uhuru.", "anglais, mots proches")
check(en("First point. New line. second point."), "First point.\nSecond point.", "new line")
check(en("We have a new line of shoes."), "We have a new line of shoes.", "new line, phrase")
check(TextProcessor.process("Um carro", options: .init(language: "pt")), "Um carro", "autre langue intacte")

var m = HotkeyMachine()
check(m.handle(.keyDown, at: 0), .start, "appui")
check(m.handle(.keyUp, at: 1), .finish, "relâche après maintien")
check(m.isActive, false, "repos")
check(m.handle(.keyDown, at: 2), .start, "appui court")
check(m.handle(.keyUp, at: 2.1), .armTapTimeout, "attente second appui")
check(m.handle(.keyDown, at: 2.2), .enterHandsFree, "mains libres")
check(m.handle(.keyUp, at: 2.3), .none, "relâche ignorée")
check(m.handle(.otherKey, at: 3), .none, "frappe permise en mains libres")
check(m.handle(.keyDown, at: 9), .finish, "fin mains libres")
check(m.handle(.keyUp, at: 9.1), .none, "relâche finale")
check(m.handle(.keyDown, at: 10), .start, "raccourci")
check(m.handle(.otherKey, at: 10.1), .cancel, "⌘C annule")
check(m.handle(.keyUp, at: 10.2), .none, "relâche après annulation")
_ = m.handle(.keyDown, at: 11); _ = m.handle(.keyUp, at: 11.1)
check(m.handle(.tapTimeout, at: 11.5), .cancel, "appui unique")
check(m.handle(.tapTimeout, at: 12), .none, "délai périmé")
_ = m.handle(.keyDown, at: 13)
check(m.handle(.escape, at: 13.5), .cancel, "Échap")
check(m.handle(.escape, at: 14), .none, "Échap au repos")

check(fr("Je je voudrais partir."), "Je voudrais partir.", "mot répété")
check(fr("On va, on va partir demain."), "On va partir demain.", "groupe répété")
check(fr("Est-ce que tu, est-ce que tu peux venir ?"), "Est-ce que tu peux venir ?", "question recommencée")
check(fr("On se voit à 14 heures, non pardon, à 15 heures."), "On se voit à 15 heures.", "correction annoncée")
check(fr("On se voit mardi, non pardon, mercredi matin."), "On se voit mercredi matin.", "jour corrigé")
check(fr("Il y en a 12, non, 15 dans la boîte."), "Il y en a 15 dans la boîte.", "nombre corrigé")
check(fr("Je viens demain, enfin, je viens jeudi."), "Je viens jeudi.", "reprise avec enfin")
check(fr("C'est très très bien, nous nous voyons demain."), "C'est très très bien, nous nous voyons demain.", "doublons voulus")
check(fr("Non non, je reste."), "Non non, je reste.", "non non")
check(fr("Tu viens, non ?"), "Tu viens, non ?", "non interrogatif")
check(fr("Pardon, je suis en retard."), "Pardon, je suis en retard.", "vrai pardon")
check(fr("Je lui ai demandé pardon hier."), "Je lui ai demandé pardon hier.", "pardon dans la phrase")
check(fr("Il a fini. Il a fini par partir."), "Il a fini. Il a fini par partir.", "deux phrases")
check(fr("C'est simple, je veux dire, facile."), "C'est simple, je veux dire, facile.", "doute, texte intact")
check(fr("On se voit mardi, donc pardon mercredi matin à la gare."), "On se voit mercredi matin à la gare.", "transcription réelle, jour")
check(fr("On se retrouve à 14h non à 15h devant le cinéma."), "On se retrouve à 15h devant le cinéma.", "transcription réelle, heure")
check(fr("Est-ce est-ce que tu peux venir ?"), "Est-ce que tu peux venir ?", "transcription réelle, est-ce")
check(fr("Il y a 3 non 4 personnes."), "Il y a 4 personnes.", "nombre sans virgule")
check(fr("Le train part à 14h, non ? À 15h il sera trop tard."), "Le train part à 14h, non ? À 15h il sera trop tard.", "question puis heure")
check(fr("Je dis non à Paul et non à Marie."), "Je dis non à Paul et non à Marie.", "vrai non")
check(fr("Lundi non, mardi oui."), "Lundi non, mardi oui.", "non affirmé")
check(en("I think I think we should go."), "I think we should go.", "anglais répété")
check(en("Meet me Monday, I mean, Tuesday."), "Meet me Tuesday.", "anglais corrigé")
let F = RewriteCheck.isFaithful
check(F("Je voudrais enfin on pourrait se voir mardi non jeudi", "On pourrait se voir jeudi."), true, "réécriture fidèle")
check(F("On se voit jeudi à 14 heures", "On se voit jeudi à 15 heures."), false, "chiffre inventé")
check(F("Je veux venir demain avec Paul", "Je ne veux pas venir demain avec Paul"), false, "négation inventée")
check(F("Quelle est la capitale de la France ?", "La capitale de la France est Paris."), false, "réponse à la place du texte")
check(F("Je pense que le projet avance bien cette semaine", "I think the project is going well this week"), false, "traduction")
check(F("Un deux trois quatre cinq six sept huit neuf dix", "Un deux."), false, "résumé trop court")

typealias R = KeyRouter.Result
let cmd = Shortcut.command, ctrl = Shortcut.control
var k = KeyRouter()
check(k.route(.flags, code: 54, flags: cmd | 0x10), R(input: .keyDown), "⌘ droite appuyée")
check(k.route(.flags, code: 54, flags: cmd | 0x10), R(), "état répété ignoré")
check(k.route(.down, code: 8, flags: cmd | 0x10), R(input: .otherKey), "⌘C laisse passer C")
check(k.route(.flags, code: 54, flags: 0), R(input: .keyUp), "⌘ droite relâchée")
check(k.route(.flags, code: 55, flags: cmd | 0x8), R(), "⌘ gauche ignorée")
check(k.route(.down, code: 53, flags: 0), R(), "Échap libre au repos")
k.active = true
check(k.route(.down, code: 53, flags: 0), R(input: .escape, swallow: true), "Échap retenue en dictée")
k.active = false
k.dictation = Shortcut.combo(code: 49, flags: ctrl, character: " ")!
check(k.dictation.label, "⌃ Espace", "nom du raccourci")
check(k.route(.down, code: 49, flags: 0), R(), "espace seul libre")
check(k.route(.down, code: 49, flags: ctrl | 0x1), R(input: .keyDown, swallow: true), "⌃Espace")
k.active = true
check(k.route(.down, code: 49, flags: ctrl | 0x1), R(swallow: true), "répétition retenue")
check(k.route(.flags, code: 59, flags: 0), R(), "⌃ relâchée avant Espace")
check(k.route(.up, code: 49, flags: 0), R(input: .keyUp, swallow: true), "Espace relâchée")
k.active = false
k.handsFree = Shortcut.combo(code: 96, flags: 0x800000, character: "")
k.pasteLast = Shortcut.combo(code: 9, flags: cmd | ctrl, character: "v")
check(k.pasteLast?.label, "⌃⌘V", "ordre des symboles")
check(k.route(.down, code: 96, flags: 0x800000), R(command: .handsFree, swallow: true), "F5 mains libres")
check(k.route(.up, code: 96, flags: 0x800000), R(swallow: true), "F5 relâchée")
check(k.route(.down, code: 9, flags: cmd), R(), "⌘V normal")
check(k.route(.down, code: 9, flags: cmd | ctrl), R(command: .pasteLast, swallow: true), "recoller")
k.paused = true
check(k.route(.up, code: 9, flags: 0), R(swallow: true), "relâchement retenu même en pause")
check(k.route(.down, code: 9, flags: cmd | ctrl), R(), "pause pendant l'enregistrement")
check(Shortcut.combo(code: 0, flags: 0, character: "a"), nil, "lettre seule refusée")
check(Shortcut.combo(code: 0, flags: Shortcut.shift, character: "a"), nil, "⇧A refusé")
check(Shortcut.solo(56), nil, "⇧ seule refusée")

print("\(count - failures)/\(count) tests réussis")
exit(failures == 0 ? 0 : 1)
