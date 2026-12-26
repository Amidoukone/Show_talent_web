import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:show_talent/models/user.dart';
import 'package:show_talent/services/admin_document_service.dart';
import 'package:show_talent/theme/admin_theme.dart';
import 'package:show_talent/utils/admin_picked_file.dart';
import 'package:show_talent/widgets/admin_document_panel.dart';
import 'package:show_talent/widgets/club_enrollment_dialog.dart';
import 'package:show_talent/widgets/managed_profile_edit_dialog.dart';

const _document = AdminStoredDocument(
  objectPath: 'folder/doc.pdf',
  name: 'doc.pdf',
);
final _file = AdminPickedFile(name: 'Accord signé.pdf', bytes: Uint8List(2048));

class _Storage extends AdminDocumentService {
  _Storage() : super.visualQa();

  final result = Completer<AdminUploadResult>();
  final opening = Completer<AdminDocumentLink>();
  ValueChanged<double>? report;
  int uploads = 0;
  bool failRefresh = false;
  List<AdminStoredDocument> files = [];

  Future<List<AdminStoredDocument>> _load() async {
    if (failRefresh) throw StateError('offline');
    return files;
  }

  @override
  Future<List<AdminStoredDocument>> listClubAgreements(String clubUid) =>
      _load();

  @override
  Future<List<AdminStoredDocument>> listGuardianConsentEvidence(String uid) =>
      _load();

  @override
  Future<AdminDocumentLink> resolvePath(String path) => opening.future;

  @override
  Future<AdminUploadResult> uploadClubAgreement({
    required String clubUid,
    required String agreementRef,
    required AdminPickedFile file,
    ValueChanged<double>? onProgress,
  }) {
    expect(clubUid, 'club');
    expect(agreementRef, 'REF-01');
    uploads++;
    report = onProgress;
    return result.future;
  }

  @override
  Future<AdminUploadResult> uploadGuardianConsentEvidence({
    required String uid,
    required AdminPickedFile file,
    ValueChanged<double>? onProgress,
  }) {
    expect(uid, 'joueur');
    uploads++;
    report = onProgress;
    return result.future;
  }
}

Future<AdminPickedFile?> _pick({
  required String accept,
  void Function(String)? onRead,
}) async {
  onRead?.call(_file.name);
  return _file;
}

Future<void> _show(
  WidgetTester tester,
  _Storage storage, {
  required bool club,
  AdminDocumentPicker picker = _pick,
  double width = 960,
  double scale = 1,
  double height = 900,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final role = club ? 'club' : 'joueur';
  final user = AppUser.fromMap({
    'uid': role,
    'role': role,
    'nom': club ? 'Académie de Bamako' : 'Moussa Keïta',
    'email': 'contact@example.test',
    if (club)
      'clubEnrollment': {
        'agreementRef': 'REF-01',
        'validUntil': DateTime.now().add(const Duration(days: 30)),
      },
    if (!club) 'birthDate': DateTime.utc(DateTime.now().year - 15),
    'dateInscription': DateTime(2026),
    'dernierLogin': DateTime(2026),
  });
  await tester.pumpWidget(
    MaterialApp(
      theme: AdminTheme.buildTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => club
                  ? ClubEnrollmentDialog(
                      user: user,
                      documentService: storage,
                      picker: picker,
                    )
                  : ManagedProfileEditDialog(
                      user: user,
                      documentService: storage,
                      picker: picker,
                    ),
            ),
            child: const Text('Dossier'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Dossier'));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await tester.pump();
  await tester.pump();
}

void main() {
  for (final club in [true, false]) {
    final action = club ? 'Déposer l’accord signé' : 'Déposer un justificatif';
    testWidgets('$action affiche la progression et attend la confirmation', (
      tester,
    ) async {
      final storage = _Storage();
      await _show(tester, storage, club: club);
      await _tap(tester, action);
      expect(storage.uploads, 1);
      expect(find.text(_file.name), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.text(action), findsNothing);
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Annuler'))
            .onPressed,
        isNull,
      );
      final submit = club
          ? find.byType(FilledButton)
          : find.byType(ElevatedButton);
      expect(tester.widget<ButtonStyleButton>(submit).onPressed, isNull);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(AdminDocumentPanel), findsOneWidget);
      storage.report!(0.45);
      await tester.pump();
      expect(find.textContaining('45 %'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        0.45,
      );
      storage.report!(1);
      await tester.pump();
      expect(find.text('Confirmation du dépôt…'), findsOneWidget);
      expect(find.textContaining('déposé ·'), findsNothing);
      storage.failRefresh = club;
      storage.files = [_document];
      storage.result.complete(
        const AdminUploadResult.stored(document: _document, message: 'ok'),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('déposé · Accord signé.pdf'), findsOneWidget);
      expect(find.text(_document.name), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(tester.widget<ButtonStyleButton>(submit).onPressed, isNotNull);
      if (club) {
        expect(
          find.textContaining('Impossible de lire les accords'),
          findsOneWidget,
        );
      }
      await _tap(tester, 'Annuler');
      await tester.pumpAndSettle();
      expect(find.byType(AdminDocumentPanel), findsNothing);
    });

    testWidgets('$action reste lisible en largeur réduite avec zoom', (
      tester,
    ) async {
      final storage = _Storage()
        ..files = [
          AdminStoredDocument(
            objectPath: 'test',
            name: '${'document-' * 8}signé.pdf',
            sizeBytes: 30000,
          ),
        ];
      await _show(
        tester,
        storage,
        club: club,
        width: 360,
        height: 720,
        scale: 1.3,
      );
      expect(tester.takeException(), isNull);
      await _tap(tester, action);
      storage.report!(0.5);
      await tester.pump();
      expect(tester.takeException(), isNull);
      storage.result.complete(
        const AdminUploadResult.failure(message: 'Format non accepté.'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Format non accepté.'), findsOneWidget);
      expect(find.text(action), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('annulation et erreur de lecture laissent le dépôt accessible', (
    tester,
  ) async {
    final storage = _Storage();
    var picks = 0;
    await _show(
      tester,
      storage,
      club: false,
      picker: ({required accept, onRead}) async {
        if (++picks == 1) return null;
        onRead?.call('test.pdf');
        throw StateError('unreadable');
      },
    );
    await _tap(tester, 'Déposer un justificatif');
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await _tap(tester, 'Déposer un justificatif');
    await tester.pumpAndSettle();
    expect(storage.uploads, 0);
    expect(find.textContaining('Dépôt non confirmé'), findsOneWidget);
    expect(find.text('Déposer un justificatif'), findsOneWidget);
    expect(
      tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
      isNotNull,
    );
  });

  testWidgets('ouvrir une pièce ne déclenche aucun indicateur de dépôt', (
    tester,
  ) async {
    final storage = _Storage()..files = [_document];
    await _show(tester, storage, club: true);
    await _tap(tester, 'Ouvrir');
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.textContaining('Dépôt en cours'), findsNothing);
    storage.opening.complete(
      const AdminDocumentLink.failure(message: 'Lecture refusée.'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Lecture refusée.'), findsOneWidget);
    expect(find.text('Ouvrir'), findsOneWidget);
  });
}
