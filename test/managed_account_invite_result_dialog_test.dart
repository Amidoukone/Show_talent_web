// Le repli responsive de la carte de message copiable.
//
// Le bug reel : `_MessageCard` posait un bouton de copie a libelle long
// (« Copier version WhatsApp ») a cote d'une colonne `Expanded`, dans une
// `Row` sans aucun repli. Sur une largeur etroite (telephone), le bouton
// prenait sa largeur naturelle en premier et l'`Expanded` ne recevait presque
// rien -- le titre retombait alors caractere par caractere. Ces tests
// verifient le comportement, pas seulement l'absence d'exception : ce bug ne
// levait jamais, il rendait juste un texte illisible.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:show_talent/models/managed_account_provision_result.dart';
import 'package:show_talent/widgets/managed_account_invite_result_dialog.dart';

const _result = ManagedAccountProvisionResult(
  uid: 'player-1',
  email: 'joueur@exemple.test',
  role: 'joueur',
  existingUser: false,
  passwordSetupLink:
      'https://adfoot.app/__/auth/action?mode=resetPassword&oobCode=abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ',
  emailVerificationLink:
      'https://adfoot.app/__/auth/action?mode=verifyEmail&oobCode=zyxwvutsrqponmlkjihgfedcba9876543210ZYXWVUTSRQPONMLKJIHGFEDCBA',
);

Future<void> _pumpAt(WidgetTester tester, double width) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: const SingleChildScrollView(
              child: ManagedAccountInviteSummary(result: _result),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('carte de message copiable', () {
    testWidgets(
      'sur une largeur etroite, le titre garde une largeur lisible',
      (tester) async {
        await _pumpAt(tester, 340);

        expect(tester.takeException(), isNull);

        // Avant le repli, l'Expanded affame par le bouton ne laissait que
        // quelques pixels au titre, qui retombait caractere par caractere.
        final titleSize = tester.getSize(
          find.text('Version WhatsApp').first,
        );
        expect(
          titleSize.width,
          greaterThan(80),
          reason:
              'un titre retombe caractere par caractere quand sa colonne '
              'est affamee par un bouton voisin de largeur fixe',
        );
      },
    );

    testWidgets(
      'sur une largeur etroite, le bouton de copie passe sous le texte',
      (tester) async {
        await _pumpAt(tester, 340);

        final descriptionBottom = tester
            .getBottomLeft(
              find
                  .textContaining('Format court, adapté à WhatsApp')
                  .first,
            )
            .dy;
        final buttonTop = tester
            .getTopLeft(find.widgetWithText(OutlinedButton, 'Copier version WhatsApp'))
            .dy;

        expect(
          buttonTop,
          greaterThanOrEqualTo(descriptionBottom),
          reason: 'empile le bouton sous le texte plutot que de le pousser '
              'a cote dans une Row trop etroite',
        );
      },
    );

    testWidgets(
      'sur une largeur large, le bouton de copie reste a cote du texte',
      (tester) async {
        await _pumpAt(tester, 640);

        final titleTop = tester.getTopLeft(find.text('Version WhatsApp').first).dy;
        final buttonTop = tester
            .getTopLeft(find.widgetWithText(OutlinedButton, 'Copier version WhatsApp'))
            .dy;

        expect(
          (buttonTop - titleTop).abs(),
          lessThan(8),
          reason: 'assez de place pour garder le bouton sur la meme ligne '
              'que le titre',
        );
      },
    );
  });
}
