# Adfoot 1.2.1+73 · décision de recette du 26 décembre 2026

**Recette autorisée en local. Diffusion à suspendre jusqu’à validation sur appareils et en préproduction.**
La référence du dépôt mobile est `1.2.0+70` sur les deux stores. Les pistes
internes et TestFlight restent à contrôler avant de réserver le numéro 73.
Aucun envoi, déploiement ou changement de configuration en production.

## Retrouver les mêmes sources

La branche locale `release/1.2.1-73-rc` existe dans les deux dépôts.
Les arbres Git reconstruits depuis les correctifs et les bases du manifeste
ont été comparés aux sources locales, y compris les huit nouveaux fichiers
du mobile. Les branches de travail et leurs index sont restés en place.

| Dépôt | Révision de recette |
| --- | --- |
| Mobile, Functions, règles et site public | `acdab93c9f15ebfe8398092e7602d3375b41653d` |
| Portail | `0e03d0d9427d9e4bd10edadc18b2d3b19e63cba8` |

Les outils de vérification et cette note ont été ajoutés après le gel.
Ils sont disponibles dans les dossiers de travail, hors des deux révisions.
Pour utiliser une révision sans perturber le travail en cours, créer une
copie séparée avec `git worktree add --detach <répertoire-libre> <révision>`.
Les secrets locaux, les configurations ignorées et les clés de signature
restent à fournir par les mécanismes sécurisés habituels.

## Vérifier le lot avant transfert

Le dossier `artifacts/release-1.2.1-73` du mobile contient l’AAB et les
deux ZIP déjà construits. Ils ont été conservés et contrôlés à nouveau.
Depuis le portail, avec le [reçu de référence](release-1.2.1-73.json)
conservé indépendamment du lot, exécuter sous PowerShell

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/check_release_bundle.ps1 -Receipt docs/release-1.2.1-73.json -CompareWeb
```

Le script vérifie les deux branches et leurs parents, le fichier
`SHA256SUMS`, le manifeste, le bilan et les trois livrables. Il refuse un
ZIP modifié, une liste de sommes remplacée et une révision erronée, trois
cas testés sur des copies. Le reçu doit venir d’une source de confiance.
Il ne constitue pas une signature. Pour un autre emplacement, utiliser
`-MobileRepoPath` et `-BundlePath`. Omettre `-CompareWeb` si les sorties
locales ont été reconstruites depuis. Cette option compare aussi chaque
fichier des ZIP à `build/web` et `site_pub`, y compris les associations mobiles.

| Contrôle relancé | Résultat |
| --- | --- |
| Flutter | 1 377 tests mobile et 403 portail réussis. Analyses sans erreur ni avertissement. 130 et 60 utilisations d’API dépréciées respectivement. |
| Android | Signature vérifiée sur 538 entrées. Même empreinte de certificat que l’archive du 15 décembre. Contrôle Play Integrity, contenu Dart des trois architectures et alignement 16 Ko de 16 bibliothèques 64 bits réussis. |
| iOS | Vérifications statiques réussies. IPA et `Podfile.lock` absents sur ce poste Windows. |
| Portail et site | Contrat commun et contrôle de livraison du portail réussis. 48 et 37 fichiers identiques aux ZIP. 11 pages, 108 références et 3 domaines contrôlés. |
| Firebase | Compilation, lint, 155 tests Node, 286 contrôles Firestore, règles de transition, 87 contrôles Storage et 142 scénarios d’intégration réussis sur `demo-adfoot`. |
| Dépendances | Les trois `npm audit --omit=dev` ne signalent aucune vulnérabilité connue dans leur périmètre. Flutter, les bibliothèques natives et les dépendances de développement restent hors de cette mesure. |

Le vérificateur Java signale sur les deux AAB un certificat autosigné,
l’absence d’horodatage et une lecture différente du manifeste en flux.
La vérification par fichier réussit. Comparer l’empreinte de la clé d’envoi
à Play Console et valider le lot en piste interne. Les refus Firestore
comprennent des évaluations atteignant la limite de 1 000 expressions.
Vérifier sur staging les écritures légitimes de vidéos, offres et événements
avec des documents complets avant toute extension des règles.

## Concurrence sur les vidéos

Le test `test/rules/video-like-concurrency.mjs` du dépôt mobile compare
six supporters simultanés sur une vidéo, puis sur six vidéos distinctes.
Après échauffement, chaque scénario comporte trois cycles d’ajout,
répétition de l’ajout et retrait. Chaque étape vérifie le résultat renvoyé
et la liste exacte des utilisateurs enregistrés.

| Cible | Appels mesurés | Médiane | 95e percentile | Maximum |
| --- | ---: | ---: | ---: | ---: |
| Vidéo commune | 54 | 3 053 ms | 11 094 ms | 11 395 ms |
| Vidéos distinctes | 54 | 60 ms | 77 ms | 80 ms |

Les 108 appels ont conservé l’état attendu. L’émulateur a signalé des
attentes de verrou. Le 95e percentile sur une même vidéo dépasse les
10 secondes d’un appel mobile individuel dans `VideoActionService`.
Le délai global de l’action est de 30 secondes. Le test appelle directement
la fonction compilée et exclut le transport mobile. Ces durées locales ne
permettent pas de conclure sur la capacité réelle de Firebase.

Pour reproduire sur ce poste depuis le dépôt mobile, dans une nouvelle
session PowerShell, utiliser Java 25 d’Android Studio. Le Java 17 par défaut
est incompatible avec les contrôles Android et les émulateurs installés.

```powershell
$env:JAVA_HOME = 'C:\Program Files\Android\Android Studio\jbr'
$env:Path = "$env:JAVA_HOME\bin;$env:Path"
npm.cmd --prefix functions run build
if ($LASTEXITCODE) { throw 'Compilation des fonctions interrompue' }
.\node_modules\.bin\firebase.cmd emulators:exec --only firestore --project demo-adfoot "node test/rules/video-like-concurrency.mjs"
```

## Conditions de diffusion

1. Rendre la révision mobile vérifiée accessible au service de compilation
   après autorisation. Sur macOS, utiliser `ios-production-archive` pour
   produire l’IPA signé sans publication. Comparer le verrou CocoaPods à
   la dernière archive validée. Le workflow `ios-production` envoie à TestFlight.
2. En préproduction, suivre `docs/recette-depot-video.md` et
   `docs/release-1.2.1-consentements.md` du mobile. Installer les règles,
   les lecteurs et les fonctions compatibles avec les deux versions, puis
   le portail, avant les réservations vidéo de version 2. Laisser les
   inscriptions et la demande générale d’acceptation indépendantes du lot.
3. Vérifier sur Android et iOS la mise à jour 70 vers 73 avec session
   conservée. Tester le dépôt interrompu, la lecture, les liens, la
   révocation des droits des mineurs, les notifications, les invitations,
   la récupération de compte et les codes supporters sur données fictives.
4. Rejouer le scénario concurrent en staging sur les deux clients. Mesurer
   latence, taux de réessai, délais dépassés et erreurs. Vérifier qu’un
   état confirmé persiste après rechargement. Si la contention est confirmée,
   étudier un enregistrement par couple vidéo et utilisateur avec compteur
   agrégé et lecture compatible avec le build 70, dans un lot distinct.
5. Suspendre la diffusion en cas de régression ou d’accès indu. Pour
   suspendre les nouvelles réservations, le plan mobile prévoit
   `VIDEO_UPLOAD_RESERVATIONS_ENABLED=false` en laissant
   `VIDEO_UPLOADS_ENABLED=true`. Un retour au code précédent ne retire pas
   les autorisations persistantes. Contrôler le fil, les liens et la file
   des suppressions après retrait.

## Maintenance après validation

Parmi les 15 dépendances Flutter directes communes relevées dans les deux
verrous, seul `video_player` diffère, en 2.11.1 sur le portail et 2.14.1
sur mobile. Commencer par un lot isolé avec tests de lecture et de
modération web. Les outils mobiles emploient `firebase-admin` 13.10.0,
les fonctions et le portail 14.6.0. Tester séparément la compatibilité
des scripts et des émulateurs avant d’aligner cette version majeure.
Conserver les verrous de la candidate pour chaque comparaison.
