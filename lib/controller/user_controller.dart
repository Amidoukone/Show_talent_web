import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../config/app_environment.dart';
import '../models/admin_access_result.dart';
import '../models/user.dart';
import '../utils/admin_access_messages.dart';
import '../utils/account_role_policy.dart';
import '../utils/user_contact_projection.dart';
import 'private_contact_cache.dart';

class UserController extends GetxController {
  UserController({PrivateContactReader? privateContactReader})
    : _privateContacts = PrivateContactCache(
        reader: privateContactReader ?? _readPrivateContactFromFirestore,
      );

  static Future<Map<String, dynamic>?> _readPrivateContactFromFirestore(
    String uid,
  ) async {
    final snapshot = await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('private')
        .doc('contact')
        .get();
    return snapshot.data();
  }

  final PrivateContactCache _privateContacts;

  final Rx<AppUser?> _user = Rx<AppUser?>(null);
  AppUser? get user => _user.value;

  final RxList<AppUser> _userList = <AppUser>[].obs;
  List<AppUser> get userList => _userList;

  final RxBool isLoading = true.obs;
  final RxnString usersLoadError = RxnString();
  final RxnString privateContactLoadError = RxnString();
  bool _retryingUsers = false;

  // Plafond + "charger plus" sur la collection users elle-même (voir
  // OffreController pour le détail du choix). Tri par dateInscription :
  // vérifié, pas supposé — ce champ est requis (non optionnel) dans
  // AppUser, posé sans condition au seul point de création d'un document
  // utilisateur (provisionManagedAccount côté mobile, pas d'auto-inscription
  // sur cette plateforme) et existe depuis le tout premier commit du
  // modèle. Aucune réserve historique, contrairement à offres/événements.
  // Les coordonnées privées sont lues pour cette seule fenêtre, voir
  // _loadPrivateContacts.
  static const int _initialLoadLimit = 500;
  static const int _loadMoreIncrement = 500;

  // Voir OffreController._recomputeOffres/_firstPage/_extraPages pour le
  // détail : page 1 temps réel, pages suivantes par curseur et statiques.
  List<AppUser> _firstPage = <AppUser>[];
  List<AppUser> _extraPages = <AppUser>[];
  DocumentSnapshot<Map<String, dynamic>>? _lastDocument;
  bool _isLoadingMoreUsers = false;
  final RxBool hasMoreUsers = false.obs;

  void _recomputeUsers() {
    final byUid = <String, AppUser>{};
    for (final user in _extraPages) {
      byUid[user.uid] = user;
    }
    for (final user in _firstPage) {
      byUid[user.uid] = user;
    }
    final merged = byUid.values.toList()
      ..sort((a, b) => b.dateInscription.compareTo(a.dateInscription));
    _userList.assignAll(merged);
  }

  /// Nombre total de comptes, indépendant de la fenêtre chargée ci-dessus.
  ///
  /// Une agrégation `count()` plutôt que `userList.length` : l'écran
  /// Statistiques affichait silencieusement un total tronqué à
  /// [_initialLoadLimit] dès que la plateforme dépassait 500 comptes. Null
  /// tant que la première lecture n'a pas répondu, ou si elle a échoué —
  /// l'appelant retombe alors sur `userList.length` avec un bandeau
  /// d'avertissement (voir StatisticsOverviewPanel).
  final Rxn<int> totalUsersCount = Rxn<int>();

  int _usersGeneration = 0;

  Future<void> _refreshTotalUsersCount() async {
    final generation = _usersGeneration;
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('users')
          .count()
          .get();
      if (generation == _usersGeneration) {
        totalUsersCount.value = snapshot.count;
      }
    } catch (error) {
      debugPrint('Comptage total des utilisateurs indisponible : $error');
    }
  }

  Future<void> retryUsers() async {
    if (_retryingUsers) return;
    _retryingUsers = true;
    isLoading.value = true;
    try {
      await _stopUsersStream();
      usersLoadError.value = null;
      privateContactLoadError.value = null;
      fetchUsers();
    } finally {
      _retryingUsers = false;
    }
  }

  /// Ajoute un lot de [_loadMoreIncrement] utilisateurs après le dernier
  /// document déjà chargé, par curseur plutôt qu'en relisant tout depuis
  /// le début. Ne touche pas au flux temps réel de la première page : les
  /// deux fenêtres sont fusionnées par [_recomputeUsers].
  Future<void> loadMoreUsers() async {
    if (!hasMoreUsers.value || _isLoadingMoreUsers) return;
    final cursor = _lastDocument;
    if (cursor == null) return;

    final generation = _usersGeneration;
    _isLoadingMoreUsers = true;
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('users')
          .orderBy('dateInscription', descending: true)
          .startAfterDocument(cursor)
          .limit(_loadMoreIncrement)
          .get();

      if (generation != _usersGeneration) return;
      final parsedUsers = <AppUser>[];
      var invalidProfiles = 0;
      for (final doc in snapshot.docs) {
        try {
          parsedUsers.add(_parseUserData(doc.data(), fallbackUid: doc.id));
        } catch (error, stackTrace) {
          invalidProfiles++;
          debugPrint(
            'Document utilisateur ignoré (${doc.id}) car invalide : $error',
          );
          debugPrintStack(stackTrace: stackTrace);
        }
      }
      if (invalidProfiles > 0) {
        usersLoadError.value =
            'Certains profils sont illisibles. La liste ne peut pas être affichée intégralement.';
      }

      _extraPages = <AppUser>[..._extraPages, ...parsedUsers];
      if (snapshot.docs.isNotEmpty) {
        _lastDocument = snapshot.docs.last;
      }
      hasMoreUsers.value = snapshot.docs.length >= _loadMoreIncrement;
      _recomputeUsers();
      // Réapplique d'abord ce qui est déjà en cache, comme à chaque vague
      // du flux temps réel : syncWindow ne relit ensuite que les UID
      // manquants, jamais ceux déjà en cache.
      _applyPrivateContactCache();
      unawaited(_loadPrivateContacts(_userList.map((user) => user.uid)));
    } catch (error, stackTrace) {
      if (generation != _usersGeneration) return;
      debugPrint(
        'Chargement supplémentaire des utilisateurs impossible : $error',
      );
      debugPrintStack(stackTrace: stackTrace);
      usersLoadError.value =
          'Impossible de charger plus d’utilisateurs. Vérifiez votre connexion puis réessayez.';
    } finally {
      if (generation == _usersGeneration) _isLoadingMoreUsers = false;
    }
  }

  final RxList<String> _grantedAdminClaims = <String>[].obs;
  List<String> get grantedAdminClaims => _grantedAdminClaims;
  bool get hasRequiredAdminClaims =>
      _grantedAdminClaims.isNotEmpty && user?.hasActiveOperatorProfile == true;

  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _usersSubscription;

  @override
  void onInit() {
    super.onInit();
    if (AppEnvironmentConfig.visualQaMode) {
      _seedVisualQaState();
      return;
    }

    _authSubscription = FirebaseAuth.instance.authStateChanges().listen(
      _handleAuthStateChanged,
    );
    _handleAuthStateChanged(FirebaseAuth.instance.currentUser);
  }

  void fetchUsers() {
    if (AppEnvironmentConfig.visualQaMode) {
      _seedVisualQaState();
      return;
    }

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || user?.uid != uid || !hasRequiredAdminClaims) {
      isLoading.value = false;
      return;
    }

    if (_usersSubscription != null) {
      return;
    }

    final generation = _usersGeneration;
    unawaited(_refreshTotalUsersCount());

    isLoading.value = true;
    _extraPages = <AppUser>[];
    _lastDocument = null;
    _usersSubscription = FirebaseFirestore.instance
        .collection('users')
        .orderBy('dateInscription', descending: true)
        .limit(_initialLoadLimit)
        .snapshots()
        .listen(
          (snapshot) {
            if (generation != _usersGeneration) return;
            final parsedUsers = <AppUser>[];
            var invalidProfiles = 0;

            for (final doc in snapshot.docs) {
              try {
                parsedUsers.add(
                  _parseUserData(doc.data(), fallbackUid: doc.id),
                );
              } catch (error, stackTrace) {
                invalidProfiles++;
                debugPrint(
                  'Document utilisateur ignoré (${doc.id}) car invalide : $error',
                );
                debugPrintStack(stackTrace: stackTrace);
              }
            }

            usersLoadError.value = invalidProfiles == 0
                ? null
                : 'Certains profils sont illisibles. La liste ne peut pas être affichée intégralement.';
            _firstPage = parsedUsers;
            if (_extraPages.isEmpty) {
              _lastDocument = snapshot.docs.isEmpty ? null : snapshot.docs.last;
              hasMoreUsers.value = snapshot.docs.length >= _initialLoadLimit;
            }
            _recomputeUsers();
            // Réapplique d'abord ce qui est déjà en cache : les AppUser
            // viennent d'être reconstruits et ont perdu leur e-mail.
            _applyPrivateContactCache();
            isLoading.value = false;
            unawaited(_loadPrivateContacts(_userList.map((user) => user.uid)));
          },
          onError: (Object error, StackTrace stackTrace) {
            if (generation != _usersGeneration) return;
            if (error is FirebaseException &&
                error.code == 'permission-denied') {
              clearSessionState();
            }
            debugPrint('Flux Firestore users indisponible : $error');
            debugPrintStack(stackTrace: stackTrace);
            usersLoadError.value =
                'Impossible de charger les utilisateurs. Vérifiez votre connexion puis réessayez.';
            isLoading.value = false;
          },
          onDone: () {
            if (generation == _usersGeneration) _usersSubscription = null;
          },
        );
  }

  Future<void> _loadPrivateContacts(Iterable<String> windowUids) {
    return _privateContacts.syncWindow(
      windowUids,
      onApplied: () {
        // Une vague aboutie referme le bandeau d'une panne passagère : les
        // uid restés en échec ne sont pas mémorisés, le flux users les
        // represente à sa prochaine émission et ils sont relus.
        privateContactLoadError.value = null;
        _applyPrivateContactCache();
      },
      onError: (_) {
        privateContactLoadError.value =
            'Impossible de charger les coordonnées des comptes. Réessayez.';
      },
    );
  }

  void _applyPrivateContactCache() {
    if (!_privateContacts.hasLoaded || _userList.isEmpty) return;
    for (final user in _userList) {
      applyPrivateContact(user, _privateContacts.contactFor(user.uid));
    }
    _userList.refresh();
  }

  void _handleAuthStateChanged(User? current) {
    // Le chargement du registre attend la validation du rôle et des claims.
    if (current == null || current.uid != user?.uid) clearSessionState();
  }

  /// [loadMoreUsers] ne passe plus par ici : il ne touche pas au flux
  /// temps réel de la première page, donc n'a plus besoin d'invalider le
  /// cache de coordonnées privées pour autant (voir sa propre docstring).
  Future<void> _stopUsersStream({bool clearUsers = false}) async {
    _usersGeneration++;
    _isLoadingMoreUsers = false;
    final previous = _usersSubscription;
    _usersSubscription = null;
    _privateContacts.invalidate();

    if (clearUsers) {
      usersLoadError.value = null;
      privateContactLoadError.value = null;
      _userList.clear();
      isLoading.value = false;
      hasMoreUsers.value = false;
      _firstPage = <AppUser>[];
      _extraPages = <AppUser>[];
      _lastDocument = null;
      totalUsersCount.value = null;
    }
    await previous?.cancel();
  }

  void setUserFromFirestore(Map<String, dynamic> userData) {
    _user.value = _parseUserData(userData);
  }

  void clearSessionState() {
    unawaited(_stopUsersStream(clearUsers: true));
    _user.value = null;
    _grantedAdminClaims.clear();
  }

  Future<List<String>> refreshAdminClaims({
    User? firebaseUser,
    bool forceRefresh = false,
  }) async {
    if (AppEnvironmentConfig.visualQaMode) {
      _grantedAdminClaims.assignAll(const ['admin']);
      return const ['admin'];
    }

    final user = firebaseUser ?? FirebaseAuth.instance.currentUser;
    if (user == null) {
      _grantedAdminClaims.clear();
      return const [];
    }

    final tokenResult = await user.getIdTokenResult(forceRefresh);
    if (FirebaseAuth.instance.currentUser?.uid != user.uid) return const [];
    final claims = Map<String, dynamic>.from(tokenResult.claims ?? const {});
    final grantedClaims = extractGrantedAdminClaims(claims);
    _grantedAdminClaims.assignAll(grantedClaims);
    return grantedClaims;
  }

  // Listen to the operator directly. A paginated registry can omit the
  // signed-in user. The token is still refreshed by the dashboard timer.
  Stream<bool> watchOperatorAccess() {
    if (AppEnvironmentConfig.visualQaMode) return const Stream.empty();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return Stream.value(false);
    return FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .snapshots(includeMetadataChanges: true)
        .where(
          (doc) => !doc.metadata.isFromCache && !doc.metadata.hasPendingWrites,
        )
        .map((doc) {
          final data = doc.data();
          return data != null &&
              data['role'] == 'admin' &&
              _parseUserData(data, fallbackUid: uid).hasActiveOperatorProfile;
        })
        .distinct();
  }

  Future<AdminAccessResult> evaluateAdminAccess({
    User? firebaseUser,
    bool forceRefresh = false,
  }) async {
    if (AppEnvironmentConfig.visualQaMode) {
      _seedVisualQaState();
      return const AdminAccessResult.authorized(grantedClaims: ['admin']);
    }

    final user = firebaseUser ?? FirebaseAuth.instance.currentUser;
    if (user == null) {
      clearSessionState();
      return const AdminAccessResult.denied(AdminAccessMessages.sessionExpired);
    }

    try {
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get(const GetOptions(source: Source.server));

      if (FirebaseAuth.instance.currentUser?.uid != user.uid) {
        return const AdminAccessResult.denied(
          AdminAccessMessages.sessionExpired,
        );
      }
      if (!userDoc.exists) {
        clearSessionState();
        return const AdminAccessResult.denied(AdminAccessMessages.userNotFound);
      }

      final appUser = _parseUserData(
        userDoc.data() as Map<String, dynamic>,
        fallbackUid: userDoc.id,
      );

      final grantedClaims = await refreshAdminClaims(
        firebaseUser: user,
        forceRefresh: forceRefresh,
      );

      if (FirebaseAuth.instance.currentUser?.uid != user.uid) {
        return const AdminAccessResult.denied(
          AdminAccessMessages.sessionExpired,
        );
      }
      if (grantedClaims.isEmpty) {
        clearSessionState();
        return const AdminAccessResult.denied(
          AdminAccessMessages.missingClaims,
        );
      }

      if (userDoc.data()?['role'] != 'admin' ||
          !isAdminPortalOnlyRole(appUser.role)) {
        clearSessionState();
        return const AdminAccessResult.denied(AdminAccessMessages.roleDenied);
      }

      if (!appUser.hasActiveOperatorProfile) {
        clearSessionState();
        return const AdminAccessResult.denied(AdminAccessMessages.authDisabled);
      }

      _user.value = appUser;
      fetchUsers();
      return AdminAccessResult.authorized(grantedClaims: grantedClaims);
    } catch (error) {
      if (FirebaseAuth.instance.currentUser?.uid != user.uid) {
        return const AdminAccessResult.denied(
          AdminAccessMessages.sessionExpired,
        );
      }
      clearSessionState();
      return AdminAccessResult.denied(
        'Impossible de vérifier la session admin : $error',
      );
    }
  }

  AppUser _parseUserData(Map<String, dynamic> userData, {String? fallbackUid}) {
    final normalized = Map<String, dynamic>.from(userData);
    if (fallbackUid != null && fallbackUid.isNotEmpty) {
      normalized['uid'] = fallbackUid;
    }

    return AppUser.fromMap(normalized);
  }

  /// Fetches phone/email/authDisabledReason (users/{uid}/private/contact)
  /// and profileVerificationNote (users/{uid}/private/adminNotes) for a
  /// single user and returns a copy of [baseUser] enriched with them. Only
  /// call this for the profile review dialog — the bulk [userList] from
  /// [fetchUsers] deliberately doesn't include these fields anymore, and an
  /// admin session is required to read either doc (see firestore.rules).
  Future<AppUser> fetchUserWithPrivateFields(AppUser baseUser) async {
    final usersRef = FirebaseFirestore.instance
        .collection('users')
        .doc(baseUser.uid);
    final operator = FirebaseAuth.instance.currentUser?.uid;
    if (operator == null || user?.uid != operator || !hasRequiredAdminClaims) {
      throw StateError(AdminAccessMessages.sessionExpired);
    }
    const server = GetOptions(source: Source.server);
    final results = await Future.wait([
      usersRef.get(server),
      usersRef.collection('private').doc('contact').get(server),
      usersRef.collection('private').doc('adminNotes').get(server),
    ]);
    if (operator != FirebaseAuth.instance.currentUser?.uid ||
        user?.uid != operator ||
        !hasRequiredAdminClaims) {
      throw StateError(AdminAccessMessages.sessionExpired);
    }
    final profile = results.first.data();
    if (profile == null) throw StateError(AdminAccessMessages.userNotFound);
    return AppUser.fromMap(
      {...profile, 'uid': baseUser.uid},
      privateContact: results[1].data(),
      adminNotes: results[2].data(),
    );
  }

  void _seedVisualQaState() {
    final now = DateTime(2026, 6, 14, 12);
    final admin = AppUser(
      uid: 'qa-admin',
      nom: 'Admin Adfoot',
      email: 'admin@adfoot.local',
      role: 'admin',
      photoProfil: '',
      estActif: true,
      emailVerified: true,
      followers: 0,
      followings: 0,
      dateInscription: now.subtract(const Duration(days: 90)),
      dernierLogin: now,
    );

    _user.value = admin;
    _grantedAdminClaims.assignAll(const ['admin']);
    _userList.assignAll([
      admin,
      AppUser(
        uid: 'qa-club',
        nom: 'Académie Abidjan Nord',
        email: 'club@adfoot.local',
        role: 'club',
        photoProfil: '',
        estActif: true,
        emailVerified: true,
        createdByAdmin: true,
        followers: 38,
        followings: 12,
        dateInscription: now.subtract(const Duration(days: 32)),
        dernierLogin: now.subtract(const Duration(hours: 6)),
        phone: '+225 07 00 00 00 01',
        country: "Côte d’Ivoire",
        city: 'Abidjan',
        nomClub: 'Académie Abidjan Nord',
        ligue: 'Formation',
        profileVerified: true,
        profileVerificationStatus: 'verified',
        profileVerifiedAt: now.subtract(const Duration(days: 12)),
        profileVerifiedBy: 'qa-admin',
      ),
      AppUser(
        uid: 'qa-recruiter',
        nom: 'Kone Recrutement Sportif',
        email: 'recruteur@adfoot.local',
        role: 'recruteur',
        photoProfil: '',
        estActif: true,
        emailVerified: true,
        createdByAdmin: true,
        followers: 18,
        followings: 42,
        dateInscription: now.subtract(const Duration(days: 21)),
        dernierLogin: now.subtract(const Duration(days: 1)),
        phone: '+225 07 00 00 00 02',
        country: "Côte d’Ivoire",
        city: 'Bouaké',
        entreprise: 'KRS Talent',
        nombreDeRecrutements: 4,
        profileVerificationStatus: 'pending',
      ),
      AppUser(
        uid: 'qa-agent',
        nom: 'Awa Traoré',
        email: 'agent@adfoot.local',
        role: 'agent',
        photoProfil: '',
        estActif: true,
        emailVerified: true,
        createdByAdmin: true,
        followers: 24,
        followings: 30,
        dateInscription: now.subtract(const Duration(days: 14)),
        dernierLogin: now.subtract(const Duration(hours: 12)),
        phone: '+225 07 00 00 00 03',
        country: "Côte d’Ivoire",
        city: 'Yamoussoukro',
        entreprise: 'TA Sports',
      ),
      AppUser(
        uid: 'qa-player',
        nom: 'Mamadou Diabaté',
        email: 'joueur@adfoot.local',
        role: 'joueur',
        photoProfil: '',
        estActif: true,
        emailVerified: true,
        createdByAdmin: true,
        followers: 126,
        followings: 17,
        dateInscription: now.subtract(const Duration(days: 10)),
        dernierLogin: now.subtract(const Duration(hours: 3)),
        phone: '+225 07 00 00 00 04',
        country: "Côte d’Ivoire",
        city: 'San-Pédro',
        position: 'Milieu',
        clubActuel: 'ST Academy',
        nombreDeMatchs: 18,
        buts: 6,
        assistances: 9,
        profileVerified: true,
        profileVerificationStatus: 'verified',
      ),
      AppUser(
        uid: 'qa-suspended',
        nom: 'Compte à contrôler',
        email: 'suspendu@adfoot.local',
        role: 'club',
        photoProfil: '',
        estActif: true,
        authDisabled: true,
        emailVerified: true,
        createdByAdmin: true,
        followers: 3,
        followings: 1,
        dateInscription: now.subtract(const Duration(days: 8)),
        dernierLogin: now.subtract(const Duration(days: 2)),
        authDisabledReason: 'Revue administrative',
      ),
    ]);
    isLoading.value = false;
  }

  @override
  void onClose() {
    _authSubscription?.cancel();
    _usersSubscription?.cancel();
    // Périme une vague de lecture encore en vol : elle écrirait dans un
    // contrôleur fermé.
    _privateContacts.invalidate();
    super.onClose();
  }
}
