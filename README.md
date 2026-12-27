# Blabkey

Dictée vocale gratuite pour Mac : maintiens une touche, parle, relâche, et le texte s'écrit dans l'application active. La transcription est faite sur le Mac par le moteur vocal d'Apple.

## Installer

Il faut un Mac avec une puce Apple et macOS 26 ou plus récent. L'appli n'est pas vérifiée par Apple, donc macOS affiche un avertissement la première fois :

1. Ouvre le DMG et glisse Blabkey dans Applications.
2. Ouvre Blabkey. Dans l'avertissement, clique sur « Terminé ».
3. Va dans Réglages Système, Confidentialité et sécurité, puis clique sur « Ouvrir quand même » en bas de la page. Confirme avec ton mot de passe ou Touch ID.

## Utilisation

1. Ouvre Blabkey.
2. Dans l'onglet Accueil, autorise le micro et l'accessibilité, puis télécharge ta langue (une seule fois).
3. Maintiens ⌘ droite et parle. Double appui : mains libres. Échap : annuler.

Dans Personnaliser, tu peux changer les raccourcis, le logo (ou importer le tien), le thème clair ou sombre et la barre de dictée. Le logo choisi s'affiche dans l'appli et la barre des menus ; l'icône du Finder ne change pas.

Le logo par défaut se trouve dans `Resources/logo`. Pour en changer, remplace ces fichiers en gardant leurs noms, puis recompile.

## Phrases propres

Les hésitations, les répétitions et les corrections (« mardi, non pardon, mercredi ») sont retirées par des règles, en français et en anglais. Si Apple Intelligence est activé, le modèle d'Apple présent sur le Mac peut aussi relire la phrase. Son résultat est refusé s'il s'éloigne de ce qui a été dit. Cette relecture n'a pas encore été testée : Apple Intelligence était désactivé sur le Mac de développement.

## Consommation

Mesuré sur un Mac M2 avec la version 0.2 :

| Situation | Processeur | Mémoire |
|---|---|---|
| Au repos, fenêtre fermée (30 s, version de mesure sans écoute du clavier) | 0,0 % | 13 Mo |
| Transcription de deux fois 8 s de voix en temps réel (sans interface ni micro) | environ 1,2 s de calcul en tout | 18 Mo, plus environ 70 Mo pour le service vocal d'Apple |

L'historique, le dictionnaire et les réglages restent sur le Mac. Seul le téléchargement d'une langue, fait par macOS, utilise internet.

## Compiler

    ./build.sh    # l'appli, dans build/
    ./dmg.sh      # le DMG à publier, dans dist/

Les tests passent à chaque compilation. Il faut macOS 26, un Mac Apple Silicon et les outils en ligne de commande d'Apple. Pour changer le nom de l'appli, modifie `APP_NAME` dans `build.sh`.

Transcrire un fichier pour vérifier le moteur :

    build/Blabkey.app/Contents/MacOS/Blabkey --transcribe fichier.wav fr_FR

## Signature

- `build.sh` signe avec le certificat « Apple Development » du Mac s'il existe, pour que l'autorisation Accessibilité survive aux nouvelles compilations. Ce certificat contient une adresse e-mail : ne partage pas cette version.
- `dmg.sh` utilise une signature locale, sans donnée personnelle. À chaque nouvelle version, il faut donc rouvrir l'appli comme à l'installation et redonner l'autorisation Accessibilité.
- Un compte Apple Developer payant supprimerait ces étapes : `SIGN_ID="Developer ID Application: …" ./dmg.sh`, puis notarisation par Apple.

L'appli n'utilise que des composants fournis avec macOS, sans bibliothèque ni modèle tiers.
