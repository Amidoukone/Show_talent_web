import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:show_talent/dashboard/user_management_widget.dart';
import 'package:show_talent/services/managed_account_service.dart';
import 'package:show_talent/models/contract_status_proof.dart';
import 'package:show_talent/models/user.dart';
import 'package:show_talent/services/admin_document_service.dart';

import 'test_support/admin_test_helpers.dart';

class _ProofService extends AdminDocumentService {
  _ProofService() : super.visualQa();
  Object? opened;
  @override
  Future<AdminDocumentLink> resolve(Object? rawReference) async {
    opened = rawReference;
    return const AdminDocumentLink.failure(
      message: 'Document indisponible en test.',
    );
  }
}

void main() {
  testWidgets(
    'la fiche conserve l’origine publique du supporter sans proposer une invitation',
    (tester) async {
      addTearDown(Get.reset);
      final fan = AppUser.fromMap({
        'uid': 'fan-signup',
        'role': 'fan',
        'nom': 'Supporter Test',
        'emailVerified': true,
        'estActif': true,
        'registrationSource': 'public_fan',
      });
      await pumpAdminTestApp(
        tester,
        UserManagementWidget(
          selectedRole: 'Tous',
          userController: TestUserController(users: [fan]),
          managedAccountService: ManagedAccountService(
            callableExecutor: (_, _) async => {'success': true},
          ),
          documentService: _ProofService(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Inscription publique'), findsOneWidget);
      final open = find.byTooltip('Ouvrir la fiche');
      await tester.ensureVisible(open);
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Supporter · Inscription publique'),
        findsOneWidget,
      );
      expect(find.text('Renvoyer l’invitation'), findsNothing);
      expect(find.text('Droits'), findsNothing);
    },
  );
  test('la fiche conserve les droits et les restrictions de la liste', () {
    AppUser read(Map<String, dynamic> state) => AppUser.fromMap(
      AppUser.fromMap({
        'uid': 'business',
        'nom': 'Test',
        'estActif': true,
        'role': 'joueur',
        'createdByAdmin': true,
        'emailVerified': true,
        ...state,
      }).toMap(),
    );
    expect(read({}).canReceiveInvitation, isTrue);
    expect(read({}).canAppearInMessagingDirectory, isTrue);
    expect(
      read({'minorProtectionRequired': true}).canAppearInMessagingDirectory,
      isFalse,
    );
    final waiting = read({'isMinorProfile': true});
    expect(waiting.canReceiveInvitation, isFalse);
    expect(waiting.canChangeBusinessRole, isFalse);
    expect(
      read({
        'isMinorProfile': true,
        'minorProfileApproved': true,
      }).canReceiveInvitation,
      isTrue,
    );
    expect(read({'authDisabled': true}).canReceiveInvitation, isFalse);
    for (final state in [
      {'accountErasurePending': true},
      {'managedPlayerArchived': true},
      {'isManagedProfile': true},
      {'role': 'admin'},
    ]) {
      final account = read(state);
      expect(account.canReceiveInvitation, isFalse);
      expect(account.canManageLogin, isFalse);
      expect(account.canAppearInMessagingDirectory, isFalse);
      expect(account.canChangeBusinessRole, isFalse);
    }
  });
  testWidgets(
    'la fiche ouvre le justificatif en attente du joueur sélectionné',
    (tester) async {
      addTearDown(Get.reset);
      const url = 'gs://demo/identityDocuments/p/contractProofs/contract_1.pdf';
      final player =
          buildTestUser(
              uid: 'p',
              nom: 'Test Player',
              email: 'test@example.invalid',
              role: 'joueur',
              createdByAdmin: true,
            )
            ..contractStatusProof = const ContractStatusProof(
              submitted: true,
              status: 'pending',
              fileUrl: url,
            );
      final service = _ProofService();
      await pumpAdminTestApp(
        tester,
        UserManagementWidget(
          selectedRole: 'Tous',
          userController: TestUserController(users: [player]),
          managedAccountService: ManagedAccountService(
            callableExecutor: (_, _) async => {'success': true},
          ),
          documentService: service,
        ),
      );
      await tester.pumpAndSettle();
      final open = find.byTooltip('Ouvrir la fiche');
      await tester.ensureVisible(open);
      await tester.tap(open);
      await tester.pumpAndSettle();
      final review = find.text('Examiner le justificatif');
      await tester.ensureVisible(review);
      await tester.tap(review);
      await tester.pump();
      expect(service.opened, url);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    },
  );
  testWidgets('un échec du relais laisse le lien disponible dans le dialogue', (
    tester,
  ) async {
    addTearDown(Get.reset);
    final controller = TestUserController(
      users: [
        buildTestUser(
          uid: 'invite',
          nom: 'Joueur',
          email: 'invite@example.invalid',
          role: 'joueur',
          createdByAdmin: true,
        ),
      ],
    );
    await pumpAdminTestApp(
      tester,
      UserManagementWidget(
        selectedRole: 'Tous',
        userController: controller,
        managedAccountService: ManagedAccountService(
          callableExecutor: (_, _) async => {
            'success': true,
            'data': {
              'uid': 'invite',
              'email': 'invite@example.invalid',
              'role': 'joueur',
              'existingUser': true,
              'passwordSetupLink': 'https://example.invalid/demo',
              'inviteEmailSent': false,
              'inviteEmailReason': 'send_failed',
            },
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final menu = find.byType(PopupMenuButton<int>);
    await tester.ensureVisible(menu);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Renvoyer l’invitation').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Invitation renvoyée'), findsNothing);
    expect(
      find.textContaining('L’envoi automatique a échoué.'),
      findsOneWidget,
    );
    expect(find.text('https://example.invalid/demo'), findsOneWidget);
    Navigator.of(tester.element(find.byType(AlertDialog))).pop();
    await tester.pumpAndSettle();
  });

  testWidgets('le support reçoit une invitation sans rôle administré', (
    tester,
  ) async {
    addTearDown(Get.reset);
    String? invited;
    final controller = TestUserController(
      users: [
        buildTestUser(
          uid: 'adfoot-support',
          nom: 'Adfoot Support',
          email: 'support@adfoot.org',
          role: 'fan',
          createdByAdmin: false,
        ),
      ],
    );
    await pumpAdminTestApp(
      tester,
      UserManagementWidget(
        selectedRole: 'Tous',
        userController: controller,
        managedAccountService: ManagedAccountService(
          callableExecutor: (name, payload) async {
            expect(name, 'resendManagedAccountInvite');
            invited = payload['uid'] as String?;
            return {
              'success': true,
              'data': {
                'uid': invited,
                'email': 'support@adfoot.org',
                'role': 'fan',
                'existingUser': true,
                'inviteEmailSent': true,
              },
            };
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final menu = find.byType(PopupMenuButton<int>);
    await tester.ensureVisible(menu);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(find.text('Changer le rôle'), findsNothing);
    await tester.tap(find.text('Renvoyer l’invitation'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(invited, 'adfoot-support');
    Navigator.of(tester.element(find.byType(AlertDialog))).pop();
    await tester.pumpAndSettle();
  });

  testWidgets(
    'le compte adfoot-support garde ses boutons suspendre/supprimer désarmés',
    (tester) async {
      addTearDown(Get.reset);
      final controller = TestUserController(
        users: [
          buildTestUser(
            uid: 'adfoot-support',
            nom: 'Adfoot Support',
            email: 'support@adfoot.org',
            role: 'fan',
            createdByAdmin: false,
          ),
        ],
      );
      await pumpAdminTestApp(
        tester,
        UserManagementWidget(
          selectedRole: 'Tous',
          userController: controller,
          managedAccountService: ManagedAccountService(
            callableExecutor: (_, _) async {
              fail(
                'aucun callable ne doit être appelé : les boutons sont désarmés',
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final lockButton = find.ancestor(
        of: find.byIcon(Icons.lock_outline_rounded),
        matching: find.byType(IconButton),
      );
      expect(lockButton, findsOneWidget);
      expect(tester.widget<IconButton>(lockButton).onPressed, isNull);
      expect(
        find.byTooltip(
          'Tient la messagerie médiatisée : suspension refusée par le serveur',
        ),
        findsOneWidget,
      );

      // « Supprimer » vit dans le menu « … » : l'ouvrir avant de lire son
      // état, puisque itemBuilder n'est évalué qu'à ce moment-là.
      final menu = find.byType(PopupMenuButton<int>);
      await tester.ensureVisible(menu);
      await tester.tap(menu);
      await tester.pumpAndSettle();

      const disabledDeleteLabel =
          'Tient la messagerie médiatisée : suppression refusée par le serveur';
      final deleteItem = find.widgetWithText(
        PopupMenuItem<int>,
        disabledDeleteLabel,
      );
      expect(deleteItem, findsOneWidget);
      expect(tester.widget<PopupMenuItem<int>>(deleteItem).enabled, isFalse);

      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'an incomplete Auth deletion is explained after the admin action',
    (tester) async {
      addTearDown(Get.reset);
      final controller = TestUserController(
        users: [
          buildTestUser(
            uid: 'pending-user',
            nom: 'Compte en attente',
            email: 'pending@example.invalid',
            role: 'joueur',
            createdByAdmin: true,
          ),
        ],
      );
      final service = ManagedAccountService(
        callableExecutor: (name, payload) async => {
          'success': true,
          'code': 'managed_account_deleted_auth_pending',
          'message': 'Donnees supprimees. Finalisation du compte en cours.',
          'data': {'authDeleted': false},
        },
      );
      await pumpAdminTestApp(
        tester,
        UserManagementWidget(
          selectedRole: 'Tous',
          userController: controller,
          managedAccountService: service,
        ),
      );
      await tester.pumpAndSettle();
      final menu = find.byType(PopupMenuButton<int>);
      await tester.ensureVisible(menu);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Supprimer').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Supprimer').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.text('Donnees supprimees. Finalisation du compte en cours.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('La suppression admin a ete demandee'),
        findsNothing,
      );
      Get.closeAllSnackbars();
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('loading failures are visible and can be retried', (
    tester,
  ) async {
    final controller = TestUserController();
    controller.usersLoadError.value = 'Connexion indisponible';
    await pumpAdminTestApp(
      tester,
      UserManagementWidget(
        selectedRole: 'Tous',
        userController: controller,
        managedAccountService: ManagedAccountService(
          callableExecutor: (name, payload) async => <String, dynamic>{},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Chargement incomplet'), findsOneWidget);
    expect(find.text('Aucun utilisateur trouvé'), findsNothing);
    await tester.ensureVisible(find.text('Réessayer'));
    await tester.tap(find.text('Réessayer'));
    await tester.pumpAndSettle();
    expect(controller.retries, 1);
    expect(find.text('Chargement incomplet'), findsNothing);
    controller.privateContactLoadError.value = 'Coordonnées indisponibles';
    await tester.pumpAndSettle();
    expect(find.text('Coordonnées indisponibles'), findsOneWidget);
  });

  testWidgets('live deletion clamps a user page after the list shrinks', (
    tester,
  ) async {
    final controller = TestUserController(
      users: List.generate(
        30,
        (i) => buildTestUser(
          uid: 'page-$i',
          nom: 'Compte $i',
          email: 'test$i@example.invalid',
          role: 'joueur',
        ),
      ),
    );
    await pumpAdminTestApp(
      tester,
      UserManagementWidget(
        selectedRole: 'Tous',
        userController: controller,
        managedAccountService: ManagedAccountService(
          callableExecutor: (name, payload) async => <String, dynamic>{},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final next = find.byIcon(Icons.chevron_right_rounded);
    await tester.ensureVisible(next);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('Compte 25'), findsOneWidget);

    // La liste se vide en direct sous l'opérateur resté en page 2 : la
    // page affichée doit retomber sur la première au lieu de lire au-delà
    // de la fin de liste.
    controller.seededUsers.removeRange(1, 30);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Compte 0'), findsOneWidget);
  });

  ManagedAccountService buildService() {
    return ManagedAccountService(
      callableExecutor: (callableName, payload) async => <String, dynamic>{
        'uid': payload['uid'] ?? 'test-uid',
        'email': 'user@example.com',
        'role': payload['role'] ?? 'joueur',
        'existingUser': false,
      },
    );
  }

  Future<void> expectAdminActionsForRole(
    WidgetTester tester,
    String role,
  ) async {
    final controller = TestUserController(
      users: [
        buildTestUser(
          uid: 'user-$role',
          nom: 'User $role',
          email: '$role@example.com',
          role: role,
          createdByAdmin: true,
        ),
      ],
    );

    await pumpAdminTestApp(
      tester,
      UserManagementWidget(
        selectedRole: 'Tous',
        userController: controller,
        managedAccountService: buildService(),
      ),
    );
    await tester.pumpAndSettle();

    final actionMenu = find.byType(PopupMenuButton<int>);
    await tester.ensureVisible(actionMenu);
    await tester.tap(actionMenu);
    await tester.pumpAndSettle();

    expect(find.textContaining('Changer le'), findsOneWidget);
    expect(find.text('Renvoyer l’invitation'), findsOneWidget);
  }

  testWidgets('change role dialog proposes the five admin provisioned roles', (
    tester,
  ) async {
    final controller = TestUserController(
      users: [
        buildTestUser(
          uid: 'user-1',
          nom: 'User One',
          email: 'user1@example.com',
          role: 'joueur',
          createdByAdmin: true,
        ),
      ],
    );

    await pumpAdminTestApp(
      tester,
      UserManagementWidget(
        selectedRole: 'Tous',
        userController: controller,
        managedAccountService: buildService(),
      ),
    );
    await tester.pumpAndSettle();

    final actionMenu = find.byType(PopupMenuButton<int>);
    await tester.ensureVisible(actionMenu);
    await tester.tap(actionMenu);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Changer le'));
    await tester.pumpAndSettle();

    // Deux menus déroulants de rôle coexistent désormais : le filtre de la
    // barre d'outils et celui de la boîte de dialogue. Le second est le
    // dernier monté.
    final roleDropdown = find.byType(DropdownButtonFormField<String>).last;
    await tester.ensureVisible(roleDropdown);
    await tester.tap(roleDropdown);
    await tester.pumpAndSettle();

    for (final role in const ['joueur', 'fan', 'club', 'recruteur', 'agent']) {
      expect(find.text(role), findsWidgets);
    }
  });

  testWidgets(
    'createdByAdmin joueur users receive admin role and invite actions',
    (tester) async {
      await expectAdminActionsForRole(tester, 'joueur');
    },
  );

  testWidgets(
    'createdByAdmin fan users receive admin role and invite actions',
    (tester) async {
      await expectAdminActionsForRole(tester, 'fan');
    },
  );

  testWidgets('profile verification action calls managed profile backend', (
    tester,
  ) async {
    final recordedCalls = <Map<String, dynamic>>[];
    final service = ManagedAccountService(
      callableExecutor: (callableName, payload) async {
        recordedCalls.add({'callableName': callableName, 'payload': payload});
        return <String, dynamic>{'success': true};
      },
    );
    final controller = TestUserController(
      users: [
        buildTestUser(
          uid: 'player-1',
          nom: 'Player One',
          email: 'player@example.com',
          role: 'joueur',
          createdByAdmin: true,
          position: 'Milieu',
          team: 'Academy A',
        ),
      ],
    );

    await pumpAdminTestApp(
      tester,
      UserManagementWidget(
        selectedRole: 'Tous',
        userController: controller,
        managedAccountService: service,
      ),
    );
    await tester.pumpAndSettle();

    final certify = find.byTooltip('Certifier le profil');
    await tester.ensureVisible(certify);
    await tester.tap(certify);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).last,
      'Identité et dossier profil contrôlés',
    );
    await tester.tap(find.text('Certifier').last);
    await tester.pumpAndSettle();

    expect(recordedCalls, hasLength(1));
    expect(recordedCalls.single['callableName'], 'updateManagedAccountProfile');
    expect(recordedCalls.single['payload'], {
      'uid': 'player-1',
      'patch': {
        'profileVerified': true,
        'profileVerificationStatus': 'verified',
        'profileVerificationNote': 'Identité et dossier profil contrôlés',
      },
    });
  });

  testWidgets('pending profile verification is surfaced for admin review', (
    tester,
  ) async {
    String? reviewed;
    final controller = TestUserController(
      users: [
        buildTestUser(
          uid: 'player-pending',
          nom: 'Player Pending',
          email: 'pending@example.com',
          role: 'joueur',
          createdByAdmin: false,
          position: 'Milieu',
          team: 'Academy A',
          profileVerificationStatus: 'pending',
          profileVerificationInvalidatedAt: DateTime.utc(2026, 6, 5),
        ),
      ],
    );

    await pumpAdminTestApp(
      tester,
      UserManagementWidget(
        selectedRole: 'Tous',
        userController: controller,
        managedAccountService: ManagedAccountService(
          callableExecutor: (name, payload) async {
            expect(name, 'updateManagedAccountProfile');
            expect(payload['patch']['profileVerificationStatus'], 'verified');
            reviewed = payload['uid'] as String;
            return {'success': true};
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Le statut "à revalider" de la ligne et le libellé de la tuile de
    // statistiques partagent maintenant la même casse (voir
    // AdminAccountStatusChips) : un seul statut par compte plutôt que deux
    // graphies différentes de la même information.
    expect(find.text('À revalider'), findsWidgets);

    // L'action de réexamen est posée sur la ligne, pas enfouie dans un
    // menu : son libellé est celui de son infobulle.
    final button = find.widgetWithText(TextButton, 'Revalider le profil');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revalider'));
    await tester.pumpAndSettle();
    expect(reviewed, 'player-pending');
  });
  testWidgets(
    'la certification d’un joueur inscrit par son club peut être retirée',
    (tester) async {
      String? uid;
      final controller = TestUserController(
        users: [
          buildTestUser(
            uid: 'club-player',
            nom: 'Joueur',
            email: 'player@example.invalid',
            role: 'joueur',
            profileVerified: true,
          ),
        ],
      );
      await pumpAdminTestApp(
        tester,
        UserManagementWidget(
          selectedRole: 'Tous',
          userController: controller,
          managedAccountService: ManagedAccountService(
            callableExecutor: (name, payload) async {
              expect(name, 'updateManagedAccountProfile');
              expect(payload['patch']['profileVerified'], false);
              uid = payload['uid'] as String;
              return {'success': true};
            },
          ),
        ),
      );
      final action = find.byTooltip('Retirer la certification');
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retirer'));
      await tester.pumpAndSettle();
      expect(uid, 'club-player');
    },
  );
}
