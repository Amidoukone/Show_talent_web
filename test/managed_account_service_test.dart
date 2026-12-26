import 'package:flutter_test/flutter_test.dart';
import 'package:show_talent/services/managed_account_service.dart';

void main() {
  test(
    'account changes require a positive confirmation for the right account',
    () async {
      for (final response in <Map<String, dynamic>>[
        {},
        {'success': false},
        {'success': 'true'},
        {'success': true, 'data': 'malformed'},
        {
          'success': true,
          'data': {'uid': 'another'},
        },
      ]) {
        final service = ManagedAccountService(
          callableExecutor: (_, _) async => response,
        );
        await expectLater(
          service.enableManagedAccountAuth(uid: 'target'),
          throwsException,
        );
        await expectLater(
          service.verifyManagedAccountProfile(uid: 'target'),
          throwsException,
        );
        await expectLater(
          service.withdrawManagedMinorConsent(uid: 'target'),
          throwsException,
        );
      }
    },
  );

  test(
    'an incomplete or mismatched invitation cannot be presented as sent',
    () async {
      const identity = {'uid': 'a', 'email': 'fan@example.com', 'role': 'fan'};
      for (final response in <Map<String, dynamic>>[
        {'success': true},
        {'success': false, ...identity},
        {
          'success': true,
          'data': {...identity, 'role': 'club'},
        },
        {
          'success': true,
          'data': {...identity, 'email': 'other@example.com'},
        },
      ]) {
        final service = ManagedAccountService(
          callableExecutor: (_, _) async => response,
        );
        await expectLater(
          service.provisionManagedAccount(
            email: 'fan@example.com',
            nom: 'Fan',
            role: 'fan',
          ),
          throwsException,
        );
      }
      final service = ManagedAccountService(
        callableExecutor: (_, _) async => {'success': true, 'data': identity},
      );
      await expectLater(
        service.resendManagedAccountInvite(uid: 'b'),
        throwsException,
      );
      expect((await service.resendManagedAccountInvite(uid: 'a')).uid, 'a');
    },
  );

  test(
    'deletion preserves the server finalization status and message',
    () async {
      for (final authDeleted in [true, false]) {
        final service = ManagedAccountService(
          callableExecutor: (name, payload) async {
            expect(name, 'deleteManagedAccount');
            expect(payload, {'uid': 'pending-user'});
            return {
              'success': true,
              'code': authDeleted
                  ? 'managed_account_deleted'
                  : 'managed_account_deleted_auth_pending',
              'message': authDeleted
                  ? 'Compte supprime.'
                  : 'Finalisation du compte en cours.',
              'data': {'authDeleted': authDeleted},
            };
          },
        );
        final result = await service.deleteManagedAccount(uid: 'pending-user');
        expect(result.success, isTrue);
        expect(result.data?['authDeleted'], authDeleted);
        expect(
          result.message,
          authDeleted ? 'Compte supprime.' : 'Finalisation du compte en cours.',
        );
      }
    },
  );
  test('provisionManagedAccount accepts joueur and fan', () async {
    final recordedCalls = <Map<String, dynamic>>[];
    final service = ManagedAccountService(
      callableExecutor: (callableName, payload) async {
        recordedCalls.add({'callableName': callableName, 'payload': payload});
        return <String, dynamic>{
          'uid': 'test-uid',
          'email': payload['email'],
          'role': payload['role'],
          'existingUser': false,
        };
      },
    );

    final joueurResult = await service.provisionManagedAccount(
      email: 'joueur@example.com',
      nom: 'Joueur Test',
      role: 'joueur',
      birthDate: DateTime(2000, 4, 15),
    );
    final fanResult = await service.provisionManagedAccount(
      email: 'fan@example.com',
      nom: 'Fan Test',
      role: 'fan',
    );

    expect(joueurResult.role, 'joueur');
    expect(fanResult.role, 'fan');
    expect(recordedCalls, hasLength(2));
    expect(recordedCalls[0]['callableName'], 'provisionManagedAccount');
    expect(recordedCalls[0]['payload']['role'], 'joueur');
    expect(
      recordedCalls[0]['payload']['birthDate'],
      '2000-04-15T00:00:00.000Z',
    );
    expect(recordedCalls[1]['payload']['role'], 'fan');
  });

  test(
    'minor provisioning carries the admin-recorded guardian agreement',
    () async {
      final recordedCalls = <Map<String, dynamic>>[];
      final service = ManagedAccountService(
        callableExecutor: (callableName, payload) async {
          recordedCalls.add({'callableName': callableName, 'payload': payload});
          return <String, dynamic>{
            'uid': 'minor-1',
            'email': payload['email'],
            'role': payload['role'],
            'existingUser': false,
          };
        },
      );

      await service.provisionManagedAccount(
        email: 'minor@example.com',
        nom: 'Joueur Mineur',
        role: 'joueur',
        birthDate: DateTime(2012, 4, 15),
        guardianConsent: const {
          'guardianName': 'Parent Test',
          'relationship': 'parent',
          'method': 'oral_confirmation',
          'evidenceReference': '',
          'mediaAllowed': false,
          'confirmed': true,
        },
      );

      expect(
        recordedCalls.single['payload']['guardianConsent']['confirmed'],
        true,
      );
      expect(
        recordedCalls.single['payload']['birthDate'],
        '2012-04-15T00:00:00.000Z',
      );
    },
  );

  test(
    'minor account can be provisioned while guardian agreement is pending',
    () async {
      final calls = <Map<String, dynamic>>[];
      final service = ManagedAccountService(
        callableExecutor: (callableName, payload) async {
          calls.add({'callableName': callableName, 'payload': payload});
          return {
            'success': true,
            'data': {
              'uid': 'pending-minor',
              'email': payload['email'],
              'role': payload['role'],
              'inviteEmailSent': false,
              'inviteEmailReason': 'guardian_consent_pending',
            },
          };
        },
      );

      final result = await service.provisionManagedAccount(
        email: 'pending-minor@example.com',
        nom: 'Joueur en attente',
        role: 'joueur',
        birthDate: DateTime(2012, 4, 15),
      );

      expect(calls.single['payload']['guardianConsent'], isNull);
      expect(result.hasPasswordSetupLink, isFalse);
      expect(result.inviteEmailStatusMessage, contains('accord parental'));
    },
  );

  test('profile verification actions use managed profile callable', () async {
    final recordedCalls = <Map<String, dynamic>>[];
    final service = ManagedAccountService(
      callableExecutor: (callableName, payload) async {
        recordedCalls.add({'callableName': callableName, 'payload': payload});
        return <String, dynamic>{'success': true};
      },
    );

    await service.verifyManagedAccountProfile(
      uid: 'player-1',
      note: 'Identité et dossier scout contrôlés',
    );
    await service.unverifyManagedAccountProfile(uid: 'player-1');

    expect(recordedCalls, hasLength(2));
    expect(recordedCalls.first['callableName'], 'updateManagedAccountProfile');
    expect(recordedCalls.first['payload'], {
      'uid': 'player-1',
      'patch': {
        'profileVerified': true,
        'profileVerificationStatus': 'verified',
        'profileVerificationNote': 'Identité et dossier scout contrôlés',
      },
    });
    expect(recordedCalls.last['payload'], {
      'uid': 'player-1',
      'patch': {
        'profileVerified': false,
        'profileVerificationStatus': 'unverified',
      },
    });
  });
}
