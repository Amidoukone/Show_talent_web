import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../config/app_environment.dart';
import '../models/admin_action_response.dart';
import '../models/managed_player_declaration.dart';
import '../models/user.dart';
import '../services/admin_content_service.dart';

/// Les déclarations de joueurs gérés en attente d'examen.
///
/// Un lot entier du dépôt mobile dépend de cet écran, comme pour
/// `ContractProofController` : le serveur sait recevoir une déclaration et
/// l'examiner, mais sans interface d'examen aucune déclaration n'est jamais
/// traitée, et aucun joueur géré n'est jamais publié.
class ManagedPlayerDeclarationController extends GetxController {
  ManagedPlayerDeclarationController({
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

  static const String collectionPath = 'managed_player_declarations';

  // Même plafond + « charger plus » que les autres files du portail.
  static const int _initialLoadLimit = 500;
  static const int _loadMoreIncrement = 500;

  int _loadLimit = _initialLoadLimit;

  final RxList<ManagedPlayerDeclaration> pendingDeclarations =
      <ManagedPlayerDeclaration>[].obs;
  final RxBool isLoading = true.obs;
  final RxString lastError = ''.obs;
  final RxBool hasMore = false.obs;
  final unreadableDeclarations = 0.obs;

  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
  _declarationsSubscription;

  /// La requête de la file, et la raison de sa forme.
  ///
  /// **Égalité seule, sans `orderBy` métier**, sur le modèle de
  /// `ContractProofController._pendingQuery` : trier côté serveur par
  /// `declaredAt` demanderait un index composite (`status` + `declaredAt`)
  /// qui n'est pas déclaré dans `firestore.indexes.json` du dépôt mobile —
  /// `player_club_links` en a un pour `status` + `updatedAt`, mais rien
  /// n'existe pour cette collection. Le déclarer ferait dépendre la mise en
  /// production de ce portail d'un déploiement d'index côté mobile, pour une
  /// file bornée par le débit humain qui la traite. L'ordre par identifiant
  /// de document n'est donc **pas** l'ordre affiché : il ne sert qu'à
  /// paginer de façon stable, et le tri par date de déclaration est fait
  /// dans [_setPendingDeclarations].
  Query<Map<String, dynamic>> _pendingQuery() {
    return _firestore!
        .collection(collectionPath)
        .where(
          'status',
          isEqualTo: ManagedPlayerDeclaration.statusPendingReview,
        )
        .orderBy(FieldPath.documentId);
  }

  /// Trie les déclarations par date de déclaration, la plus ancienne
  /// d'abord : une file d'attente se traite par le haut.
  void _setPendingDeclarations(List<ManagedPlayerDeclaration> declarations) {
    declarations.sort((a, b) {
      final left = a.declaredAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final right = b.declaredAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final order = left.compareTo(right);
      return order == 0 ? a.id.compareTo(b.id) : order;
    });
    pendingDeclarations.assignAll(declarations);
  }

  @override
  void onInit() {
    super.onInit();
    if (_visualQaMode) {
      pendingDeclarations.clear();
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
    _authSubscription?.cancel();
    _declarationsSubscription?.cancel();
    super.onClose();
  }

  Future<void> _handleAuthStateChanged(User? user) async {
    if (user == null) {
      await _stopStream(clearData: true);
      return;
    }

    _listenPendingDeclarations();
  }

  Future<void> _stopStream({bool clearData = false}) async {
    final subscription = _declarationsSubscription;
    _declarationsSubscription = null;

    if (clearData) {
      pendingDeclarations.clear();
      lastError.value = '';
      isLoading.value = false;
      hasMore.value = false;
      unreadableDeclarations.value = 0;
      _loadLimit = _initialLoadLimit;
    }
    await subscription?.cancel();
  }

  void _listenPendingDeclarations({int limit = _initialLoadLimit}) {
    if (FirebaseAuth.instance.currentUser == null) {
      // Même nettoyage que `_stopStream(clearData: true)`, et pas un
      // sous-ensemble : sans l'annulation de l'abonnement en cours, un flux
      // encore ouvert continuerait d'écrire dans `pendingDeclarations` après
      // ce retour, et `hasMore`/`_loadLimit` resteraient périmés pour le
      // prochain « Charger plus ».
      _stopStream(clearData: true);
      return;
    }

    isLoading.value = true;
    _declarationsSubscription?.cancel();
    _loadLimit = limit;
    hasMore.value = false;

    _declarationsSubscription = _pendingQuery()
        .limit(limit + 1)
        .snapshots()
        .listen(
          (snapshot) {
            final docs = snapshot.docs;
            final visible = docs.take(limit);
            final parsed = _parse(visible);
            unreadableDeclarations.value = visible.length - parsed.length;
            _setPendingDeclarations(parsed);
            hasMore.value = docs.length > limit;
            lastError.value = '';
            isLoading.value = false;
          },
          onError: (Object error) {
            debugPrint('Flux Firestore des déclarations indisponible : $error');
            pendingDeclarations.clear();
            unreadableDeclarations.value = 0;
            hasMore.value = false;
            lastError.value =
                'Impossible de charger les déclarations. Vérifiez votre '
                'connexion puis réessayez.';
            isLoading.value = false;
          },
        );
  }

  List<ManagedPlayerDeclaration> _parse(
    Iterable<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    final parsed = <ManagedPlayerDeclaration>[];
    for (final doc in docs) {
      try {
        parsed.add(ManagedPlayerDeclaration.fromDoc(doc));
      } catch (error) {
        debugPrint('Déclaration ignorée (parsing) : ${doc.id} -> $error');
      }
    }
    return parsed;
  }

  /// Étend la fenêtre suivie, pour le bouton « Charger plus ».
  ///
  /// Même garde qu'au début de [refreshDeclarations] : `hasMore` ne peut pas
  /// valoir `true` en QA visuelle aujourd'hui (le flux n'y est jamais
  /// ouvert), mais rien ne garantit que ça reste vrai, et `_pendingQuery`
  /// déréférence `_firestore!`, qui est `null` dans ce mode.
  Future<void> loadMoreDeclarations() async {
    if (_visualQaMode) return;
    if (hasMore.value) {
      _listenPendingDeclarations(limit: _loadLimit + _loadMoreIncrement);
    }
  }

  /// Relance le flux, pour le bouton « Recharger ».
  Future<void> refreshDeclarations() async {
    if (_visualQaMode) return;
    if (FirebaseAuth.instance.currentUser == null) {
      await _stopStream(clearData: true);
      return;
    }

    _listenPendingDeclarations();
  }

  /// Lit la fiche du joueur géré concerné par une déclaration.
  ///
  /// Un appel direct plutôt qu'une dépendance à `UserController.userList` :
  /// ce dernier est borné par sa fenêtre chargée, et savoir si ce joueur
  /// précis est mineur et sans accord encore approuvé conditionne la suite
  /// de l'examen — une réponse incertaine ne doit jamais remplacer une
  /// lecture directe.
  Future<AppUser?> fetchManagedPlayer(String uid) async {
    final normalizedUid = uid.trim();
    if (normalizedUid.isEmpty) return null;
    if (_visualQaMode) return null;

    final doc = await _firestore!.collection('users').doc(normalizedUid).get();
    final data = doc.data();
    if (data == null) return null;

    return AppUser.fromMap({...data, 'uid': doc.id});
  }

  /// Rend un verdict, et retire la déclaration de la file en cas de succès.
  ///
  /// Le retrait local n'est pas un raccourci d'affichage : la file est un
  /// flux temps réel, donc le serveur l'aurait retirée de lui-même. Il la
  /// retire **tout de suite**, pour que l'opérateur qui enchaîne plusieurs
  /// examens ne rende pas deux fois le verdict sur la même déclaration
  /// pendant l'aller-retour.
  Future<AdminActionResponse> reviewDeclaration({
    required String declarationId,
    required String decision,
    String? rejectionReason,
    Map<String, dynamic>? guardianConsent,
  }) async {
    final response = await _adminContentService.reviewManagedPlayerDeclaration(
      declarationId: declarationId,
      decision: decision,
      rejectionReason: rejectionReason,
      guardianConsent: guardianConsent,
    );

    if (response.success) {
      pendingDeclarations.removeWhere(
        (declaration) => declaration.id == declarationId,
      );
    }

    return response;
  }
}
