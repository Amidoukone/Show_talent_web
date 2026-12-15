// Les garde-fous de la file d'examen des joueurs geres.
//
// Rien n'existait cote admin pour lire `managed_player_declarations` ni
// appeler `reviewManagedPlayerDeclaration` : ces tests exercent l'appelant --
// la charge utile reellement envoyee, l'ecran reellement monte, et le point
// de controle qui remplace la case qu'une structure n'a jamais le droit de
// s'auto-attester pour un mineur.
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:mocktail/mocktail.dart';
import 'package:show_talent/config/app_environment.dart';
import 'package:show_talent/config/app_routes.dart';
import 'package:show_talent/controller/managed_player_declaration_controller.dart';
import 'package:show_talent/dashboard/managed_player_declaration_review_widget.dart';
import 'package:show_talent/models/managed_player_declaration.dart';
import 'package:show_talent/models/user.dart';
import 'package:show_talent/services/admin_content_service.dart';
import 'package:show_talent/utils/admin_callable_action_catalog.dart';

import 'test_support/admin_test_helpers.dart';

class _MockFirebaseFunctions extends Mock implements FirebaseFunctions {}

class _MockHttpsCallable extends Mock implements HttpsCallable {}

class _MockHttpsCallableResult extends Mock
    implements HttpsCallableResult<dynamic> {}

class _MockFirestore extends Mock implements FirebaseFirestore {}

/// Un controleur qui n'ouvre aucun flux Firestore, sur le modele de
/// `_SeededClubLinkController`.
class _SeededDeclarationController extends ManagedPlayerDeclarationController {
  _SeededDeclarationController({
    List<ManagedPlayerDeclaration> seeded = const <ManagedPlayerDeclaration>[],
    AdminContentService? adminContentService,
    this.playersByUid = const <String, AppUser>{},
  }) : super(
         firestore: _MockFirestore(),
         adminContentService:
             adminContentService ?? AdminContentService.visualQa(),
       ) {
    pendingDeclarations.assignAll(seeded);
    isLoading.value = false;
  }

  final Map<String, AppUser> playersByUid;
  final List<String> fetchedUids = <String>[];

  int loadMoreCalls = 0;

  @override
  Future<void> loadMoreDeclarations() async {
    loadMoreCalls++;
  }

  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  Future<void> refreshDeclarations() async {}

  @override
  Future<AppUser?> fetchManagedPlayer(String uid) async {
    fetchedUids.add(uid);
    return playersByUid[uid];
  }
}

ManagedPlayerDeclaration _declaration({
  required String id,
  required String managedPlayerUid,
  required String clubUid,
  String? managedPlayerNom = 'Issa Koné',
  String status = ManagedPlayerDeclaration.statusPendingReview,
  DateTime? declaredAt,
  String? agreementRef = 'ACCORD-2026-011',
  Map<String, dynamic>? declaredFacts,
  bool archived = false,
}) {
  return ManagedPlayerDeclaration.fromMap(<String, dynamic>{
    'id': id,
    'managedPlayerUid': managedPlayerUid,
    'clubUid': clubUid,
    'managedPlayerNom': ?managedPlayerNom,
    'status': status,
    'declaredAt': Timestamp.fromDate(declaredAt ?? DateTime(2026, 10, 1)),
    'declaredUnderAgreementRef': ?agreementRef,
    'declaredFacts':
        declaredFacts ??
        {
          'positionCodes': ['ST'],
          'nationalities': ['ML'],
        },
    'managedPlayerArchived': archived,
  });
}

AppUser _managedPlayer({
  required String uid,
  bool isMinor = false,
  bool minorApproved = false,
}) {
  return AppUser.fromMap(<String, dynamic>{
    'uid': uid,
    'nom': 'Issa Koné',
    'role': 'joueur',
    'isManagedProfile': true,
    'isMinorProfile': isMinor,
    'minorProfileApproved': minorApproved,
    'emailVerified': true,
    'dateInscription': DateTime(2026, 1, 1),
    'dernierLogin': DateTime(2026, 1, 1),
  });
}

Future<_SeededDeclarationController> _pumpReview(
  WidgetTester tester, {
  required List<ManagedPlayerDeclaration> declarations,
  Map<String, AppUser> playersByUid = const <String, AppUser>{},
  AdminContentService? adminContentService,
}) async {
  final controller = _SeededDeclarationController(
    seeded: declarations,
    playersByUid: playersByUid,
    adminContentService: adminContentService,
  );
  addTearDown(controller.onClose);

  await pumpAdminTestApp(
    tester,
    ManagedPlayerDeclarationReviewWidget(
      controller: controller,
      userController: TestUserController(
        users: [
          buildTestUser(
            uid: 'club-1',
            nom: 'Académie Abidjan Nord',
            email: 'club@exemple.test',
            role: 'club',
          ),
        ],
      ),
    ),
  );
  await tester.pump();
  return controller;
}

void main() {
  group('modele de declaration', () {
    test('les noms de champs du depot mobile sont lus tels quels', () {
      final declaration = _declaration(
        id: 'd1',
        managedPlayerUid: 'player-1',
        clubUid: 'club-1',
        declaredFacts: <String, dynamic>{
          'positionCodes': ['ST'],
          'heightCm': 180,
        },
      );

      expect(declaration.id, 'd1');
      expect(declaration.managedPlayerUid, 'player-1');
      expect(declaration.clubUid, 'club-1');
      expect(declaration.managedPlayerNom, 'Issa Koné');
      expect(declaration.declaredUnderAgreementRef, 'ACCORD-2026-011');
      expect(declaration.isPendingReview, isTrue);
      expect(declaration.declaredFacts['heightCm'], 180);
      expect(declaration.statusLabel, 'En attente d’examen');
    });

    test('un etat inconnu est montre tel quel, pas traduit au hasard', () {
      final declaration = _declaration(
        id: 'd1',
        managedPlayerUid: 'p',
        clubUid: 'c',
        status: 'escalated',
      );

      expect(declaration.statusLabel, 'escalated');
      expect(declaration.isPendingReview, isFalse);
    });

    test('retiree par la structure avant examen a son propre libelle', () {
      final declaration = _declaration(
        id: 'd1',
        managedPlayerUid: 'p',
        clubUid: 'c',
        status: ManagedPlayerDeclaration.statusWithdrawn,
        archived: true,
      );

      expect(declaration.isWithdrawn, isTrue);
      expect(declaration.statusLabel, 'Retirée par la structure');
    });

    test('approuvee et refusee ont leur libelle propre', () {
      expect(
        _declaration(
          id: 'd1',
          managedPlayerUid: 'p',
          clubUid: 'c',
          status: ManagedPlayerDeclaration.statusApproved,
        ).statusLabel,
        'Approuvée',
      );
      expect(
        _declaration(
          id: 'd1',
          managedPlayerUid: 'p',
          clubUid: 'c',
          status: ManagedPlayerDeclaration.statusRejected,
        ).statusLabel,
        'Refusée',
      );
    });
  });

  group('appel du callable', () {
    late _MockFirebaseFunctions functions;
    late _MockHttpsCallable callable;
    late AdminContentService service;

    setUp(() {
      functions = _MockFirebaseFunctions();
      callable = _MockHttpsCallable();
      when(() => functions.httpsCallable(any())).thenReturn(callable);
      service = AdminContentService(functions: functions);

      final result = _MockHttpsCallableResult();
      when(() => result.data).thenReturn(<String, dynamic>{
        'success': true,
        'code': 'managed_player_declaration_approved',
        'message': 'Déclaration approuvée.',
      });
      when(() => callable.call(any())).thenAnswer((_) async => result);
    });

    test(
      'approuver sans accord parental n envoie pas guardianConsent',
      () async {
        final response = await service.reviewManagedPlayerDeclaration(
          declarationId: ' d1 ',
          decision: ManagedPlayerDeclaration.decisionApprove,
        );

        expect(response.success, isTrue);
        verify(
          () => functions.httpsCallable('reviewManagedPlayerDeclaration'),
        ).called(1);
        verify(
          () => callable.call(<String, dynamic>{
            'declarationId': 'd1',
            'decision': 'approve',
          }),
        ).called(1);
      },
    );

    test('approuver un mineur envoie l accord parental consigne', () async {
      await service.reviewManagedPlayerDeclaration(
        declarationId: 'd1',
        decision: ManagedPlayerDeclaration.decisionApprove,
        guardianConsent: <String, dynamic>{
          'guardianName': 'Aïcha Koné',
          'relationship': 'parent',
          'method': 'oral_confirmation',
          'evidenceReference': '',
          'mediaAllowed': true,
          'confirmed': true,
        },
      );

      verify(
        () => callable.call(<String, dynamic>{
          'declarationId': 'd1',
          'decision': 'approve',
          'guardianConsent': <String, dynamic>{
            'guardianName': 'Aïcha Koné',
            'relationship': 'parent',
            'method': 'oral_confirmation',
            'evidenceReference': '',
            'mediaAllowed': true,
            'confirmed': true,
          },
        }),
      ).called(1);
    });

    test('refuser envoie le motif, jamais un accord parental', () async {
      await service.reviewManagedPlayerDeclaration(
        declarationId: 'd1',
        decision: ManagedPlayerDeclaration.decisionReject,
        rejectionReason: '  Faits incohérents.  ',
      );

      verify(
        () => callable.call(<String, dynamic>{
          'declarationId': 'd1',
          'decision': 'reject',
          'rejectionReason': 'Faits incohérents.',
        }),
      ).called(1);
    });

    test('un identifiant vide ne part jamais sur le reseau', () async {
      final response = await service.reviewManagedPlayerDeclaration(
        declarationId: '   ',
        decision: ManagedPlayerDeclaration.decisionApprove,
      );

      expect(response.success, isFalse);
      expect(response.code, 'invalid_declaration_id');
      verifyNever(() => callable.call(any()));
    });
  });

  group('accessibilite de la surface', () {
    test('le catalogue porte l entree, raccordee a une interface', () {
      final entry = adminCallableActions.firstWhere(
        (action) => action.callableName == 'reviewManagedPlayerDeclaration',
      );

      expect(entry.isAvailableInBackend, isTrue);
      expect(entry.isConnectedInUi, isTrue);
      expect(
        entry.uiSurfaces,
        contains('ManagedPlayerDeclarationReviewWidget'),
      );
    });

    test('l onglet est monte en fin de liste, groupe Moderation', () {
      final index = dashboardItemIndex('Joueurs gérés');
      expect(index, dashboardItemCount - 1);
      expect(
        dashboardScreenIndex('ManagedPlayerDeclarationReviewWidget'),
        index,
      );
      expect(dashboardGroupIndices('Modération'), contains(index));
    });

    test('le controleur est enregistre par la liaison du tableau de bord', () {
      expect(
        File('lib/config/app_page_bindings.dart').readAsStringSync(),
        contains('ManagedPlayerDeclarationController'),
      );
    });

    test('le lien profond resout vers le dernier onglet', () {
      final index = dashboardItemIndex('Joueurs gérés');
      for (final slug in const <String>['managed-players', 'joueurs-geres']) {
        expect(
          AppRoutes.resolveDashboardInitialIndex(
            environment: AppEnvironment.local,
            uri: Uri.parse('http://localhost:8080/#/admin-dashboard?tab=$slug'),
          ),
          index,
          reason: 'le lien profond « $slug » doit ouvrir la file',
        );
      }
    });
  });

  group('ecran de revue', () {
    testWidgets('une recherche peut continuer sur la page suivante', (
      tester,
    ) async {
      final controller = await _pumpReview(
        tester,
        declarations: [
          _declaration(
            id: 'd1',
            managedPlayerUid: 'player-1',
            clubUid: 'club-1',
          ),
        ],
      );
      controller.hasMore.value = true;
      await tester.enterText(find.byType(TextField), 'introuvable');
      await tester.pumpAndSettle();
      final next = find.text('Charger les déclarations suivantes');
      await tester.ensureVisible(next);
      await tester.tap(next);
      expect(controller.loadMoreCalls, 1);
    });

    testWidgets('une file illisible reste signalée comme en attente', (
      tester,
    ) async {
      final controller = await _pumpReview(tester, declarations: const []);
      controller.unreadableDeclarations.value = 2;
      await tester.pump();
      expect(find.text('Déclarations en attente illisibles'), findsOneWidget);
      expect(find.text('Aucune déclaration à examiner'), findsNothing);
    });

    testWidgets('une declaration en attente est listee', (tester) async {
      await _pumpReview(
        tester,
        declarations: [
          _declaration(
            id: 'd1',
            managedPlayerUid: 'player-1',
            clubUid: 'club-1',
          ),
        ],
      );

      expect(find.text('Issa Koné'), findsOneWidget);
      expect(find.text('Académie Abidjan Nord'), findsOneWidget);
    });

    testWidgets('aucune declaration le dit sans crier a la panne', (
      tester,
    ) async {
      await _pumpReview(tester, declarations: const []);

      expect(find.text('Aucune déclaration à examiner'), findsOneWidget);
    });

    testWidgets(
      'approuver un joueur non mineur ne demande aucun accord parental',
      (tester) async {
        await _pumpReview(
          tester,
          declarations: [
            _declaration(
              id: 'd1',
              managedPlayerUid: 'player-1',
              clubUid: 'club-1',
            ),
          ],
          playersByUid: {'player-1': _managedPlayer(uid: 'player-1')},
        );

        await tester.tap(find.byIcon(Icons.gavel_rounded).first);
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Ce joueur n’est pas mineur, ou son accord parental est '
            'déjà approuvé : approuver publie directement les faits '
            'déclarés.',
          ),
          findsOneWidget,
        );

        final approveButton = tester.widget<FilledButton>(
          find.byType(FilledButton),
        );
        expect(approveButton.onPressed, isNotNull);
      },
    );

    testWidgets(
      'un mineur jamais approuve exige l accord parental avant d approuver',
      (tester) async {
        await _pumpReview(
          tester,
          declarations: [
            _declaration(
              id: 'd1',
              managedPlayerUid: 'player-1',
              clubUid: 'club-1',
            ),
          ],
          playersByUid: {
            'player-1': _managedPlayer(
              uid: 'player-1',
              isMinor: true,
              minorApproved: false,
            ),
          },
        );

        await tester.tap(find.byIcon(Icons.gavel_rounded).first);
        await tester.pumpAndSettle();

        expect(find.text('Accord parental à consigner'), findsOneWidget);

        // Sans rien saisir, approuver reste desarme : c'est le point de
        // controle qui remplace la case qu'une structure n'a jamais le
        // droit de s'auto-attester.
        expect(
          tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
          isNull,
        );

        await tester.enterText(
          find.widgetWithText(TextField, 'Nom du représentant légal'),
          'Aïcha Koné',
        );
        await tester.pump();

        // Le nom seul ne suffit pas : la case d'attestation reste requise.
        expect(
          tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
          isNull,
        );

        // La case d'attestation est la seconde : mediaAllowed, puis confirmed.
        await tester.tap(find.byType(Checkbox).last);
        await tester.pump();

        expect(
          tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
          isNotNull,
        );
      },
    );

    testWidgets('une fiche joueur introuvable desarme l approbation', (
      tester,
    ) async {
      await _pumpReview(
        tester,
        declarations: [
          _declaration(
            id: 'd1',
            managedPlayerUid: 'player-1',
            clubUid: 'club-1',
          ),
        ],
        playersByUid: const <String, AppUser>{},
      );

      await tester.tap(find.byIcon(Icons.gavel_rounded).first);
      await tester.pumpAndSettle();

      expect(
        find.textContaining('La fiche de ce joueur n’a pas pu être lue'),
        findsOneWidget,
      );
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
    });

    testWidgets('un joueur retire par la structure desarme l examen', (
      tester,
    ) async {
      // Le bug reel que ce test fixe : archiveManagedPlayer ne touche
      // jamais le `status` de la declaration en attente, seulement son
      // marqueur `managedPlayerArchived`. Sans ce garde-fou, approuver ici
      // republierait les faits -- et reactiverait un mineur jamais encore
      // approuve -- sur un joueur que la structure a deja cesse de gerer.
      await _pumpReview(
        tester,
        declarations: [
          _declaration(
            id: 'd1',
            managedPlayerUid: 'player-1',
            clubUid: 'club-1',
            archived: true,
          ),
        ],
        playersByUid: {'player-1': _managedPlayer(uid: 'player-1')},
      );

      expect(find.text('Retiré par la structure'), findsOneWidget);

      final gavelButton = tester.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(Icons.gavel_rounded),
          matching: find.byType(IconButton),
        ),
      );
      expect(gavelButton.onPressed, isNull);
    });

    testWidgets('dossier incomplet, validation bloquée et motif proposé', (
      tester,
    ) async {
      await _pumpReview(
        tester,
        declarations: [
          _declaration(
            id: 'd',
            managedPlayerUid: 'p',
            clubUid: 'c',
            declaredFacts: {
              'positionCodes': ['ST'],
            },
          ),
        ],
        playersByUid: {'p': _managedPlayer(uid: 'p')},
      );
      await tester.tap(find.byIcon(Icons.gavel_rounded).first);
      await tester.pumpAndSettle();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      expect(find.textContaining('Ajoutez une nationalité'), findsOneWidget);
      await tester.tap(find.text('Refuser').first);
      await tester.pumpAndSettle();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );
      expect(find.textContaining('Ajoutez une nationalité'), findsOneWidget);
    });

    testWidgets('refuser exige un motif', (tester) async {
      await _pumpReview(
        tester,
        declarations: [
          _declaration(
            id: 'd1',
            managedPlayerUid: 'player-1',
            clubUid: 'club-1',
          ),
        ],
        playersByUid: {'player-1': _managedPlayer(uid: 'player-1')},
      );

      await tester.tap(find.byIcon(Icons.gavel_rounded).first);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Refuser').first);
      await tester.pumpAndSettle();

      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );

      await tester.enterText(
        find.widgetWithText(TextField, 'Motif transmis à la structure'),
        'Faits incohérents.',
      );
      await tester.pump();

      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );
    });

    testWidgets('un verdict applique retire la declaration de la file', (
      tester,
    ) async {
      final functions = _MockFirebaseFunctions();
      final callable = _MockHttpsCallable();
      when(() => functions.httpsCallable(any())).thenReturn(callable);
      final result = _MockHttpsCallableResult();
      when(() => result.data).thenReturn(<String, dynamic>{
        'success': true,
        'code': 'managed_player_declaration_approved',
        'message': 'Déclaration approuvée.',
      });
      when(() => callable.call(any())).thenAnswer((_) async => result);

      await _pumpReview(
        tester,
        declarations: [
          _declaration(
            id: 'd1',
            managedPlayerUid: 'player-1',
            clubUid: 'club-1',
          ),
        ],
        playersByUid: {'player-1': _managedPlayer(uid: 'player-1')},
        adminContentService: AdminContentService(functions: functions),
      );

      expect(find.text('Issa Koné'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.gavel_rounded).first);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Approuver').last);
      await tester.pumpAndSettle();

      expect(find.text('Issa Koné'), findsNothing);
      expect(find.text('Aucune déclaration à examiner'), findsOneWidget);
    });
  });
}
