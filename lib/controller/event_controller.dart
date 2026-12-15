import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../config/app_environment.dart';
import '../models/admin_action_response.dart';
import '../models/event.dart';
import '../services/admin_content_service.dart';
import 'paged_firestore_merge.dart';

class EventController extends GetxController {
  EventController({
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

  static const List<String> moderationStatuses = <String>[
    'brouillon',
    'ouvert',
    'ferme',
    'archive',
  ];

  // Voir OffreController pour le détail du choix (plafond + "charger plus",
  // tri par createdAt). Vérifié comme pour les offres : createdAt est posé
  // sans condition au seul point de création d'un événement
  // (event_repository.dart, bloc "nouvel événement") et le mobile
  // l'utilise déjà lui-même comme tri de référence
  // (event_repository.dart:502,504). Ajouté le 2025-03-18 (commit
  // a484641) ; la purge totale des événements du 2026-09-28 a effacé tout
  // document antérieur à cet ajout.
  static const int _initialLoadLimit = 500;
  static const int _loadMoreIncrement = 500;

  final PagedFirestoreMerge<Event, DocumentSnapshot<Map<String, dynamic>>>
  _paged = PagedFirestoreMerge(
    idOf: (event) => event.id,
    compare: (a, b) => b.createdAt.compareTo(a.createdAt),
  );
  int? _loadingGeneration;
  final RxInt unreadableCount = 0.obs;

  final RxList<Event> events = <Event>[].obs;
  final RxBool isLoading = true.obs;
  final RxString lastError = ''.obs;
  final RxBool hasMore = false.obs;

  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _eventsSubscription;

  @override
  void onInit() {
    super.onInit();
    if (_visualQaMode) {
      events.clear();
      lastError.value = '';
      isLoading.value = false;
      return;
    }

    _authSubscription = FirebaseAuth.instance.authStateChanges().listen(
      _handleAuthStateChanged,
    );
  }

  @override
  void onClose() {
    _paged.reset();
    _authSubscription?.cancel();
    _eventsSubscription?.cancel();
    super.onClose();
  }

  void _listenEvents() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      _stopEventsStream(clearData: true);
      return;
    }

    isLoading.value = true;
    _paged.reset();
    final session = _paged.session;
    bool current() =>
        session == _paged.session &&
        FirebaseAuth.instance.currentUser?.uid == uid;
    _eventsSubscription?.cancel();
    events.clear();
    unreadableCount.value = 0;
    lastError.value = '';
    hasMore.value = false;

    _eventsSubscription = _firestore!
        .collection('events')
        .orderBy('createdAt', descending: true)
        .limit(_initialLoadLimit)
        .snapshots()
        .listen(
          (snapshot) {
            if (!current()) return;
            final docs = snapshot.docs;
            final last = docs.lastOrNull;
            final parsed = parsePageItems(docs, Event.fromDoc);
            events.assignAll(
              _paged.applyFirstPage(
                parsed,
                last,
                rawCount: docs.length,
                boundary: last == null
                    ? null
                    : (last.id, last.data()['createdAt']),
              ),
            );
            unreadableCount.value = _paged.unreadableCount;
            if (!_paged.hasExtraPage) {
              hasMore.value = docs.length >= _initialLoadLimit;
            }
            lastError.value = '';
            isLoading.value = false;
          },
          onError: (Object error) {
            if (!current()) return;
            debugPrint('Flux Firestore events indisponible : $error');
            _paged.reset(endSession: false);
            unreadableCount.value = 0;
            hasMore.value = false;
            events.clear();
            lastError.value =
                'Impossible de charger les événements. Vérifiez votre connexion puis réessayez.';
            isLoading.value = false;
          },
        );
  }

  /// Voir OffreController.loadMoreOffres.
  Future<void> loadMoreEvents() async {
    final generation = _paged.generation;
    if (!hasMore.value || _loadingGeneration == generation) return;
    final cursor = _paged.cursor;
    if (cursor == null) return;

    _loadingGeneration = generation;
    try {
      final snapshot = await _firestore!
          .collection('events')
          .orderBy('createdAt', descending: true)
          .startAfterDocument(cursor)
          .limit(_loadMoreIncrement)
          .get();

      if (generation != _paged.generation) return;
      final docs = snapshot.docs;
      final parsed = parsePageItems(docs, Event.fromDoc);
      events.assignAll(
        _paged.appendPage(parsed, docs.lastOrNull, rawCount: docs.length),
      );
      unreadableCount.value = _paged.unreadableCount;
      hasMore.value = docs.length >= _loadMoreIncrement;
      lastError.value = '';
    } catch (error) {
      if (generation != _paged.generation) return;
      debugPrint(
        'Chargement supplémentaire des événements impossible : $error',
      );
      lastError.value =
          'Impossible de charger plus d’événements. Vérifiez votre connexion puis réessayez.';
    } finally {
      if (_loadingGeneration == generation) _loadingGeneration = null;
    }
  }

  Future<void> _handleAuthStateChanged(User? user) async {
    if (user == null) {
      await _stopEventsStream(clearData: true);
      return;
    }

    _listenEvents();
  }

  Future<void> _stopEventsStream({bool clearData = false}) async {
    final subscription = _eventsSubscription;
    _eventsSubscription = null;

    if (clearData) {
      unreadableCount.value = 0;
      events.clear();
      lastError.value = '';
      isLoading.value = false;
      hasMore.value = false;
      _paged.reset();
    }
    await subscription?.cancel();
  }

  void refreshEvents() {
    if (_visualQaMode) return;
    if (FirebaseAuth.instance.currentUser == null) {
      _stopEventsStream(clearData: true);
      return;
    }

    _listenEvents();
  }

  Future<AdminActionResponse> setEventStatus({
    required String eventId,
    required String status,
  }) async {
    final normalized = Event.normalizeStatus(status);
    if (!moderationStatuses.contains(normalized)) {
      return AdminActionResponse.failure(
        code: 'invalid_status',
        message: "Statut d’événement invalide.",
      );
    }

    final session = _paged.session;
    final response = await _adminContentService.setEventStatus(
      eventId: eventId,
      status: normalized,
    );

    if (response.success && session == _paged.session) {
      final index = events.indexWhere((event) => event.id == eventId);
      if (index != -1) {
        events[index].statut = normalized;
        events.refresh();
      }
    }

    return response;
  }

  Future<AdminActionResponse> deleteEvent(String eventId) async {
    final session = _paged.session;
    final response = await _adminContentService.deleteEvent(eventId: eventId);
    if (response.success && session == _paged.session) {
      events.assignAll(_paged.removeWhere((id) => id == eventId));
    }
    return response;
  }
}
