import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:show_talent/controller/auth_controller.dart';
import 'package:show_talent/controller/user_controller.dart';
import 'package:show_talent/models/user.dart';

class _Auth extends Mock implements FirebaseAuth {}

class _Operator extends Mock implements User {}

class _Registry extends Mock implements UserController {}

void main() {
  test(
    'Le portail distingue un changement de compte et une déconnexion',
    () async {
      final auth = _Auth();
      final first = _Operator();
      final second = _Operator();
      when(() => first.uid).thenReturn('first');
      when(() => second.uid).thenReturn('second');
      when(() => auth.authStateChanges()).thenAnswer(
        (_) => Stream<User?>.fromIterable([first, first, second, null]),
      );
      final controller = AuthController(
        firebaseAuth: auth,
        userController: _Registry(),
      );
      expect(await controller.sessionUids.toList(), ['first', 'second', null]);
    },
  );
  test(
    'Le profil opérateur exige le rôle dédié et un accès personnel actif',
    () {
      const operator = {'uid': 'admin', 'role': 'admin'};
      expect(AppUser.fromMap(operator).hasActiveOperatorProfile, isTrue);
      for (final changes in [
        {'role': 'fan'},
        {'isManagedProfile': true},
        {'estActif': false},
        {'authDisabled': true},
        {'managedPlayerArchived': true},
        {'accountErasurePending': true},
      ]) {
        final user = AppUser.fromMap({...operator, ...changes});
        expect(user.hasActiveOperatorProfile, isFalse);
        expect(AppUser.fromMap(user.toMap()).hasActiveOperatorProfile, isFalse);
      }
    },
  );
  test(
    'La suspension et la gestion par un club restent internes au dossier',
    () {
      final user = AppUser.fromMap({
        'uid': 'club',
        'role': 'club',
        'estActif': true,
        'isManagedProfile': true,
        'accountErasurePending': true,
      });
      expect(user.canPublishOpportunities, isFalse);
      expect(user.toEmbeddedMap(), isNot(contains('accountErasurePending')));
      expect(AppUser.fromMap(user.toMap()).canManageLogin, isFalse);
    },
  );
}
