import 'package:flutter/material.dart';

import '../config/app_environment.dart';
import '../theme/admin_theme.dart';
import '../theme/admin_type.dart';
import 'admin_ui.dart';

/// Espace les champs et garde les libellés visibles pendant la saisie.
class GuardianConsentFields extends StatelessWidget {
  const GuardianConsentFields({
    super.key,
    required this.name,
    required this.note,
    required this.relationship,
    required this.method,
    required this.onRelationship,
    required this.onMethod,
    this.onName,
  });

  final TextEditingController name;
  final TextEditingController note;
  final String relationship;
  final String method;
  final ValueChanged<String> onRelationship;
  final ValueChanged<String> onMethod;
  final ValueChanged<String>? onName;

  Widget _choice(
    String label,
    String value,
    Map<String, String> options,
    ValueChanged<String> onChange,
  ) {
    return DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      itemHeight: null,
      decoration: adminFormDecoration(label: label),
      items: [
        for (final option in options.entries)
          DropdownMenuItem(
            value: option.key,
            child: Text(option.value, style: AdminType.bodyStrong),
          ),
      ],
      onChanged: (selection) {
        if (selection != null) onChange(selection);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: name,
          onChanged: onName,
          decoration: adminFormDecoration(label: 'Nom du représentant légal'),
        ),
        const SizedBox(height: AdminTheme.space5),
        _choice('Lien avec le joueur', relationship, const {
          'parent': 'Parent',
          'legal_guardian': 'Tuteur légal',
        }, onRelationship),
        const SizedBox(height: AdminTheme.space5),
        _choice('Mode de consentement', method, const {
          'oral_confirmation': 'Oral ou par téléphone',
          'written_confirmation': 'Accord écrit',
        }, onMethod),
        const SizedBox(height: AdminTheme.space5),
        TextField(
          controller: note,
          maxLines: 3,
          minLines: 1,
          decoration: adminFormDecoration(label: 'Note de suivi (facultatif)'),
        ),
      ],
    );
  }
}

class GuardianMediaChoices extends StatelessWidget {
  const GuardianMediaChoices({
    super.key,
    required this.mediaAllowed,
    required this.publicAllowed,
    required this.onMedia,
    required this.onPublic,
  });

  final bool mediaAllowed;
  final bool publicAllowed;
  final ValueChanged<bool> onMedia;
  final ValueChanged<bool> onPublic;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        CheckboxListTile(
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          side: const BorderSide(color: AdminTheme.textSecondary, width: 1.5),
          value: mediaAllowed,
          title: const Text(
            'Photos, vidéos et CV sur la fiche',
            style: AdminType.bodyStrong,
          ),
          subtitle: const Text(
            'Le parent ou tuteur autorise leur publication sur la fiche. Les vidéos restent soumises à modération.',
            style: AdminType.prose,
          ),
          onChanged: (value) => onMedia(value ?? false),
        ),
        if (AppEnvironmentConfig.publicVideoConsentEnabled) ...[
          const Divider(height: 16),
          CheckboxListTile(
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            side: const BorderSide(color: AdminTheme.textSecondary, width: 1.5),
            value: publicAllowed,
            title: const Text(
              'Accord distinct de diffusion publique des vidéos',
              style: AdminType.bodyStrong,
            ),
            subtitle: Text(
              'Le parent ou tuteur autorise la diffusion des vidéos validées, actuelles et futures, dans le fil public et par lien, même sans connexion. La fiche reste réservée aux recruteurs et clubs vérifiés.'
              '${mediaAllowed ? '' : '\nAutorisez d’abord les médias sur la fiche pour activer cette option.'}',
              style: AdminType.prose,
            ),
            onChanged: mediaAllowed
                ? (value) => onPublic(value ?? false)
                : null,
          ),
        ],
      ],
    );
  }
}
