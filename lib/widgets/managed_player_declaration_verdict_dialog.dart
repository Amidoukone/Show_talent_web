import 'package:flutter/material.dart';

import '../models/managed_player_declaration.dart';
import '../models/player_club_link.dart' show describeClubLinkFacts;
import '../models/player_football_profile.dart';
import '../models/user.dart';
import '../theme/admin_theme.dart';
import '../theme/admin_type.dart';
import '../utils/admin_date_format.dart';

/// Ce que l'opérateur a décidé sur une déclaration de joueur géré.
class ManagedPlayerDeclarationVerdict {
  const ManagedPlayerDeclarationVerdict.approve({this.guardianConsent})
    : approved = true,
      rejectionReason = null;

  const ManagedPlayerDeclarationVerdict.reject({required this.rejectionReason})
    : approved = false,
      guardianConsent = null;

  /// Si la déclaration est retenue.
  final bool approved;

  /// Accord parental consigné par l'administration, envoyé seulement quand
  /// le joueur est mineur et n'a encore aucun accord approuvé.
  final Map<String, dynamic>? guardianConsent;

  /// Motif du refus, obligatoire pour refuser.
  final String? rejectionReason;
}

/// Approuve ou refuse la déclaration d'un joueur géré.
///
/// **Pour un mineur jamais encore approuvé, approuver exige l'accord
/// parental**, au même format que partout ailleurs dans ce portail
/// (`validateGuardianConsent` côté serveur). Ce n'est pas une formalité
/// ajoutée ici : c'est le point de contrôle qui remplace la case qu'une
/// structure n'a jamais le droit de s'auto-attester. La structure reste
/// responsable d'avoir obtenu cet accord — son accord signé avec Adfoot l'y
/// engage — mais c'est l'administration qui le consigne, de façon
/// structurée, horodatée et imputable.
///
/// Si la fiche du joueur n'a pas pu être lue, approuver est désarmé : sans
/// elle, impossible de savoir s'il est mineur, donc impossible de savoir si
/// un accord parental manque.
class ManagedPlayerDeclarationVerdictDialog extends StatefulWidget {
  const ManagedPlayerDeclarationVerdictDialog({
    required this.declaration,
    required this.player,
    super.key,
  });

  final ManagedPlayerDeclaration declaration;

  /// `null` quand la fiche n'a pas pu être lue.
  final AppUser? player;

  @override
  State<ManagedPlayerDeclarationVerdictDialog> createState() =>
      _ManagedPlayerDeclarationVerdictDialogState();
}

class _ManagedPlayerDeclarationVerdictDialogState
    extends State<ManagedPlayerDeclarationVerdictDialog> {
  late final TextEditingController _rejectionReasonController;
  late final TextEditingController _guardianNameController;
  late final TextEditingController _guardianEvidenceController;

  bool _rejecting = false;
  String _guardianRelationship = 'parent';
  String _guardianConsentMethod = 'oral_confirmation';
  bool _guardianMediaAllowed = false;
  bool _publicVideosAllowed = false;
  bool _guardianConsentConfirmed = false;

  ManagedPlayerDeclaration get _declaration => widget.declaration;
  AppUser? get _player => widget.player;

  /// Si approuver exige un accord parental.
  ///
  /// `null` tant que la fiche n'a pas été lue : dans ce cas, approuver reste
  /// désarmé plutôt que de supposer une réponse dans un sens ou l'autre.
  bool? get _requiresGuardianConsent {
    final player = _player;
    if (player == null) return null;
    // Même condition que côté serveur (reviewManagedPlayerDeclaration) et
    // que partout ailleurs dans ce portail : voir AppUser.awaitsGuardianConsent.
    return player.awaitsGuardianConsent;
  }

  @override
  void initState() {
    super.initState();
    _rejectionReasonController = TextEditingController(text: _missingFacts);
    _guardianNameController = TextEditingController();
    _guardianEvidenceController = TextEditingController();
  }

  @override
  void dispose() {
    _rejectionReasonController.dispose();
    _guardianNameController.dispose();
    _guardianEvidenceController.dispose();
    super.dispose();
  }

  Map<String, dynamic> _guardianConsentPayload() => <String, dynamic>{
    'guardianName': _guardianNameController.text.trim(),
    'relationship': _guardianRelationship,
    'method': _guardianConsentMethod,
    'evidenceReference': _guardianEvidenceController.text.trim(),
    'mediaAllowed': _guardianMediaAllowed,
    'publicVideosAllowed': _guardianMediaAllowed && _publicVideosAllowed,
    'confirmed': _guardianConsentConfirmed,
  };

  bool get _hasValidGuardianConsent =>
      _guardianNameController.text.trim().length >= 2 &&
      _guardianConsentConfirmed;

  // Les anciennes corrections ne contiennent parfois que le champ modifié.
  String? get _missingFacts {
    final player = _player;
    if (player == null) return null;
    final facts = PlayerFootballProfile.fromUserMap(_declaration.declaredFacts);
    final missing = [
      if (facts.positions.isEmpty && player.football.positions.isEmpty)
        'un poste',
      if (facts.nationalities.isEmpty && player.football.nationalities.isEmpty)
        'une nationalité',
    ];
    if (missing.isEmpty) return null;
    return 'Ajoutez ${missing.join(' et ')} dans Joueurs gérés, puis renvoyez la fiche.';
  }

  bool get _canSubmit {
    if (_rejecting) {
      return _rejectionReasonController.text.trim().isNotEmpty;
    }

    final requires = _requiresGuardianConsent;
    if (requires == null || _missingFacts != null) return false;
    if (!requires) return true;
    return _hasValidGuardianConsent;
  }

  void _submit() {
    if (_rejecting) {
      Navigator.of(context).pop(
        ManagedPlayerDeclarationVerdict.reject(
          rejectionReason: _rejectionReasonController.text.trim(),
        ),
      );
      return;
    }

    Navigator.of(context).pop(
      ManagedPlayerDeclarationVerdict.approve(
        guardianConsent: (_requiresGuardianConsent ?? false)
            ? _guardianConsentPayload()
            : null,
      ),
    );
  }

  Widget _caption(String text, {Color? color}) {
    return Text(
      text,
      style: AdminType.caption.copyWith(
        color: color ?? AdminTheme.textSecondary,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final declaredFacts = describeClubLinkFacts(_declaration.declaredFacts);
    final requires = _requiresGuardianConsent;

    return AlertDialog(
      title: Text(
        'Examen de la déclaration'
        '${_declaration.managedPlayerNom == null ? '' : ' - ${_declaration.managedPlayerNom}'}',
      ),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _caption(
                _declaration.declaredAt == null
                    ? 'Déclarée sans date lisible.'
                    : 'Déclarée le '
                          '${formatAdminDateTime(_declaration.declaredAt!)}.',
              ),
              const SizedBox(height: AdminTheme.space2),
              Text(
                'Faits déclarés par la structure',
                style: AdminType.labelStrong,
              ),
              const SizedBox(height: AdminTheme.space1),
              SelectableText(
                declaredFacts.isEmpty
                    ? 'Aucun fait sportif déclaré.'
                    : declaredFacts,
                style: AdminType.prose.copyWith(
                  color: declaredFacts.isEmpty
                      ? AdminTheme.textMuted
                      : AdminTheme.textSecondary,
                ),
              ),
              const SizedBox(height: AdminTheme.space4),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment<bool>(value: false, label: Text('Approuver')),
                  ButtonSegment<bool>(value: true, label: Text('Refuser')),
                ],
                selected: {_rejecting},
                onSelectionChanged: (selection) {
                  setState(() => _rejecting = selection.first);
                },
              ),
              const SizedBox(height: AdminTheme.space4),
              if (_rejecting) ...[
                _caption(
                  'Refuser ne touche à rien d’autre que cette déclaration : '
                  'la structure peut en soumettre une nouvelle.',
                ),
                const SizedBox(height: AdminTheme.space3),
                TextField(
                  controller: _rejectionReasonController,
                  maxLines: 3,
                  maxLength: ManagedPlayerDeclaration.maxRejectionReasonLength,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Motif transmis à la structure',
                    hintText: 'Faits incohérents, pièce manquante…',
                    border: const OutlineInputBorder(),
                    errorText: _rejectionReasonController.text.trim().isEmpty
                        ? 'Un motif est requis pour refuser une déclaration.'
                        : null,
                  ),
                ),
              ] else if (_missingFacts != null) ...[
                _caption(
                  'Fiche incomplète. Choisissez « Refuser » pour transmettre la demande de correction au club.',
                  color: AdminTheme.danger,
                ),
                _caption(_missingFacts!),
              ] else if (requires == null) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      size: 16,
                      color: AdminTheme.danger,
                    ),
                    const SizedBox(width: AdminTheme.space2),
                    Expanded(
                      child: _caption(
                        'La fiche de ce joueur n’a pas pu être lue : '
                        'impossible de savoir s’il est mineur, donc '
                        'impossible d’approuver en toute sûreté.',
                        color: AdminTheme.danger,
                      ),
                    ),
                  ],
                ),
              ] else ...[
                if (requires) ...[
                  Text(
                    'Accord parental à consigner',
                    style: AdminType.labelStrong,
                  ),
                  const SizedBox(height: AdminTheme.space1),
                  _caption(
                    'Ce joueur est mineur et n’a encore aucun accord '
                    'approuvé. La structure est tenue par son accord signé '
                    'd’avoir recueilli celui des parents — ce que vous '
                    'consignez ici, ce n’est pas une case que la structure '
                    'aurait cochée elle-même.',
                  ),
                  const SizedBox(height: AdminTheme.space3),
                  TextField(
                    controller: _guardianNameController,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Nom du représentant légal',
                    ),
                  ),
                  const SizedBox(height: AdminTheme.space3),
                  DropdownButtonFormField<String>(
                    initialValue: _guardianRelationship,
                    decoration: const InputDecoration(
                      labelText: 'Lien avec le joueur',
                    ),
                    items: const [
                      DropdownMenuItem(value: 'parent', child: Text('Parent')),
                      DropdownMenuItem(
                        value: 'legal_guardian',
                        child: Text('Tuteur légal'),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _guardianRelationship = value);
                      }
                    },
                  ),
                  const SizedBox(height: AdminTheme.space3),
                  DropdownButtonFormField<String>(
                    initialValue: _guardianConsentMethod,
                    decoration: const InputDecoration(
                      labelText: 'Mode de consentement vérifié',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'oral_confirmation',
                        child: Text('Accord oral / téléphone'),
                      ),
                      DropdownMenuItem(
                        value: 'written_confirmation',
                        child: Text('Accord écrit'),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _guardianConsentMethod = value);
                      }
                    },
                  ),
                  const SizedBox(height: AdminTheme.space3),
                  TextField(
                    controller: _guardianEvidenceController,
                    decoration: const InputDecoration(
                      labelText: 'Référence ou note de suivi (facultatif)',
                    ),
                  ),
                  const SizedBox(height: AdminTheme.space2),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _guardianMediaAllowed,
                    title: const Text(
                      'Le représentant autorise la publication des photos, '
                      'vidéos et CV sur la fiche ; les vidéos restent soumises '
                      'à modération.',
                    ),
                    onChanged: (value) => setState(() {
                      _guardianMediaAllowed = value ?? false;
                      if (!_guardianMediaAllowed) _publicVideosAllowed = false;
                    }),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _publicVideosAllowed,
                    title: const Text(
                      'Accord distinct de diffusion publique des vidéos',
                    ),
                    subtitle: const Text(
                      'Le parent ou tuteur autorise explicitement la diffusion des vidéos validées, existantes et futures, dans le fil public et par lien, même sans connexion. La fiche reste réservée aux recruteurs et clubs vérifiés.',
                    ),
                    onChanged: _guardianMediaAllowed
                        ? (value) => setState(
                            () => _publicVideosAllowed = value ?? false,
                          )
                        : null,
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _guardianConsentConfirmed,
                    title: const Text(
                      'J’atteste avoir vérifié auprès de la structure '
                      'l’accord du représentant légal, et je le consigne ici.',
                    ),
                    onChanged: (value) => setState(
                      () => _guardianConsentConfirmed = value ?? false,
                    ),
                  ),
                ] else
                  _caption(
                    'Ce joueur n’est pas mineur, ou son accord parental est '
                    'déjà approuvé : approuver publie directement les faits '
                    'déclarés.',
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: _canSubmit ? _submit : null,
          child: Text(_rejecting ? 'Refuser' : 'Approuver'),
        ),
      ],
    );
  }
}
