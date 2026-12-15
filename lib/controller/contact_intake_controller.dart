import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../config/app_environment.dart';
import '../models/admin_action_response.dart';
import '../models/contact_intake.dart';
import '../services/admin_content_service.dart';
import 'paged_firestore_merge.dart';

class ContactIntakeController extends GetxController {
  ContactIntakeController({
    FirebaseFirestore? firestore,
    AdminContentService? adminContentService,
  }) : _visualQaMode = AppEnvironmentConfig.visualQaMode,
       _firestore = AppEnvironmentConfig.visualQaMode
           ? null
           : firestore ?? FirebaseFirestore.instance,
       _adminContentService = AppEnvironmentConfig.visualQaMode
           ? AdminContentService.visualQa()
           : adminContentService ?? AdminContentService();

  final FirebaseFirestore? _firestore;
  final AdminContentService _adminContentService;
  final bool _visualQaMode;

  static const List<String> followUpStatuses = AgencyFollowUpStatus.values;

  // Voir OffreController pour le détail du choix (plafond + "charger plus",
  // tri par createdAt). Vérifié comme pour les offres/événements :
  // createdAt est posé sans condition aux deux seuls points de création
  // d'une prise de contact (chat_repository.dart), collection introduite en
  // un seul commit qui l'a toujours eu — aucune fenêtre historique sans ce
  // champ.
  static const int _initialLoadLimit = 500;
  static const int _loadMoreIncrement = 500;

  final _paged =
      PagedFirestoreMerge<
        ContactIntake,
        DocumentSnapshot<Map<String, dynamic>>
      >(
        idOf: (intake) => intake.id,
        compare: (a, b) {
          final order = (b.createdAt?.millisecondsSinceEpoch ?? 0).compareTo(
            a.createdAt?.millisecondsSinceEpoch ?? 0,
          );
          return order == 0 ? b.id.compareTo(a.id) : order;
        },
      );
  int _session = 0;
  int? _loadingGeneration;
  String? _uid;
  bool _active(int session) =>
      session == _session &&
      _uid != null &&
      FirebaseAuth.instance.currentUser?.uid == _uid;

  final RxList<ContactIntake> contactIntakes = <ContactIntake>[].obs;
  final RxBool isLoading = true.obs;
  final RxString lastError = ''.obs;
  final RxInt unreadableCount = 0.obs;
  int _unreadableExtra = 0;
  final RxBool hasMore = false.obs;

  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
  _contactIntakesSubscription;

  @override
  void onInit() {
    super.onInit();
    if (_visualQaMode) {
      contactIntakes.clear();
      lastError.value = '';
      isLoading.value = false;
      return;
    }

    _authSubscription = FirebaseAuth.instance.authStateChanges().listen(
      _handleAuthStateChanged,
    );
    _handleAuthStateChanged(FirebaseAuth.instance.currentUser);
  }

  @override
  void onClose() {
    _session++;
    _authSubscription?.cancel();
    _contactIntakesSubscription?.cancel();
    super.onClose();
  }

  void _listenContactIntakes() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      unawaited(_stopContactIntakesStream(clearData: true));
      return;
    }
    if (_uid != uid) contactIntakes.clear();
    _uid = uid;
    final session = ++_session;
    isLoading.value = true;
    _contactIntakesSubscription?.cancel();
    _paged.reset();
    _unreadableExtra = 0;
    unreadableCount.value = 0;
    hasMore.value = false;

    _contactIntakesSubscription = _firestore!
        .collection('contact_intakes')
        .orderBy('createdAt', descending: true)
        .limit(_initialLoadLimit)
        .snapshots()
        .listen(
          (snapshot) {
            if (!_active(session)) return;
            final parsed = <ContactIntake>[];

            for (final doc in snapshot.docs) {
              try {
                parsed.add(ContactIntake.fromDoc(doc));
              } catch (error) {
                debugPrint(
                  'Prise de contact ignorée (parsing) : ${doc.id} -> $error',
                );
              }
            }

            final last = snapshot.docs.lastOrNull;
            contactIntakes.assignAll(
              _paged.applyFirstPage(
                parsed,
                last,
                boundary: last == null
                    ? null
                    : (last.id, last.data()['createdAt']),
              ),
            );
            if (!_paged.hasExtraPage) {
              _unreadableExtra = 0;
              hasMore.value = snapshot.docs.length >= _initialLoadLimit;
            }
            unreadableCount.value =
                _unreadableExtra + snapshot.docs.length - parsed.length;
            lastError.value = '';
            isLoading.value = false;
          },
          onError: (Object error) {
            if (!_active(session)) return;
            _paged.reset();
            _unreadableExtra = 0;
            unreadableCount.value = 0;
            hasMore.value = false;
            debugPrint('Flux Firestore contact_intakes indisponible : $error');
            contactIntakes.clear();
            lastError.value =
                'Impossible de charger les mises en relation. Vérifiez votre connexion puis réessayez.';
            isLoading.value = false;
          },
        );
  }

  /// Voir OffreController.loadMoreOffres.
  Future<void> loadMoreContactIntakes() async {
    final generation = _paged.generation;
    final session = _session;
    if (!hasMore.value ||
        _loadingGeneration == generation ||
        !_active(session)) {
      return;
    }
    final cursor = _paged.cursor;
    if (cursor == null) return;

    _loadingGeneration = generation;
    try {
      final snapshot = await _firestore!
          .collection('contact_intakes')
          .orderBy('createdAt', descending: true)
          .startAfterDocument(cursor)
          .limit(_loadMoreIncrement)
          .get();
      if (!_active(session) || generation != _paged.generation) return;

      final parsed = <ContactIntake>[];
      for (final doc in snapshot.docs) {
        try {
          parsed.add(ContactIntake.fromDoc(doc));
        } catch (error) {
          debugPrint(
            'Prise de contact ignorée (parsing) : ${doc.id} -> $error',
          );
        }
      }

      contactIntakes.assignAll(
        _paged.appendPage(parsed, snapshot.docs.lastOrNull),
      );
      final unreadable = snapshot.docs.length - parsed.length;
      _unreadableExtra += unreadable;
      unreadableCount.value += unreadable;
      hasMore.value = snapshot.docs.length >= _loadMoreIncrement;
      lastError.value = '';
    } catch (error) {
      if (!_active(session) || generation != _paged.generation) return;
      debugPrint(
        'Chargement supplémentaire des mises en relation impossible : $error',
      );
      lastError.value =
          'Impossible de charger plus de mises en relation. Vérifiez votre connexion puis réessayez.';
    } finally {
      if (_loadingGeneration == generation) _loadingGeneration = null;
    }
  }

  Future<void> _handleAuthStateChanged(User? user) async {
    if (user == null) {
      await _stopContactIntakesStream(clearData: true);
      return;
    }

    _listenContactIntakes();
  }

  Future<void> _stopContactIntakesStream({bool clearData = false}) async {
    _session++;
    _uid = null;
    _paged.reset();
    _unreadableExtra = 0;
    unreadableCount.value = 0;
    final previous = _contactIntakesSubscription;
    _contactIntakesSubscription = null;

    if (clearData) {
      contactIntakes.clear();
      lastError.value = '';
      isLoading.value = false;
      hasMore.value = false;
    }
    await previous?.cancel();
  }

  Future<void> refreshContactIntakes() async {
    if (FirebaseAuth.instance.currentUser == null) {
      await _stopContactIntakesStream(clearData: true);
      return;
    }

    _listenContactIntakes();
  }

  Future<AdminActionResponse> setAgencyFollowUpStatus({
    required String contactIntakeId,
    required String status,
    String note = '',
  }) async {
    final normalized = AgencyFollowUpStatus.normalize(status);
    if (!followUpStatuses.contains(normalized)) {
      return AdminActionResponse.failure(
        code: 'invalid_status',
        message: 'Statut de suivi agence invalide.',
      );
    }

    final session = _session;
    final response = await _adminContentService.setContactIntakeFollowUp(
      contactIntakeId: contactIntakeId,
      status: normalized,
      note: note,
    );

    if (response.success && _active(session)) {
      final index = contactIntakes.indexWhere(
        (intake) => intake.id == contactIntakeId,
      );
      if (index != -1) {
        final current = contactIntakes[index];
        final data = response.data ?? const <String, dynamic>{};
        final nextNote = data.containsKey('note')
            ? data['note']
            : current.agencyFollowUpNote;
        final updated = ContactIntake.fromMap(<String, dynamic>{
          'id': current.id,
          'requesterUid': current.requesterUid,
          'targetUid': current.targetUid,
          'requesterRole': current.requesterRole,
          'targetRole': current.targetRole,
          'contextType': current.contextType,
          'contactReason': current.contactReason,
          'introMessage': current.introMessage,
          'status': current.status,
          'agencyFollowUpStatus': data['status']?.toString() ?? normalized,
          'agencyFollowUpNote': nextNote,
          'agencyLastUpdatedByUid':
              data['updatedBy']?.toString() ?? current.agencyLastUpdatedByUid,
          'agencyLastUpdatedAt': DateTime.now(),
          'conversationId': current.conversationId,
          'contextId': current.contextId,
          'contextTitle': current.contextTitle,
          'requesterSnapshot': current.requesterSnapshot,
          'targetSnapshot': current.targetSnapshot,
          'latestParticipantFeedbackStatus':
              current.latestParticipantFeedbackStatus,
          'latestParticipantFeedbackNote':
              current.latestParticipantFeedbackNote,
          'latestParticipantFeedbackByUid':
              current.latestParticipantFeedbackByUid,
          'latestParticipantFeedbackByRole':
              current.latestParticipantFeedbackByRole,
          'latestParticipantFeedbackAt': current.latestParticipantFeedbackAt,
          'suggestedAgencyFollowUpStatus':
              current.suggestedAgencyFollowUpStatus,
          'createdAt': current.createdAt,
          'updatedAt': DateTime.now(),
        }, fallbackId: current.id);
        contactIntakes.assignAll(_paged.replace(updated));
      }
    }

    return response;
  }

  Future<AdminActionResponse> deleteContactIntake({
    required ContactIntake intake,
  }) async {
    final session = _session;
    final response = await _adminContentService.deleteContactIntake(
      contactIntakeId: intake.id,
      conversationId: intake.conversationId,
    );

    if (response.success && _active(session)) {
      contactIntakes.assignAll(_paged.removeWhere((id) => id == intake.id));
    }

    return response;
  }

  Future<AdminActionResponse> deleteContactIntakeConversation({
    required ContactIntake intake,
  }) async {
    final session = _session;
    final response = await _adminContentService.deleteContactIntakeConversation(
      contactIntakeId: intake.id,
      conversationId: intake.conversationId,
    );

    if (response.success && _active(session)) {
      final index = contactIntakes.indexWhere(
        (current) => current.id == intake.id,
      );
      if (index != -1) {
        final current = contactIntakes[index];
        final updated = ContactIntake.fromMap(<String, dynamic>{
          'id': current.id,
          'requesterUid': current.requesterUid,
          'targetUid': current.targetUid,
          'requesterRole': current.requesterRole,
          'targetRole': current.targetRole,
          'contextType': current.contextType,
          'contactReason': current.contactReason,
          'introMessage': current.introMessage,
          'status': current.status,
          'agencyFollowUpStatus': current.agencyFollowUpStatus,
          'agencyFollowUpNote': current.agencyFollowUpNote,
          'agencyLastUpdatedByUid': current.agencyLastUpdatedByUid,
          'agencyLastUpdatedAt': current.agencyLastUpdatedAt,
          'conversationId': null,
          'contextId': current.contextId,
          'contextTitle': current.contextTitle,
          'requesterSnapshot': current.requesterSnapshot,
          'targetSnapshot': current.targetSnapshot,
          'latestParticipantFeedbackStatus':
              current.latestParticipantFeedbackStatus,
          'latestParticipantFeedbackNote':
              current.latestParticipantFeedbackNote,
          'latestParticipantFeedbackByUid':
              current.latestParticipantFeedbackByUid,
          'latestParticipantFeedbackByRole':
              current.latestParticipantFeedbackByRole,
          'latestParticipantFeedbackAt': current.latestParticipantFeedbackAt,
          'suggestedAgencyFollowUpStatus':
              current.suggestedAgencyFollowUpStatus,
          'createdAt': current.createdAt,
          'updatedAt': DateTime.now(),
        }, fallbackId: current.id);
        contactIntakes.assignAll(_paged.replace(updated));
      }
    }

    return response;
  }
}
