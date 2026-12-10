import 'package:cloud_firestore/cloud_firestore.dart';

/// Ce qu'une structure a déclaré pour un joueur qu'elle gère, sans compte
/// propre pour lui.
///
/// Différent du rattachement (`PlayerClubLink`) sur le point qui en est la
/// raison d'être : il n'y a personne pour confirmer une déclaration, ni pour
/// consentir à une vidéo. La structure en est l'unique titulaire, et c'est
/// son accord signé avec Adfoot — celui-là même qui porte [ClubEnrollment] —
/// qui l'engage à avoir recueilli l'accord des parents avant de déclarer un
/// mineur. L'administration ne recollecte pas cet accord auprès du parent
/// lui-même : elle consigne, au moment d'approuver, que la structure
/// responsable de l'avoir obtenu l'a effectivement obtenu.
///
/// **La collection est une zone de quarantaine**, comme `player_club_links` :
/// `firestore.rules` refuse toute écriture cliente sur
/// `managed_player_declarations`, tout passe par les callables de
/// `functions/src/managed_players.ts`. Ce portail lit, et agit par
/// `reviewManagedPlayerDeclaration`.
///
/// Miroir en lecture de `functions/src/managed_players.ts`.
class ManagedPlayerDeclaration {
  const ManagedPlayerDeclaration({
    required this.id,
    required this.managedPlayerUid,
    required this.clubUid,
    required this.status,
    this.managedPlayerNom,
    this.declaredFacts = const <String, dynamic>{},
    this.declaredUnderAgreementRef,
    this.declaredAt,
    this.declaredBy,
    this.reviewedAt,
    this.reviewedBy,
    this.rejectionReason,
    this.updatedAt,
    this.archived = false,
  });

  /// Déclarée, en attente d'un examen par l'administration.
  static const String statusPendingReview = 'pending_review';

  /// Examinée et retenue : les faits sont publiés sur la fiche du joueur.
  static const String statusApproved = 'approved';

  /// Examinée et refusée.
  static const String statusRejected = 'rejected';

  /// Retirée par la structure avant tout examen (archiveManagedPlayer ou la
  /// fermeture de son compte) -- jamais "rejected" : Adfoot ne l'a pas
  /// refusée, la structure a cessé de gérer le joueur concerné. Dépôt
  /// mobile, `functions/src/managed_players.ts`. `archived` est déjà vrai
  /// dans ce cas et prime partout où ce statut est affiché ici ; cette
  /// valeur n'apparaît donc jamais dans [ManagedPlayerDeclarationController]
  /// (filtré sur [statusPendingReview]) mais est nommée ici pour rester en
  /// vue de ce que l'autre dépôt écrit.
  static const String statusWithdrawn = 'withdrawn';

  /// Les deux seuls verdicts que `reviewManagedPlayerDeclaration` accepte.
  static const String decisionApprove = 'approve';
  static const String decisionReject = 'reject';

  /// Longueur maximale d'un motif de refus, alignée sur le callable.
  static const int maxRejectionReasonLength = 500;

  final String id;
  final String managedPlayerUid;
  final String clubUid;

  /// `pending_review`, `approved` ou `rejected`.
  final String status;

  /// Nom saisi à la déclaration — une référence seule, voir le commentaire
  /// équivalent côté serveur : rien ne garantit qu'il correspond encore au
  /// nom porté par la fiche au moment de l'examen.
  final String? managedPlayerNom;

  /// Ce que la structure a saisi, en quarantaine tant que ce n'est pas
  /// examiné. Même forme que `PlayerClubLink.declaredFacts` : les deux
  /// collections passent par la même `sanitizeDeclaredFacts` côté serveur,
  /// donc [describeClubLinkFacts] s'applique ici aussi.
  final Map<String, dynamic> declaredFacts;

  /// Référence de l'accord sous lequel la déclaration a été faite.
  final String? declaredUnderAgreementRef;

  final DateTime? declaredAt;
  final String? declaredBy;
  final DateTime? reviewedAt;
  final String? reviewedBy;

  /// Motif écrit par l'administration en refusant.
  final String? rejectionReason;

  final DateTime? updatedAt;

  /// Si la structure (ou l'administration) a mis fin à la gestion de ce
  /// joueur. Posé par `archiveManagedPlayer` sur la déclaration la plus
  /// récente.
  final bool archived;

  bool get isPendingReview => status == statusPendingReview;
  bool get isApproved => status == statusApproved;
  bool get isRejected => status == statusRejected;
  bool get isWithdrawn => status == statusWithdrawn;

  /// Ce que le portail affiche sur la ligne d'une déclaration.
  String get statusLabel {
    switch (status) {
      case statusPendingReview:
        return 'En attente d’examen';
      case statusApproved:
        return 'Approuvée';
      case statusRejected:
        return 'Refusée';
      case statusWithdrawn:
        return 'Retirée par la structure';
      default:
        // Un état inconnu vient d'une écriture que ce portail ne connaît pas
        // encore. Le montrer tel quel vaut mieux que de le traduire au
        // hasard.
        return status.isEmpty ? 'État inconnu' : status;
    }
  }

  static DateTime? _readDate(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    return null;
  }

  static String? _readString(Object? value) {
    final normalized = value?.toString().trim();
    return (normalized == null || normalized.isEmpty) ? null : normalized;
  }

  static Map<String, dynamic> _readMap(Object? value) {
    if (value is Map) {
      return Map<String, dynamic>.unmodifiable(
        value.map((key, entry) => MapEntry(key.toString(), entry)),
      );
    }
    return const <String, dynamic>{};
  }

  factory ManagedPlayerDeclaration.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    final id = _readString(map['id']) ?? docId ?? '';

    return ManagedPlayerDeclaration(
      id: id,
      managedPlayerUid: _readString(map['managedPlayerUid']) ?? '',
      clubUid: _readString(map['clubUid']) ?? '',
      status: map['status']?.toString().trim().toLowerCase() ?? '',
      managedPlayerNom: _readString(map['managedPlayerNom']),
      declaredFacts: _readMap(map['declaredFacts']),
      declaredUnderAgreementRef: _readString(
        map['declaredUnderAgreementRef'],
      ),
      declaredAt: _readDate(map['declaredAt']),
      declaredBy: _readString(map['declaredBy']),
      reviewedAt: _readDate(map['reviewedAt']),
      reviewedBy: _readString(map['reviewedBy']),
      rejectionReason: _readString(map['rejectionReason']),
      updatedAt: _readDate(map['updatedAt']),
      archived: map['managedPlayerArchived'] == true,
    );
  }

  factory ManagedPlayerDeclaration.fromDoc(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    return ManagedPlayerDeclaration.fromMap(
      doc.data() ?? <String, dynamic>{},
      docId: doc.id,
    );
  }
}
