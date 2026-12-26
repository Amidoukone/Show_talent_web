import 'package:flutter/material.dart';

import '../config/app_environment.dart';
import '../models/club_enrollment.dart';
import '../models/user.dart';
import '../services/admin_document_service.dart';
import '../theme/admin_theme.dart';
import '../theme/admin_type.dart';
import '../utils/admin_date_format.dart';
import 'admin_document_panel.dart';
import 'admin_ui.dart';

/// Ce que l'administrateur a décidé sur l'habilitation d'un club.
class ClubEnrollmentDecision {
  const ClubEnrollmentDecision.grant({
    required this.agreementRef,
    required this.validUntil,
    required this.managedPlayerLimit,
  }) : revoke = false,
       reason = null;

  const ClubEnrollmentDecision.revoke({this.reason})
    : revoke = true,
      agreementRef = null,
      validUntil = null,
      managedPlayerLimit = null;

  /// Si la décision est un retrait.
  final bool revoke;

  /// Référence de l'accord signé, obligatoire pour accorder.
  final String? agreementRef;

  /// Terme de l'habilitation, obligatoire pour accorder.
  final DateTime? validUntil;

  /// Plafond de joueurs gérés (sans compte) que ce club peut déclarer,
  /// obligatoire pour accorder. Distinct du terme : un club peut rester
  /// habilité sans jamais pouvoir déclarer personne si ce plafond est à zéro.
  final int? managedPlayerLimit;

  /// Motif du retrait, consigné sur le club et sur ce qu'il a déclaré.
  final String? reason;
}

/// Accorde ou retire à un club le droit de déclarer ses joueurs.
///
/// Les deux décisions vivent dans le même dialogue parce qu'elles se posent au
/// même moment, devant la même ligne, mais elles ne passent pas par le même
/// appel : accorder écrit un droit, retirer traite en plus tout ce que le club
/// a déclaré pendant qu'il était habilité.
///
/// Le dialogue ne parle d'aucun montant, et c'est voulu : l'enrôlement ne
/// s'achète pas. L'abonnement professionnel a son propre dialogue.
///
/// **Le document de l'accord se dépose ici**, à côté de sa référence.
/// `storage.rules` réserve `clubAgreements/{clubUid}/` à l'administration dans
/// les deux sens : le club n'y accède pas, parce qu'un accord est un acte
/// signé entre deux parties et non une pièce que son propriétaire dépose. Il
/// en a son exemplaire, et l'application mobile n'en parle à personne.
class ClubEnrollmentDialog extends StatefulWidget {
  const ClubEnrollmentDialog({
    required this.user,
    this.documentService,
    this.picker,
    super.key,
  });

  final AppUser user;

  /// Injectable pour les tests.
  final AdminDocumentService? documentService;
  final AdminDocumentPicker? picker;

  @override
  State<ClubEnrollmentDialog> createState() => _ClubEnrollmentDialogState();
}

class _ClubEnrollmentDialogState extends State<ClubEnrollmentDialog> {
  late final TextEditingController _agreementController;
  late final TextEditingController _reasonController;
  late final TextEditingController _managedPlayerLimitController;
  late final AdminDocumentService _documentService;

  DateTime? _validUntil;
  bool _revoking = false;

  bool _busyOnDocument = false;

  AppUser get _user => widget.user;
  ClubEnrollment get _current => _user.clubEnrollment;

  @override
  void initState() {
    super.initState();
    _agreementController = TextEditingController(
      text: _current.agreementRef ?? '',
    );
    _reasonController = TextEditingController();
    _managedPlayerLimitController = TextEditingController(
      text: '${_current.managedPlayerLimit}',
    );
    _validUntil = _current.validUntil;
    _revoking = _user.clubEnrollmentRevocationPending;
    _documentService =
        widget.documentService ??
        (AppEnvironmentConfig.visualQaMode
            ? AdminDocumentService.visualQa()
            : AdminDocumentService());
  }

  @override
  void dispose() {
    _agreementController.dispose();
    _reasonController.dispose();
    _managedPlayerLimitController.dispose();
    super.dispose();
  }

  /// Le plafond saisi, ou `null` quand le champ n'est pas un entier valide.
  int? get _managedPlayerLimit =>
      int.tryParse(_managedPlayerLimitController.text.trim());

  Future<void> _pickValidUntil() async {
    final now = DateTime.now();
    final firstDate = DateTime(now.year, now.month, now.day + 1);
    // Deux jours de marge sur la limite du callable, comme pour les droits :
    // la date choisie est ramenée à 23h59, et un terme au dernier jour exact
    // serait refusé pour quelques heures de trop.
    final lastDate = now.add(
      ClubEnrollment.maxValidity - const Duration(days: 2),
    );
    final current = _validUntil;
    final initialDate = (current != null && current.isAfter(firstDate))
        ? (current.isBefore(lastDate) ? current : lastDate)
        : firstDate;

    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
      helpText: 'Terme de l’habilitation',
      cancelText: 'Annuler',
      confirmText: 'Valider',
    );

    if (picked == null || !mounted) return;

    setState(() {
      // Fin de journée : une habilitation « jusqu’au 12 » vaut tout le 12.
      _validUntil = DateTime(picked.year, picked.month, picked.day, 23, 59);
    });
  }

  bool get _canSubmit {
    if (_busyOnDocument) return false;
    if (_user.clubEnrollmentRevocationPending) return _revoking;
    if (_revoking) return _current.granted;
    final limit = _managedPlayerLimit;
    return _agreementController.text.trim().isNotEmpty &&
        _validUntil != null &&
        ClubEnrollment.isGrantDateValid(_validUntil!) &&
        limit != null &&
        ClubEnrollment.isManagedPlayerLimitValid(limit);
  }

  void _submit() {
    if (!_canSubmit) {
      setState(() {});
      return;
    }
    if (_revoking) {
      final reason = _reasonController.text.trim();
      Navigator.of(context).pop(
        ClubEnrollmentDecision.revoke(reason: reason.isEmpty ? null : reason),
      );
      return;
    }

    Navigator.of(context).pop(
      ClubEnrollmentDecision.grant(
        agreementRef: _agreementController.text.trim(),
        validUntil: _validUntil!,
        managedPlayerLimit: _managedPlayerLimit!,
      ),
    );
  }

  Widget _caption(String text, {Color? color}) {
    return Text(
      text,
      style: AdminType.body.copyWith(color: color ?? AdminTheme.textSecondary),
    );
  }

  @override
  Widget build(BuildContext context) {
    final until = _validUntil;
    final agreement = _current.agreementRef;

    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
      titleTextStyle: Theme.of(context).textTheme.titleLarge,
      title: Text('Habilitation - ${_user.nom}'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_user.email.isNotEmpty)
                Text(_user.email, style: AdminType.body),
              const SizedBox(height: 6),
              Text(
                agreement == null
                    ? 'État actuel : ${_current.statusLabel}'
                    : 'État actuel : ${_current.statusLabel}, accord $agreement',
                style: const TextStyle(color: AdminTheme.textSecondary),
              ),
              const SizedBox(height: 4),
              _caption(
                _current.managedPlayerLimit > 0
                    ? 'Plafond actuel : ${_current.managedPlayerLimit} '
                          'joueur(s) géré(s) sans compte.'
                    : 'Plafond actuel : aucun joueur sans compte autorisé.',
              ),
              if (_current.validUntil != null) ...[
                const SizedBox(height: 4),
                _caption(
                  _current.expired
                      ? 'Terme dépassé le ${formatAdminDate(_current.validUntil!)}'
                      : 'Terme : ${formatAdminDate(_current.validUntil!)}',
                  color: _current.expired || _current.expiresSoon()
                      ? AdminTheme.warning
                      : AdminTheme.textSecondary,
                ),
              ],
              const SizedBox(height: 16),
              const Text(
                'L’habilitation permet au club de déclarer ses joueurs. Elle est indépendante de l’abonnement professionnel.',
                style: AdminType.prose,
              ),
              const SizedBox(height: 16),
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment<bool>(
                    value: false,
                    enabled: !_user.clubEnrollmentRevocationPending,
                    label: const Text('Accorder'),
                  ),
                  const ButtonSegment<bool>(
                    value: true,
                    label: Text('Retirer'),
                  ),
                ],
                selected: {_revoking},
                showSelectedIcon: true,
                onSelectionChanged: _busyOnDocument
                    ? null
                    : (selection) {
                        setState(() => _revoking = selection.first);
                      },
              ),
              const SizedBox(height: 16),
              if (_revoking) ...[
                const Text(
                  'Le retrait annule les déclarations en attente. Les affiliations déjà confirmées restent en place et seront réexaminées.',
                  style: AdminType.prose,
                ),
                const SizedBox(height: 12),
                if (!_user.clubEnrollmentRevocationPending)
                  TextField(
                    controller: _reasonController,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Motif du retrait',
                      hintText: 'Accord non renouvelé, litige en cours…',
                      border: OutlineInputBorder(),
                    ),
                  ),
                if (_user.clubEnrollmentRevocationPending)
                  const Text(
                    'Le droit est retiré. Le traitement des rattachements reprendra automatiquement. Vous pouvez aussi le relancer maintenant.',
                  ),
                if (!_current.granted &&
                    !_user.clubEnrollmentRevocationPending) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Ce club n’a aucune habilitation à retirer.',
                    style: AdminType.caption.copyWith(color: AdminTheme.danger),
                  ),
                ],
              ] else ...[
                TextField(
                  controller: _agreementController,
                  readOnly: _busyOnDocument,
                  decoration: adminFormDecoration(
                    label: 'Référence de l’accord signé',
                    hint: 'ACCORD-2026-011',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
                const Text(
                  'La référence est obligatoire. Elle sert aussi à nommer le fichier déposé.',
                  style: AdminType.prose,
                ),
                const SizedBox(height: 16),
                AdminDocumentPanel(
                  service: _documentService,
                  uid: _user.uid,
                  agreementReference: _agreementController,
                  picker: widget.picker,
                  onSendingChanged: (value) =>
                      setState(() => _busyOnDocument = value),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Fin de l’habilitation',
                  style: AdminType.bodyStrong,
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busyOnDocument ? null : _pickValidUntil,
                  icon: const Icon(Icons.event_outlined),
                  label: Text(
                    until == null
                        ? 'Choisir la date'
                        : 'Jusqu’au ${formatAdminDate(until)}',
                  ),
                ),
                const SizedBox(height: 8),
                if (until != null && !ClubEnrollment.isGrantDateValid(until))
                  _caption(
                    'Choisissez une échéance future dans la limite de cinq ans.',
                    color: AdminTheme.danger,
                  )
                else
                  _caption(
                    'Choisissez une date dans les cinq prochaines années. Le droit reste valable jusqu’à la fin de la journée choisie.',
                  ),
                const SizedBox(height: 20),
                const Text(
                  'Plafond de joueurs gérés (sans compte)',
                  style: AdminType.bodyStrong,
                ),
                const SizedBox(height: 8),
                Semantics(
                  label: 'Plafond de joueurs gérés (sans compte)',
                  child: TextField(
                    controller: _managedPlayerLimitController,
                    keyboardType: TextInputType.number,
                    decoration: adminFormDecoration(hint: '0'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(height: 8),
                if (_managedPlayerLimit == null ||
                    !ClubEnrollment.isManagedPlayerLimitValid(
                      _managedPlayerLimit!,
                    ))
                  _caption(
                    'Entrez un entier entre 0 et '
                    '${ClubEnrollment.maxManagedPlayerLimit}.',
                    color: AdminTheme.danger,
                  )
                else
                  _caption(
                    'Avec un plafond de 0, le club ne peut déclarer aucun joueur sans compte.',
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busyOnDocument ? null : () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: _canSubmit ? _submit : null,
          child: Text(
            _busyOnDocument
                ? 'Dépôt en cours…'
                : _user.clubEnrollmentRevocationPending
                ? 'Reprendre le retrait'
                : (_revoking ? 'Retirer' : 'Accorder'),
          ),
        ),
      ],
    );
  }
}
