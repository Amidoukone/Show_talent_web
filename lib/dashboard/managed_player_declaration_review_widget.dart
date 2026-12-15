import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../controller/managed_player_declaration_controller.dart';
import '../controller/user_controller.dart';
import '../models/managed_player_declaration.dart';
import '../models/player_club_link.dart' show describeClubLinkFacts;
import '../models/user.dart';
import '../theme/admin_theme.dart';
import '../theme/admin_type.dart';
import '../utils/admin_date_format.dart';
import '../utils/admin_pagination.dart';
import '../widgets/admin_detail_panel.dart';
import '../widgets/admin_feedback.dart';
import '../widgets/admin_page.dart';
import '../widgets/admin_table.dart';
import '../widgets/admin_ui.dart';
import '../widgets/managed_player_declaration_verdict_dialog.dart';

/// La file des déclarations de joueurs gérés à examiner.
///
/// Un club habilité peut déclarer un joueur sans compte propre, mais rien
/// dans ce qu'il saisit ne touche la fiche publique avant cet examen : les
/// faits vivent en quarantaine dans `managed_player_declarations`, exactement
/// comme `player_club_links` le fait pour un rattachement. Sans cet écran,
/// une déclaration attend indéfiniment et le joueur géré n'a jamais de
/// profil publié.
class ManagedPlayerDeclarationReviewWidget extends StatefulWidget {
  const ManagedPlayerDeclarationReviewWidget({
    super.key,
    this.controller,
    this.userController,
  });

  /// Injectables pour les tests, résolus depuis GetX en production.
  final ManagedPlayerDeclarationController? controller;
  final UserController? userController;

  @override
  State<ManagedPlayerDeclarationReviewWidget> createState() =>
      _ManagedPlayerDeclarationReviewWidgetState();
}

class _ManagedPlayerDeclarationReviewWidgetState
    extends State<ManagedPlayerDeclarationReviewWidget> {
  static const int _rowsPerPage = 25;

  /// Largeur en deçà de laquelle le tableau défile horizontalement.
  static const double _tableMinWidth = 980;

  /// Ancienneté à partir de laquelle une déclaration est signalée en retard.
  static const Duration _staleAfter = Duration(days: 7);

  late final ManagedPlayerDeclarationController _controller;
  late final UserController _userController;
  final TextEditingController _searchController = TextEditingController();

  String _searchQuery = '';
  int _currentPage = 0;

  /// Déclaration dont une action est en vol, pour désarmer sa ligne.
  String? _actionId;
  String? _selectedId;

  @override
  void initState() {
    super.initState();
    _controller =
        widget.controller ?? Get.find<ManagedPlayerDeclarationController>();
    _userController = widget.userController ?? Get.find<UserController>();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _isCompactLayout(BuildContext context) =>
      MediaQuery.sizeOf(context).width < AdminTheme.breakpointCompact;

  void _clearSearch() {
    setState(() {
      _searchQuery = '';
      _currentPage = 0;
      _searchController.clear();
    });
  }

  /// `uid -> nom`, mémoïsé pour la durée d'une passe de construction. Voir
  /// `ClubLinkExceptionsWidget._accountLabel` pour la même construction.
  Map<String, String>? _accountNamesByUid;

  String _clubLabel(ManagedPlayerDeclaration declaration) {
    final uid = declaration.clubUid;
    if (uid.isEmpty) return 'Identifiant absent';
    final names = _accountNamesByUid ??= {
      for (final user in _userController.userList) user.uid: user.nom,
    };
    final name = names[uid]?.trim();
    if (name != null && name.isNotEmpty && name != 'Nom inconnu') return name;
    return uid;
  }

  String _playerLabel(ManagedPlayerDeclaration declaration) {
    final nom = declaration.managedPlayerNom;
    if (nom != null && nom.isNotEmpty) return nom;
    return declaration.managedPlayerUid.isEmpty
        ? 'Identifiant absent'
        : declaration.managedPlayerUid;
  }

  String _waitingLabel(ManagedPlayerDeclaration declaration) {
    final declaredAt = declaration.declaredAt;
    if (declaredAt == null) return 'inconnue';

    final waited = DateTime.now().difference(declaredAt);
    if (waited.inDays >= 1) return '${waited.inDays} j';
    if (waited.inHours >= 1) return '${waited.inHours} h';
    return '< 1 h';
  }

  bool _isStale(ManagedPlayerDeclaration declaration) {
    final declaredAt = declaration.declaredAt;
    if (declaredAt == null) return true;
    return DateTime.now().difference(declaredAt) >= _staleAfter;
  }

  Future<void> _reviewDeclaration(ManagedPlayerDeclaration declaration) async {
    setState(() => _actionId = declaration.id);

    // Une erreur de lecture (réseau, droits) doit retomber sur le même état
    // que « fiche introuvable » — jamais laisser la ligne bloquée en
    // « Examen… » : sans ce filet, une exception ici ne serait rattrapée par
    // personne et désarmerait la ligne pour le reste de la session.
    AppUser? player;
    try {
      player = await _controller.fetchManagedPlayer(
        declaration.managedPlayerUid,
      );
    } catch (error) {
      debugPrint('Lecture du joueur géré impossible : $error');
      player = null;
    }

    if (!mounted) return;
    setState(() => _actionId = null);

    final verdict = await showDialog<ManagedPlayerDeclarationVerdict>(
      context: context,
      builder: (context) => ManagedPlayerDeclarationVerdictDialog(
        declaration: declaration,
        player: player,
      ),
    );

    if (verdict == null || !mounted) return;

    // La structure peut archiver ce joueur pendant que la boîte de dialogue
    // est ouverte : `declaration` est capturée au moment du clic sur
    // « Examiner » et ne se met pas à jour avec le flux temps réel du
    // contrôleur. Sans cette relecture, approuver republierait les faits —
    // et réactiverait un mineur jamais encore approuvé — sur un joueur que
    // la structure a entre-temps cessé de gérer. Refuser reste sûr dans
    // tous les cas : voir le commentaire de _archivedTooltip.
    if (verdict.approved) {
      final stillApprovable = _controller.pendingDeclarations.any(
        (item) => item.id == declaration.id && !item.archived,
      );
      if (!stillApprovable) {
        setState(() => _actionId = null);
        showAdminFeedback(
          title: 'Approbation impossible',
          message:
              'La structure a retiré ce joueur de sa gestion pendant '
              'l’examen : cette déclaration ne peut plus être approuvée.',
          tone: AdminBannerTone.danger,
          position: SnackPosition.BOTTOM,
        );
        return;
      }
    }

    setState(() => _actionId = declaration.id);

    final response = await _controller.reviewDeclaration(
      declarationId: declaration.id,
      decision: verdict.approved
          ? ManagedPlayerDeclaration.decisionApprove
          : ManagedPlayerDeclaration.decisionReject,
      rejectionReason: verdict.rejectionReason,
      guardianConsent: verdict.guardianConsent,
    );

    if (!mounted) return;
    setState(() {
      _actionId = null;
      if (response.success && _selectedId == declaration.id) {
        _selectedId = null;
      }
    });

    showAdminFeedback(
      title: response.success
          ? (verdict.approved ? 'Déclaration approuvée' : 'Déclaration refusée')
          : 'Examen impossible',
      message: response.success
          ? (verdict.approved
                ? '${_playerLabel(declaration)} est désormais publié sur la '
                      'fiche gérée par ${_clubLabel(declaration)}.'
                : 'La déclaration de ${_clubLabel(declaration)} pour '
                      '${_playerLabel(declaration)} est refusée.')
          : (response.message.trim().isNotEmpty
                ? response.message
                : 'Examen de la déclaration impossible pour le moment.'),
      tone: response.success ? AdminBannerTone.success : AdminBannerTone.danger,
      position: SnackPosition.BOTTOM,
    );
  }

  // Rien ne garantit côté serveur que le statut d'une déclaration change
  // quand la structure archive le joueur concerné pendant qu'elle est encore
  // en attente d'examen (archiveManagedPlayer ne touche que le document
  // joueur et le marqueur `managedPlayerArchived` de la déclaration, jamais
  // son `status`) : sans ce garde-fou, approuver republierait les faits —
  // et, pour un mineur jamais approuvé, réactiverait authDisabled/estActif —
  // sur un joueur que la structure a déjà cessé de gérer.
  String? _archivedTooltip(ManagedPlayerDeclaration declaration) =>
      declaration.archived
      ? 'La structure a retiré ce joueur de sa gestion : cette déclaration '
            'ne peut plus être examinée.'
      : null;

  AdminRowActions _buildRowActions(ManagedPlayerDeclaration declaration) {
    final blockedReason = _archivedTooltip(declaration);
    return AdminRowActions(
      busy: _actionId == declaration.id,
      busyLabel: 'Examen…',
      primary: [
        AdminRowAction(
          icon: Icons.gavel_rounded,
          label: blockedReason ?? 'Examiner',
          color: AdminTheme.success,
          onPressed: blockedReason != null
              ? null
              : () => _reviewDeclaration(declaration),
        ),
      ],
    );
  }

  Widget _buildDeclarationCard(ManagedPlayerDeclaration declaration) {
    return AdminDataCard(
      onTap: () => setState(() => _selectedId = declaration.id),
      title: Text(_playerLabel(declaration), style: AdminType.bodyStrong),
      subtitle: Text(_clubLabel(declaration), style: AdminType.caption),
      trailing: AdminPill(
        label: declaration.archived
            ? 'Retiré par la structure'
            : _waitingLabel(declaration),
        color: declaration.archived
            ? AdminTheme.danger
            : (_isStale(declaration) ? AdminTheme.warning : AdminTheme.cyan),
      ),
      fields: [
        AdminDataCardField(
          label: 'Déclarée le',
          value: Text(
            declaration.declaredAt == null
                ? 'Date illisible'
                : formatAdminDateTime(declaration.declaredAt!),
          ),
        ),
        AdminDataCardField(
          label: 'Accord invoqué',
          value: Text(declaration.declaredUnderAgreementRef ?? 'Aucun'),
        ),
      ],
      actions: _buildRowActions(declaration),
    );
  }

  Widget _buildDetailPanel(
    ManagedPlayerDeclaration declaration,
    List<ManagedPlayerDeclaration> queue,
  ) {
    final index = queue.indexWhere((item) => item.id == declaration.id);
    final declaredFacts = describeClubLinkFacts(declaration.declaredFacts);

    return AdminDetailPanel(
      title: _playerLabel(declaration),
      subtitle: _clubLabel(declaration),
      position: index < 0 ? null : '${index + 1} / ${queue.length}',
      onPrevious: index > 0
          ? () => setState(() => _selectedId = queue[index - 1].id)
          : null,
      onNext: index >= 0 && index < queue.length - 1
          ? () => setState(() => _selectedId = queue[index + 1].id)
          : null,
      onClose: () => setState(() => _selectedId = null),
      actions: [
        ElevatedButton(
          onPressed: _actionId == declaration.id || declaration.archived
              ? null
              : () => _reviewDeclaration(declaration),
          child: const Text('Examiner'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (declaration.archived)
            AdminDetailSection(
              title: 'Joueur retiré par la structure',
              children: [
                Text(
                  _archivedTooltip(declaration) ?? '',
                  style: AdminType.prose.copyWith(color: AdminTheme.danger),
                ),
              ],
            ),
          AdminDetailSection(
            title: 'Déclaration',
            children: [
              AdminDetailField(label: 'État', value: declaration.statusLabel),
              AdminDetailField(
                label: 'Déclarée le',
                value: declaration.declaredAt == null
                    ? ''
                    : formatAdminDateTime(declaration.declaredAt!),
              ),
              AdminDetailField(
                label: 'Accord invoqué',
                value: declaration.declaredUnderAgreementRef ?? '',
              ),
              AdminDetailField(
                label: 'Identifiant joueur',
                value: declaration.managedPlayerUid,
              ),
              AdminDetailField(
                label: 'Identifiant déclaration',
                value: declaration.id,
              ),
            ],
          ),
          AdminDetailSection(
            title: 'Faits déclarés par la structure',
            children: [
              SelectableText(
                declaredFacts.isEmpty
                    ? 'La structure n’a déclaré aucun fait sportif.'
                    : declaredFacts,
                style: AdminType.prose.copyWith(
                  color: declaredFacts.isEmpty
                      ? AdminTheme.textMuted
                      : AdminTheme.textSecondary,
                ),
              ),
            ],
          ),
          AdminDetailSection(
            title: 'Ce qu’un verdict change',
            children: [
              Text(
                'Approuver publie les faits déclarés sur la fiche du joueur '
                'géré. Pour un mineur jamais encore approuvé, l’examen exige '
                'l’accord parental au même format que partout ailleurs dans '
                'ce portail — ce n’est jamais la structure qui l’atteste '
                'elle-même.\n\n'
                'Refuser ne touche à rien d’autre que cette déclaration : la '
                'structure peut en soumettre une nouvelle.',
                style: AdminType.prose.copyWith(
                  color: AdminTheme.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final compact = _isCompactLayout(context);

    final toolbar = AdminToolbar(
      filters: [
        AdminSearchField(
          controller: _searchController,
          hintText: 'Rechercher un joueur, une structure ou un accord',
          onChanged: (value) {
            setState(() {
              _searchQuery = value.trim().toLowerCase();
              _currentPage = 0;
            });
          },
        ),
      ],
      trailing: [
        IconButton(
          onPressed: _searchQuery.isEmpty ? null : _clearSearch,
          icon: const Icon(Icons.filter_alt_off_rounded, size: 17),
          tooltip: 'Effacer la recherche',
        ),
        IconButton(
          onPressed: _controller.refreshDeclarations,
          icon: const Icon(Icons.refresh_rounded, size: 17),
          tooltip: 'Recharger la file',
        ),
      ],
    );

    return Obx(() {
      // Invalide le cache des noms de compte à chaque reconstruction, comme
      // ClubLinkExceptionsWidget.
      _accountNamesByUid = null;

      if (_controller.isLoading.value) {
        return const AdminLoadingState(message: 'Chargement des déclarations…');
      }

      final loadError = _controller.lastError.value;
      if (loadError.isNotEmpty) {
        return AdminEmptyState(
          title: 'Chargement incomplet',
          message: loadError,
          icon: Icons.error_outline_rounded,
          actionLabel: 'Réessayer',
          actionIcon: Icons.refresh_rounded,
          onAction: _controller.refreshDeclarations,
        );
      }

      final allDeclarations = _controller.pendingDeclarations;
      final filtered = allDeclarations.where((declaration) {
        if (_searchQuery.isEmpty) return true;
        return [
          _playerLabel(declaration),
          declaration.managedPlayerUid,
          _clubLabel(declaration),
          declaration.clubUid,
          declaration.declaredUnderAgreementRef,
        ].whereType<String>().any(
          (value) => value.toLowerCase().contains(_searchQuery),
        );
      }).toList();

      final page = paginateAdminList(
        filtered: filtered,
        currentPage: _currentPage,
        rowsPerPage: _rowsPerPage,
      );
      final totalPages = page.totalPages;
      final safePage = page.safePage;
      final startIndex = page.startIndex;
      final endIndex = page.endIndex;
      final displayed = page.items;

      final staleCount = allDeclarations
          .where((declaration) => _isStale(declaration))
          .length;

      final unreadable = _controller.unreadableDeclarations.value;
      final stats = AdminStatStrip(
        stats: [
          AdminStat(
            label: 'en attente',
            value: '${allDeclarations.length + unreadable}',
          ),
          if (unreadable > 0)
            AdminStat(
              label: 'dossiers illisibles',
              value: '$unreadable',
              tone: AdminTheme.warning,
            ),
          AdminStat(
            label: 'depuis plus de 7 jours',
            value: '$staleCount',
            tone: staleCount > 0 ? AdminTheme.warning : null,
          ),
        ],
      );

      final Widget body;
      if (filtered.isEmpty && _controller.hasMore.value) {
        body = AdminEmptyState(
          title: 'Aucun résultat parmi les déclarations chargées',
          message: 'D’autres déclarations restent à charger.',
          icon: Icons.search,
          actionLabel: 'Charger les déclarations suivantes',
          onAction: _controller.loadMoreDeclarations,
        );
      } else if (allDeclarations.isEmpty && unreadable > 0) {
        body = AdminEmptyState(
          title: 'Déclarations en attente illisibles',
          message:
              'Les données de ces déclarations ne permettent pas leur examen.',
          icon: Icons.error_outline,
          actionLabel: 'Recharger',
          onAction: _controller.refreshDeclarations,
        );
      } else if (filtered.isEmpty) {
        body = allDeclarations.isEmpty
            ? AdminEmptyState(
                title: 'Aucune déclaration à examiner',
                message:
                    'Aucune structure n’a de joueur géré en attente '
                    'd’examen.',
                icon: Icons.task_alt_rounded,
                actionLabel: 'Recharger',
                actionIcon: Icons.refresh_rounded,
                onAction: _controller.refreshDeclarations,
              )
            : AdminEmptyState(
                title: 'Aucune déclaration dans cette vue',
                message: 'Aucune déclaration ne correspond à cette recherche.',
                icon: Icons.filter_alt_off_outlined,
                actionLabel: 'Effacer la recherche',
                actionIcon: Icons.filter_alt_off_rounded,
                onAction: _clearSearch,
              );
      } else if (compact) {
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final declaration in displayed) ...[
              _buildDeclarationCard(declaration),
              const SizedBox(height: AdminTheme.space2),
            ],
          ],
        );
      } else {
        body = AdminTable(
          minWidth: _tableMinWidth,
          columns: const [
            AdminColumn(label: 'Joueur géré', flex: 3),
            AdminColumn(label: 'Structure déclarante', flex: 3),
            AdminColumn(label: 'Accord invoqué', flex: 3),
            AdminColumn(label: 'Depuis', width: 110),
            AdminColumn(label: '', width: 110, alignRight: true),
          ],
          rowCount: displayed.length,
          rowKey: (index) => ValueKey(displayed[index].id),
          selectedRow: _selectedId == null
              ? null
              : displayed.indexWhere((item) => item.id == _selectedId),
          onRowTap: (index) =>
              setState(() => _selectedId = displayed[index].id),
          cellsBuilder: (index) {
            final declaration = displayed[index];

            return [
              AdminCellIdentity(
                title: _playerLabel(declaration),
                subtitle: declaration.managedPlayerUid,
              ),
              AdminCellIdentity(title: _clubLabel(declaration)),
              Text(
                declaration.declaredUnderAgreementRef ?? 'Aucun',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                declaration.archived
                    ? 'Retiré par la structure'
                    : _waitingLabel(declaration),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AdminType.label.copyWith(
                  color: declaration.archived
                      ? AdminTheme.danger
                      : (_isStale(declaration)
                            ? AdminTheme.warning
                            : AdminTheme.textSecondary),
                ),
              ),
              _buildRowActions(declaration),
            ];
          },
        );
      }

      final selected = _selectedId == null
          ? null
          : filtered
                .where((declaration) => declaration.id == _selectedId)
                .firstOrNull;

      return AdminWorkspace(
        compact: compact,
        bodyMinWidth: _tableMinWidth,
        toolbar: toolbar,
        stats: stats,
        body: body,
        detail: selected == null ? null : _buildDetailPanel(selected, filtered),
        footer: filtered.isEmpty
            ? null
            : AdminListFooter(
                rangeStart: startIndex + 1,
                rangeEnd: endIndex,
                filteredCount: filtered.length,
                currentPage: safePage,
                totalPages: totalPages,
                itemLabel: 'déclarations',
                hasMore: _controller.hasMore.value,
                searchLimited:
                    _controller.hasMore.value && _searchQuery.isNotEmpty,
                onLoadMore: _controller.loadMoreDeclarations,
                onPrevious: safePage > 0
                    ? () => setState(() => _currentPage = safePage - 1)
                    : null,
                onNext: safePage < totalPages - 1
                    ? () => setState(() => _currentPage = safePage + 1)
                    : null,
              ),
      );
    });
  }
}
