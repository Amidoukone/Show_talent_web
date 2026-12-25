import 'package:cloud_firestore/cloud_firestore.dart';

Map<String, dynamic>? _asMap(dynamic value) {
  if (value is Map<String, dynamic>) {
    return value;
  }
  if (value is Map) {
    return value.map((key, entry) => MapEntry(key.toString(), entry));
  }
  return null;
}

int? _asInt(dynamic value) {
  if (value is num) {
    return value.toInt();
  }
  return int.tryParse(value?.toString() ?? '');
}

List<VideoSource> _parseVideoSources(dynamic value) {
  if (value is! List) {
    return const <VideoSource>[];
  }

  return value
      .map(
        (entry) =>
            VideoSource.fromMap(_asMap(entry) ?? const <String, dynamic>{}),
      )
      .where((source) => source.url.isNotEmpty && source.isMp4)
      .toList();
}

bool _isMp4Url(String url) => url.toLowerCase().trim().contains('.mp4');

DateTime? _parseNullableDate(dynamic value) {
  if (value == null) return null;
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
  if (value is String) return DateTime.tryParse(value);
  return null;
}

List<VideoSource> _dedupeVideoSources(Iterable<VideoSource> sources) {
  final seen = <String>{};
  final deduped = <VideoSource>[];

  for (final source in sources) {
    if (source.url.isEmpty) {
      continue;
    }
    if (seen.add(source.url)) {
      deduped.add(source);
    }
  }

  return deduped;
}

class VideoSource {
  const VideoSource({
    required this.url,
    this.path,
    this.quality,
    this.type,
    this.height,
    this.bitrate,
  });

  final String url;
  final String? path;
  final String? quality;
  final String? type;
  final int? height;
  final int? bitrate;

  bool get isMp4 {
    final normalizedType = type?.toLowerCase().trim();
    final normalizedUrl = url.toLowerCase().trim();
    final normalizedPath = path?.toLowerCase().trim() ?? '';
    return normalizedType == 'mp4' ||
        normalizedUrl.contains('.mp4') ||
        normalizedPath.endsWith('.mp4');
  }

  factory VideoSource.fromMap(Map<String, dynamic> data) {
    final rawUrl = (data['url'] ?? data['videoUrl'] ?? '').toString().trim();
    final quality = data['quality']?.toString() ?? data['label']?.toString();

    int? parsedHeight;
    if (data['height'] != null) {
      parsedHeight = _asInt(data['height']);
    } else if (quality != null) {
      final match = RegExp(r'(?<height>\d{3,4})p').firstMatch(quality);
      if (match != null) {
        parsedHeight = int.tryParse(match.namedGroup('height')!);
      }
    }

    return VideoSource(
      url: rawUrl,
      path: data['path']?.toString(),
      quality: quality,
      type: data['type']?.toString(),
      height: parsedHeight,
      bitrate: _asInt(data['bitrate']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'url': url,
      if (path != null) 'path': path,
      if (quality != null) 'quality': quality,
      if (type != null) 'type': type,
      if (height != null) 'height': height,
      if (bitrate != null) 'bitrate': bitrate,
    };
  }
}

class VideoPlaybackContract {
  const VideoPlaybackContract({
    this.version = 1,
    this.mode,
    this.renditionSources = const [],
    this.sourceAsset,
    this.fallbackSource,
  });

  final int version;
  final String? mode;
  final List<VideoSource> renditionSources;
  final VideoSource? sourceAsset;
  final VideoSource? fallbackSource;

  factory VideoPlaybackContract.fromMap(Map<String, dynamic> data) {
    final sourceAssetMap = _asMap(data['sourceAsset']);
    final fallbackMap = _asMap(data['fallback']);

    return VideoPlaybackContract(
      version: _asInt(data['version']) ?? 1,
      mode: data['mode']?.toString(),
      renditionSources: _parseVideoSources(data['sources']),
      sourceAsset: sourceAssetMap != null && sourceAssetMap.isNotEmpty
          ? VideoSource.fromMap(sourceAssetMap)
          : null,
      fallbackSource: fallbackMap != null && fallbackMap.isNotEmpty
          ? VideoSource.fromMap(fallbackMap)
          : null,
    );
  }

  List<VideoSource> get mp4Sources => _dedupeVideoSources([
    ...renditionSources.where((source) => source.isMp4),
    if ((fallbackSource?.url.isNotEmpty ?? false) &&
        (fallbackSource?.isMp4 ?? false))
      fallbackSource!,
    if ((sourceAsset?.url.isNotEmpty ?? false) && (sourceAsset?.isMp4 ?? false))
      sourceAsset!,
  ]);

  List<VideoSource> get sources => mp4Sources;

  bool get hasMultipleMp4Sources => mp4Sources.length > 1;

  String effectiveModeForSourceType(String? sourceType) {
    return hasMultipleMp4Sources ? 'multi_rendition_mp4' : 'mp4_only';
  }

  Map<String, dynamic> toMap() {
    return {
      'version': version,
      if (mode != null) 'mode': mode,
      if (renditionSources.isNotEmpty)
        'sources': renditionSources.map((source) => source.toMap()).toList(),
      if (sourceAsset != null) 'sourceAsset': sourceAsset!.toMap(),
      if (fallbackSource != null) 'fallback': fallbackSource!.toMap(),
    };
  }
}

class Video {
  Video({
    required this.id,
    required this.videoUrl,
    this.thumbnail = '',
    this.songName = '',
    this.caption = '',
    this.profilePhoto = '',
    required this.uid,
    this.likes = const [],
    this.shareCount = 0,
    this.reports = const [],
    this.reportCount = 0,
    this.status = 'ready',
    this.optimizationError = '',
    this.moderationStatus = '',
    this.visibility = '',
    this.isPublic = false,
    this.optimized = false,
    this.uploadPolicyVersion = 1,
    this.finalizedAt,
    this.publicFeedVisible,
    this.uploadFileSizeBytes,
    this.mediaDurationSeconds,
    this.sources = const [],
    this.playback,
    this.resolvedUrl,
    this.createdAt,
    this.playerUid = '',
    this.playerConsentRequired = false,
    this.playerConsentDecision = '',
    this.playerConsentAt,
    this.playerConsentDecidedAt,
  });

  String id;
  String videoUrl;
  String thumbnail;
  String songName;
  String caption;
  String profilePhoto;
  String uid;
  List<String> likes;
  int shareCount;
  List<String> reports;
  int reportCount;
  String status;

  /// Pourquoi l'optimisation a échoué, quand `status == 'error'`.
  ///
  /// Posé par le dépôt mobile dans trois cas : `abandoned_upload_timeout`
  /// (`reapAbandonedUploadSessions`, functions/src/cleanup.ts — un dépôt qui
  /// n'a jamais atteint `finalizeUpload`, connexion coupée ou application
  /// fermée), `file_too_large` et `invalid_file_format`
  /// (functions/src/index.ts). Les trois posent `status: 'error'` en même
  /// temps : c'est ce champ-ci qui dit lequel.
  String optimizationError;
  String moderationStatus;
  String visibility;
  bool isPublic;
  bool optimized;
  final int uploadPolicyVersion;
  final DateTime? finalizedAt;
  final bool? publicFeedVisible;
  final int? uploadFileSizeBytes;
  final double? mediaDurationSeconds;

  bool get awaitingFinalization =>
      uploadPolicyVersion >= 2 && finalizedAt == null;
  bool get readyForReview =>
      optimized && !awaitingFinalization && !optimizationFailed;
  String get mediaSummary => [
    if (uploadFileSizeBytes != null)
      '${(uploadFileSizeBytes! / 1048576).toStringAsFixed(1)} Mo',
    if (mediaDurationSeconds != null) '${mediaDurationSeconds!.round()} s',
  ].join(' · ');
  List<VideoSource> sources;
  VideoPlaybackContract? playback;
  String? resolvedUrl;

  /// Horodatage de création (functions/src/upload_session.ts:674 côté mobile,
  /// `FieldValue.serverTimestamp()`). Nullable : les très anciens documents
  /// d'avant ce champ n'en portent pas.
  DateTime? createdAt;

  /// Le joueur montré dans la vidéo, quand ce n'est pas l'auteur.
  ///
  /// Absent sur un dépôt où l'auteur est le sujet. Posé par
  /// `upload_session.ts` quand un club habilité dépose sur un de ses joueurs
  /// confirmés : la vidéo appartient alors au club (`uid`) et montre quelqu'un
  /// d'autre (`playerUid`), ce que la file de validation doit dire.
  String playerUid;

  /// Si la publication attend l'accord du joueur montré.
  ///
  /// Posé à `true` sur un dépôt de club, et jamais sur un dépôt que le joueur
  /// a fait lui-même : son consentement est acquis par construction, et le lui
  /// demander serait lui demander de consentir à son propre geste.
  bool playerConsentRequired;

  /// `accepted` ou `refused`, vide tant que le joueur ne s'est pas prononcé.
  String playerConsentDecision;

  /// Horodatage de l'acceptation. **Reste nul en cas de refus**, et c'est
  /// exactement ce que le serveur regarde pour refuser une approbation.
  DateTime? playerConsentAt;

  /// Horodatage de la décision, quelle qu'elle soit, acceptation ou refus.
  DateTime? playerConsentDecidedAt;

  factory Video.fromMap(Map<String, dynamic> map) {
    String readString(dynamic value) =>
        value == null ? '' : value.toString().trim();

    final legacySources = _parseVideoSources(map['sources']);
    final playbackMap = _asMap(map['playback']);
    final playback = playbackMap != null && playbackMap.isNotEmpty
        ? VideoPlaybackContract.fromMap(playbackMap)
        : null;

    final mergedSources = _dedupeVideoSources([
      ...?playback?.sources,
      ...legacySources,
    ]);

    final fallbackUrl = readString(map['videoUrl']);
    final safeFallbackUrl = _isMp4Url(fallbackUrl) ? fallbackUrl : '';
    final playbackFallback = playback?.fallbackSource;
    final playbackSourceAsset = playback?.sourceAsset;
    final playbackPrimaryUrl =
        ((playbackFallback?.url.isNotEmpty ?? false) &&
            (playbackFallback?.isMp4 ?? false))
        ? playbackFallback!.url
        : ((playbackSourceAsset?.url.isNotEmpty ?? false) &&
              (playbackSourceAsset?.isMp4 ?? false))
        ? playbackSourceAsset!.url
        : '';
    final inferredUrl = playbackPrimaryUrl.isNotEmpty
        ? playbackPrimaryUrl
        : safeFallbackUrl.isNotEmpty
        ? safeFallbackUrl
        : (playback?.mp4Sources.isNotEmpty ?? false)
        ? playback!.mp4Sources.first.url
        : (mergedSources.isNotEmpty ? mergedSources.first.url : '');

    return Video(
      id: readString(map['id']),
      videoUrl: inferredUrl,
      thumbnail: readString(
        map['thumbnail'] ?? map['thumbnailUrl'] ?? map['thumbnailPath'],
      ),
      songName: readString(
        map['songName'] ?? map['description'] ?? map['title'],
      ),
      caption: readString(
        map['caption'] ??
            map['captionText'] ??
            map['legend'] ??
            map['legende'] ??
            map['l\u00e9gende'],
      ),
      profilePhoto: readString(map['profilePhoto']),
      uid: readString(map['uid']),
      likes: List<String>.from(map['likes'] ?? const <String>[]),
      shareCount: _asInt(map['shareCount']) ?? 0,
      reports: List<String>.from(map['reports'] ?? const <String>[]),
      reportCount: _asInt(map['reportCount']) ?? 0,
      status: readString(map['status']).isEmpty
          ? 'ready'
          : readString(map['status']),
      optimizationError: readString(map['optimizationError']),
      moderationStatus: readString(map['moderationStatus']),
      visibility: readString(map['visibility']),
      isPublic: map['isPublic'] == true,
      optimized: map['optimized'] == true,
      uploadPolicyVersion:
          int.tryParse(readString(map['uploadPolicyVersion'])) ?? 1,
      finalizedAt: _parseNullableDate(map['finalizedAt']),
      publicFeedVisible: map.containsKey('publicFeedVisible')
          ? map['publicFeedVisible'] == true
          : null,
      uploadFileSizeBytes: int.tryParse(readString(map['uploadFileSizeBytes'])),
      mediaDurationSeconds: double.tryParse(
        readString(map['mediaDurationSeconds']),
      ),
      sources: mergedSources,
      playback: playback,
      createdAt: _parseNullableDate(map['createdAt']),
      playerUid: readString(map['playerUid']),
      playerConsentRequired: map['playerConsentRequired'] == true,
      playerConsentDecision: readString(
        map['playerConsentDecision'],
      ).toLowerCase(),
      playerConsentAt: _parseNullableDate(map['playerConsentAt']),
      playerConsentDecidedAt: _parseNullableDate(map['playerConsentDecidedAt']),
    );
  }

  factory Video.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? <String, dynamic>{};
    return Video.fromMap({...data, 'id': data['id'] ?? doc.id});
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'videoUrl': videoUrl,
      'thumbnail': thumbnail,
      'thumbnailUrl': thumbnail,
      'description': songName,
      'songName': songName,
      'caption': caption,
      'profilePhoto': profilePhoto,
      'uid': uid,
      'likes': likes,
      'shareCount': shareCount,
      'reports': reports,
      'reportCount': reportCount,
      'status': status,
      if (optimizationError.isNotEmpty) 'optimizationError': optimizationError,
      'moderationStatus': moderationStatus,
      'visibility': visibility,
      'isPublic': isPublic,
      'optimized': optimized,
      if (uploadPolicyVersion >= 2) 'uploadPolicyVersion': uploadPolicyVersion,
      if (finalizedAt != null) 'finalizedAt': Timestamp.fromDate(finalizedAt!),
      if (publicFeedVisible != null) 'publicFeedVisible': publicFeedVisible,
      if (uploadFileSizeBytes != null)
        'uploadFileSizeBytes': uploadFileSizeBytes,
      if (mediaDurationSeconds != null)
        'mediaDurationSeconds': mediaDurationSeconds,
      'sources': sources.map((source) => source.toMap()).toList(),
      if (playback != null) 'playback': playback!.toMap(),
      if (playerUid.isNotEmpty) 'playerUid': playerUid,
      if (playerConsentRequired) 'playerConsentRequired': true,
      if (playerConsentDecision.isNotEmpty)
        'playerConsentDecision': playerConsentDecision,
      // fromMap() les relit (ci-dessus) : sans eux ici, un compte relu par
      // AppUser.fromMap(user.toMap()) — fetchUserWithPrivateFields,
      // user_management_widget.dart — retrouverait une vidéo déjà consentie
      // comme encore en attente de l'accord du joueur.
      if (playerConsentAt != null)
        'playerConsentAt': Timestamp.fromDate(playerConsentAt!),
      if (playerConsentDecidedAt != null)
        'playerConsentDecidedAt': Timestamp.fromDate(playerConsentDecidedAt!),
    };
  }

  String get thumbnailUrl => thumbnail;

  String get description => songName;

  String get displayTitle {
    if (caption.trim().isNotEmpty) {
      return caption.trim();
    }
    if (songName.trim().isNotEmpty) {
      return songName.trim();
    }
    return id.trim().isNotEmpty ? id.trim() : 'Vidéo sans titre';
  }

  String get effectiveUrl {
    if (resolvedUrl != null && resolvedUrl!.isNotEmpty) {
      return resolvedUrl!;
    }
    if (videoUrl.isNotEmpty) {
      return videoUrl;
    }
    if (sources.isNotEmpty) {
      return sources.first.url;
    }
    return '';
  }

  bool get hasMultipleMp4Sources {
    final contract = playback;
    if (contract != null) {
      return contract.hasMultipleMp4Sources;
    }
    return sources.where((source) => source.isMp4).length > 1;
  }

  String get normalizedModerationStatus {
    final rawModeration = moderationStatus.trim().toLowerCase();
    final rawStatus = status.trim().toLowerCase();

    if (rawModeration == 'approved' ||
        rawModeration == 'approve' ||
        rawModeration == 'validee' ||
        rawModeration == 'validée') {
      return 'approved';
    }
    if (rawModeration == 'pending' ||
        rawModeration == 'under_review' ||
        rawModeration == 'review' ||
        rawModeration == 'en_attente') {
      return 'pending';
    }
    if (rawModeration == 'rejected' ||
        rawModeration == 'reject' ||
        rawModeration == 'refusee' ||
        rawModeration == 'refusée') {
      return 'rejected';
    }
    if (rawModeration == 'hidden' || rawModeration == 'removed') {
      return rawModeration;
    }
    if (rawStatus == 'under_review' || rawStatus == 'processing') {
      return 'pending';
    }
    if (rawStatus == 'ready') {
      return 'approved';
    }
    if (rawStatus == 'hidden' ||
        rawStatus == 'removed' ||
        rawStatus == 'rejected') {
      return rawStatus;
    }
    return rawModeration.isNotEmpty ? rawModeration : rawStatus;
  }

  bool get isPendingReview => normalizedModerationStatus == 'pending';

  bool get isRejected => normalizedModerationStatus == 'rejected';

  bool get isApproved =>
      status.trim().toLowerCase() == 'ready' &&
      normalizedModerationStatus == 'approved' &&
      (uploadPolicyVersion < 2 || readyForReview);

  bool get isApprovedPublic =>
      isApproved &&
      (publicFeedVisible ??
          (uploadPolicyVersion < 2 &&
              (normalizedModerationStatus == 'approved' ||
                  visibility == 'public' ||
                  isPublic)));

  String get audienceLabel => isApprovedPublic
      ? 'Visible'
      : isApproved
      ? 'Diffusion restreinte'
      : 'Non publique';

  /// Si la vidéo a été déposée par un club sur un de ses joueurs.
  bool get isClubUpload => playerUid.isNotEmpty && playerUid != uid;

  /// Si l'optimisation a échoué et ne se terminera jamais toute seule.
  ///
  /// `status == 'error'` est le signal du dépôt mobile — posé aussi bien par
  /// `reapAbandonedUploadSessions` (un dépôt jamais finalisé, connexion
  /// coupée ou application fermée, repéré après trois heures sans
  /// changement) que par les refus `file_too_large` et
  /// `invalid_file_format` au moment du dépôt. Distinct de
  /// `!optimized` tout court : une vidéo qui vient d'être déposée est aussi
  /// `!optimized`, et la confondre avec un échec afficherait « optimisation
  /// en cours » indéfiniment sur un dépôt que personne ne traitera jamais.
  bool get optimizationFailed => status == 'error';

  /// La raison de l'échec, telle qu'un opérateur la lit.
  String get optimizationErrorLabel {
    switch (optimizationError) {
      case 'abandoned_upload_timeout':
        return 'Dépôt abandonné : connexion coupée ou application fermée '
            'avant la fin de l’envoi.';
      case 'file_too_large':
        return 'Fichier trop volumineux pour être optimisé.';
      case 'invalid_file_format':
        return 'Ce fichier n’est pas un MP4 valide.';
      default:
        return 'Échec de l’optimisation.';
    }
  }

  /// Si le joueur montré a refusé la publication.
  ///
  /// Un refus ne supprime pas la vidéo : il retire la demande et la laisse en
  /// modération avec le refus inscrit. Supprimer donnerait au joueur un moyen
  /// d'effacer une pièce d'un litige en cours, et son refus suffit à ce que
  /// rien ne soit publié.
  bool get playerRefusedPublication =>
      playerConsentRequired && playerConsentDecision == 'refused';

  /// Si la publication attend encore une réponse du joueur montré.
  bool get awaitsPlayerConsent =>
      playerConsentRequired &&
      playerConsentAt == null &&
      !playerRefusedPublication;

  /// Si le serveur refuserait une approbation en l'état.
  ///
  /// Miroir exact de la garde de `adminSetVideoStatus`
  /// (`functions/src/admin_content_actions.ts`) :
  /// `playerConsentRequired == true && playerConsentAt == null`. Les deux
  /// doivent lire la même chose, sinon l'écran propose une décision que le
  /// serveur refuse, et l'opérateur conclut à une panne.
  bool get approvalBlockedByPlayerConsent =>
      playerConsentRequired && playerConsentAt == null;

  /// L'état du consentement, tel qu'un opérateur le lit.
  String get playerConsentLabel {
    if (!playerConsentRequired) return 'Sans objet';
    if (playerRefusedPublication) return 'Refusée par le joueur';
    if (playerConsentAt != null) return 'Acceptée par le joueur';
    return 'En attente du joueur';
  }

  String get moderationLabel {
    switch (normalizedModerationStatus) {
      case 'approved':
        return 'Approuvée';
      case 'pending':
        return 'En attente';
      case 'rejected':
        return 'Refusée';
      case 'hidden':
        return 'Masquée';
      case 'removed':
        return 'Supprimée';
      default:
        return normalizedModerationStatus.isEmpty
            ? 'Non défini'
            : normalizedModerationStatus;
    }
  }
}
