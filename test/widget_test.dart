import 'package:flutter_test/flutter_test.dart';
import 'package:show_talent/models/user.dart';
import 'package:show_talent/utils/account_role_policy.dart';

void main() {
  test('public fan origin is explicit and does not grant a change of role', () {
    final data = <String, dynamic>{
      'uid': 'supporter',
      'role': 'fan',
      'estActif': true,
      'emailVerified': true,
    };
    expect(AppUser.fromMap(data).isPublicFanSignup, isFalse);
    data['registrationSource'] = 'public_fan';
    final fan = AppUser.fromMap(data);
    expect(fan.isPublicFanSignup, isTrue);
    expect(AppUser.fromMap(fan.toMap()).isPublicFanSignup, isTrue);
    expect(fan.toEmbeddedMap().containsKey('registrationSource'), isFalse);
    expect(fan.canManageLogin, isTrue);
    expect(fan.canChangeBusinessRole, isFalse);
    expect(AppUser.fromEmbeddedMap(data).isPublicFanSignup, isFalse);
    expect(
      AppUser.fromMap({...data, 'role': 'club'}).isPublicFanSignup,
      isFalse,
    );
  });

  test('only fan is eligible for the gated signup flow', () {
    expect(publicSelfSignupRoles, ['fan']);
    expect(isPublicSelfSignupRole('joueur'), isFalse);
    expect(isPublicSelfSignupRole('fan'), isTrue);
    expect(isPublicSelfSignupRole('admin'), isFalse);
  });

  test('admin provisioned roles cover all business accounts', () {
    expect(
      adminProvisionedRoles,
      equals(const ['joueur', 'fan', 'club', 'recruteur', 'agent']),
    );
    expect(isAdminProvisionedRole('joueur'), isTrue);
    expect(isAdminProvisionedRole('fan'), isTrue);
  });

  test('managed account roles stay limited to publisher roles', () {
    expect(managedAccountRoles, equals(const ['club', 'recruteur', 'agent']));
    expect(isManagedAccountRole('joueur'), isFalse);
    expect(isManagedAccountRole('fan'), isFalse);
  });

  test('extractGrantedAdminClaims keeps only enabled admin claims', () {
    final claims = <String, dynamic>{
      'admin': true,
      'platformAdmin': false,
      'superAdmin': true,
      'other': true,
    };

    expect(extractGrantedAdminClaims(claims), equals(['admin', 'superAdmin']));
  });
}
