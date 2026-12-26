# Adfoot Admin Portal

Portail d administration Adfoot (Flutter) relie au backend Firebase partage.

## Getting Started

Ce projet fournit le portail admin et les scripts d exploitation pour l environnement partage mobile/admin.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Admin / Mobile Shared Backend Contract

Le projet mobile public et le projet admin utilisent le meme backend Firebase
partage :

- projectId : determine par `APP_ENV` et `FIREBASE_PROJECT_ID`
- Firebase Auth
- Firestore
- Cloud Functions
- Storage : aligne sur le projet Firebase actif

Documents de reference associes :

- [docs/prd-runbook-exploitation-inter-depots.md](docs/prd-runbook-exploitation-inter-depots.md)
- [docs/runbook-production-admin-mobile.md](docs/runbook-production-admin-mobile.md)
- [docs/admin-offer-event-delete-deploy-smoketest.md](docs/admin-offer-event-delete-deploy-smoketest.md)
- [docs/admin-offer-event-rollout-plan.md](docs/admin-offer-event-rollout-plan.md)

## Secrets and Firebase config

Les fichiers suivants sont strictement locaux et ne doivent jamais etre pushes :

- `android/app/google-services.json`
- `ios/Runner/GoogleService-Info.plist`
- `lib/firebase_options.dart`
- `.credentials/*`
- `.env*`
- `config/*.json` (sauf `config/*.example.json`)

Templates disponibles dans le repo :

- `android/app/google-services.example.json`
- `lib/firebase_options.example.dart`
- `config/web-staging.example.json` (config Firebase Web SDK staging, utilisee par
  `scripts/build_web_staging.ps1` / `npm run build:web:staging`) : copier vers
  `config/web-staging.json` et remplir avec `firebase apps:sdkconfig web <appId>
  --project adfoot-staging`

Configuration locale rapide (PowerShell) :

```powershell
Copy-Item android/app/google-services.example.json android/app/google-services.json
Copy-Item lib/firebase_options.example.dart lib/firebase_options.dart
```

Puis generez les vraies valeurs Firebase avec FlutterFire CLI :

```powershell
flutterfire configure
```

Important : si une cle a deja ete exposee dans l historique Git, revoquez/rotatez la cle
dans Firebase/Google Cloud et purgez l historique du depot avant de pousser.

## Roles

Seuls les supporters qui déclarent avoir au moins 18 ans peuvent s’inscrire
dans l’application lorsque `config/fan_signup` est ouvert. Les mineurs passent
par Adfoot. Les autres rôles conservent leur parcours actuel.

La liste et la fiche indiquent « Inscription publique » pour les comptes
`fan` créés par ce parcours. Utiliser la gestion des utilisateurs pour les
retrouver et gérer leur accès. La création sur une adresse déjà inscrite
par ce parcours est refusée. Pour récupérer son accès, le supporter utilise
« Mot de passe oublié » sur le mobile.

Roles metier provisionnes par l administration :

- `joueur`
- `fan`
- `club`
- `recruteur`
- `agent`

Role Firestore des operateurs admin :

- `admin`

Claims admin reconnus :

- `admin`
- `platformAdmin`
- `superAdmin`

Le niveau reel d administration repose sur les custom claims, pas sur le seul
champ Firestore `role`.

## Mobile public

L application mobile publique :

- réserve l’inscription publique aux supporters majeurs lorsque le service est ouvert
- refuse la connexion si `/users/{uid}` est absent
- refuse la connexion si `authDisabled == true`
- refuse les comptes reserves au portail admin

## Portail admin

Le portail admin :

- authentifie uniquement des operateurs admin valides
- exige un document `/users/{uid}`
- exige `role == 'admin'`
- exige au moins un claim `admin|platformAdmin|superAdmin`
- refuse `authDisabled == true`
- ne cree plus d admins cote client
- provisionne tous les comptes metier via `provisionManagedAccount`

Pour la mise en page et les regles visuelles des ecrans (surfaces,
espacement, gabarit d'un ecran de liste, modele d'actions, fiche laterale),
voir `docs/admin-design-system.md`.

## Cloud Functions admin

Toutes les operations sensibles passent par les callables backend partagees :

Gestion de comptes (voir `lib/services/managed_account_service.dart`) :

- `provisionManagedAccount`
- `deleteManagedAccount`
- `changeManagedAccountRole`
- `resendManagedAccountInvite`
- `disableManagedAccountAuth`
- `enableManagedAccountAuth`
- `updateManagedAccountProfile`
- `setManagedAccountMembership`
- `withdrawManagedMinorConsent`

Moderation de contenu (voir `lib/services/admin_content_service.dart` et
[docs/admin-offer-event-rollout-plan.md](docs/admin-offer-event-rollout-plan.md)) :

- `adminSetOfferStatus`
- `adminDeleteOffer`
- `adminSetEventStatus`
- `adminDeleteEvent`
- `adminSetVideoStatus`
- `adminRejectVideo`
- `adminDeleteVideo`
- `adminSetContactIntakeFollowUp`
- `adminDeleteContactIntake`
- `adminDeleteContactIntakeConversation`
- `reviewContractStatusProof`
- `endClubLink`

Tous sont catalogues dans `lib/utils/admin_callable_action_catalog.dart`.
Volontairement sans compte chiffre ici : la version precedente de cette
phrase en annoncait dix-neuf alors qu'il y en avait vingt-trois, et un
nombre fige dans de la prose redevient faux au commit suivant. Le
catalogue est la seule liste.

`npm run contract:mobile` verifie l'accord avec le depot mobile **dans les
deux sens** :

- chaque callable de la liste requise du depot mobile est bien atteint par
  ce portail -- un backend livre que rien n'appelle est une capacite qui
  n'atteint personne ;
- chaque callable que ce portail appelle existe bien dans
  `functions/src/index.ts` -- c'est la direction que le runbook raconte
  comme incident : un appel sans backend rend `not-found`, et l'operateur
  lit un message qui parle de reseau.

La seconde verification echoue donc tant que les Cloud Functions ne sont
pas fusionnees cote mobile. C'est voulu : elle materialise l'ordre de
deploiement.

Le portail admin doit appeler ces fonctions via :

- `FirebaseFunctions.instanceFor(region: AppEnvironmentConfig.functionsRegion)`

## Multi-environnement

Le portail admin est maintenant multi-environnement :

- `lib/config/app_environment.dart` centralise `projectId`, `functionsRegion` et les `FirebaseOptions`
- `lib/config/firebase_bootstrap.dart` initialise Firebase avec cet environnement
- l ecran de provisionnement affiche clairement l environnement actif, le `projectId` cible et la region Functions
- utiliser `APP_ENV`, `FIREBASE_PROJECT_ID` et `FIREBASE_FUNCTIONS_REGION` via `--dart-define` pour viser le bon projet

Le projet Firebase par defaut de la CLI (`.firebaserc` -> `default`) est
`adfoot-staging`, pas `adfoot-production` -- aligne avec le depot mobile.
Une commande `firebase` lancee sans `--project` explicite touche donc
toujours staging en premier lieu ; viser la production demande
`--project production` (ou `adfoot-production`) explicitement. C'est un
changement volontaire par rapport a l'ancien defaut (production) pour
reduire le risque d'executer une commande sur le mauvais projet par erreur.

## Production release checks

Depuis la racine du portail admin :

```powershell
npm.cmd run production:check
npm.cmd run contract:mobile
npm.cmd run test
npm.cmd run analyze
```

Commande groupee avant publication du portail admin :

```powershell
npm.cmd run release:check
```

Build web production :

```powershell
npm.cmd run build:web:production
```

## App Check (portail admin)

App Check est integre cote client mais desactive par defaut : aucun
comportement existant ne change tant que les deux dart-define suivants ne
sont pas fournis au build :

- `APP_CHECK_ENABLED=true`
- `APP_CHECK_WEB_RECAPTCHA_SITE_KEY=<cle du fournisseur reCAPTCHA v3>`

Etape manuelle prealable (console Firebase, non scriptable) : dans
Firebase Console > App Check, enregistrer un fournisseur reCAPTCHA v3 pour
l app Web `1:975666203662:web:75e8ffc66e6340bf32005f` (projet
`adfoot-production`) et recuperer la cle de site associee.

Important : activer App Check cote client ne suffit pas a proteger les
callables admin. L enforcement (`enforceAppCheck`) est defini cote Cloud
Functions, dans le depot mobile (`functions/src/admin_account_support.ts`),
et doit rester desactive pour les callables admin tant que le token envoye
par ce portail n a pas ete valide en staging. Voir le suivi dedie avant de
modifier ce fichier.

## Telemetrie d'erreur (Sentry)

Les erreurs non interceptees (`AppBootstrap.reportZoneError`,
`FlutterError.onError`) sont toujours loguees dans la console du navigateur,
mais ce n'etait jusqu'ici le seul filet de securite en production -- aucune
alerte, aucun historique. `ErrorReportingService`
(`lib/services/error_reporting_service.dart`) ajoute Sentry en complement,
desactive par defaut : aucun comportement existant ne change tant que les
deux dart-define suivants ne sont pas fournis au build :

- `SENTRY_ENABLED=true`
- `SENTRY_DSN=<DSN du projet Sentry>`

Ce n'est pas un secret au sens strict (le DSN est concu pour etre expose
cote client, comme `APP_CHECK_WEB_RECAPTCHA_SITE_KEY` ci-dessus) : il vit
directement dans `package.json` / `config/web-staging.json`.

Active depuis le 2026-10-09 (projet Sentry `adfoot-admin`, org `adfoot`,
plan Developer gratuit, un seul projet pour les deux environnements --
distingues via le tag `environment` que le code envoie deja) :

- production : `build:web:production` dans `package.json` porte
  `SENTRY_ENABLED=true` et le DSN en dur.
- staging : le champ `sentryDsn` dans `config/web-staging.json` (local, non
  versionne -- voir `config/web-staging.example.json` pour le modele) porte
  le meme DSN. `build_web_staging.ps1` et `run_web_staging.ps1` l'activent
  automatiquement quand ce champ est rempli.

Pour retrouver ou faire tourner le DSN : Sentry -> Settings -> Projects ->
`adfoot-admin` -> Client Keys (DSN).

## Firebase Hosting (portail admin)

Deux sites Hosting dedies existent, distincts des sites marketing mobile
(`adfoot-production` / `adfoot-staging`, a ne jamais toucher depuis ce
depot) :

- staging : site `adfoot-admin-staging` (projet `adfoot-staging`),
  target `admin-staging`
- production : site `adfoot-admin` (projet `adfoot-production`),
  target `admin-production`

Deploiement :

```powershell
npm.cmd run deploy:web:staging
npm.cmd run deploy:web:production
```

`deploy:web:production` relance `release:check` avant de builder et
deployer. Toujours valider visuellement le staging avant de lancer le
deploiement production.

Le script `contract:mobile` cherche par defaut le depot mobile dans :

```text
%USERPROFILE%\Desktop\ODC_PROJECT\MOBILE\Show-Talent
```

Si le chemin change, definir `ADFOOT_MOBILE_REPO` avant de lancer le script.

## Bootstrap admin

Les operateurs admin sont crees uniquement via Admin SDK, depuis le depot
admin, avec :

- `scripts/create_admin_account.mjs`

Le bootstrap doit :

- creer ou mettre a jour Firebase Auth
- poser le custom claim admin
- creer ou mettre a jour `/users/{uid}`

Le document Firestore admin attendu :

- `role: 'admin'`
- `authDisabled: false`
- `createdByAdmin: false`

## Comptes provisionnes

Le portail utilise `provisionManagedAccount` pour ses invitations. Le parcours
supporter utilise `requestFanSignup` puis `completeFanSignup` sur le mobile.

Le portail admin recupere :

- `uid`
- `email`
- `role`
- `existingUser`
- `passwordSetupLink`
- `emailVerificationLink`

## Regle de coherence

Le backend Firebase partage est la source d autorite unique pour :

- Auth
- custom claims
- Firestore `/users`
- cycle de vie des comptes crees par l administration

## Admin account script

This repository also includes a small Node script to create or update an admin
account in the shared Firebase project.

1. Install the tooling:

```bash
npm install
```

2. Provide Firebase Admin credentials with one of these environment variables:

- `FIREBASE_SERVICE_ACCOUNT_KEY_PATH`
- `GOOGLE_APPLICATION_CREDENTIALS`

3. Run the script with the admin identity you want to provision:

```bash
npm run create-admin -- --email admin@adfoot.com --password "TempPass123!" --name "Admin Adfoot" --claim admin
```

The script will:

- create or update the Firebase Auth user
- set an admin custom claim
- create or update `/users/{uid}` in Firestore

Important details:

- The dashboard only accepts the account if `/users/{uid}` exists,
  `authDisabled` is `false`, `role` is `admin`, and one of the custom claims
  `admin`, `platformAdmin`, or `superAdmin` is present.
- Re-running the script is safe: it updates the Auth user, normalizes the admin
  claims, and upserts the Firestore profile.
- Keep the Firestore role as `admin` unless you intentionally need another
  stored label. Access control is based on custom claims, not on `role`.
- In this script, `estActif` is derived from the provisioned Auth user
  (`emailVerified`) instead of being documented as an unconditional hardcoded
  `true`.
- Use a temporary password and ask the operator to change it after first login.

Quick PowerShell example:

```powershell
$env:FIREBASE_SERVICE_ACCOUNT_KEY_PATH="C:\secrets\serviceAccount.json"
npm.cmd run create-admin -- --email admin@adfoot.com --password "TempPass123!" --name "Admin Adfoot" --claim admin
```

If PowerShell blocks `npm.ps1`, use `npm.cmd` as shown above.

Available options:

- `--email`
- `--password`
- `--name`
- `--claim` with `admin`, `platformAdmin`, or `superAdmin`
- `--role`
- `--projectId`
- `--serviceAccount`
- `--help`



