import 'package:flutter/material.dart';

import '../services/admin_document_service.dart';
import '../theme/admin_theme.dart';
import '../theme/admin_type.dart';
import '../utils/admin_date_format.dart';
import '../utils/admin_file_picker.dart';
import 'admin_document_preview.dart';

typedef AdminDocumentPicker =
    Future<AdminPickedFile?> Function({
      required String accept,
      void Function(String)? onRead,
    });

/// Les pièces sont déposées immédiatement, indépendamment de la décision
/// prise ensuite dans le formulaire.
class AdminDocumentPanel extends StatefulWidget {
  const AdminDocumentPanel({
    super.key,
    required this.service,
    required this.uid,
    required this.onSendingChanged,
    this.agreementReference,
    this.picker,
  });

  final AdminDocumentService service;
  final String uid;
  final ValueChanged<bool> onSendingChanged;
  final TextEditingController? agreementReference;
  final AdminDocumentPicker? picker;

  @override
  State<AdminDocumentPanel> createState() => _AdminDocumentPanelState();
}

class _AdminDocumentPanelState extends State<AdminDocumentPanel> {
  bool get _club => widget.agreementReference != null;
  List<AdminStoredDocument>? _documents;
  bool _listFailed = false;
  int _loadId = 0;
  int _choice = 0;
  final _statusKey = GlobalKey();

  String? _opening;
  String? _sending;
  double? _progress;
  String? _error;
  String? _stored;

  bool get _busy => _sending != null || _opening != null;

  void _showStatus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _statusKey.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = ++_loadId;
    try {
      final rows = await (_club
          ? widget.service.listClubAgreements(widget.uid)
          : widget.service.listGuardianConsentEvidence(widget.uid));
      if (!mounted || id != _loadId) return;
      setState(() {
        _documents = rows;
        _listFailed = false;
      });
    } catch (_) {
      if (mounted && id == _loadId) setState(() => _listFailed = true);
    }
  }

  Future<void> _open(AdminStoredDocument document) async {
    if (_busy) return;
    setState(() {
      _choice++;
      _opening = document.objectPath;
      _error = null;
    });
    try {
      final link = await widget.service.resolvePath(document.objectPath);
      if (!mounted) return;
      if (link.success) {
        await showAdminDocumentPreview(context, link);
      } else {
        setState(() => _error = link.message);
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Ouverture impossible. Réessayez.');
    } finally {
      if (mounted) {
        setState(() => _opening = null);
        if (_error != null) _showStatus();
      }
    }
  }

  Future<void> _pick() async {
    if (_busy) return;
    final reference = widget.agreementReference?.text.trim();
    if (reference != null && reference.isEmpty) {
      setState(
        () => _error = 'Saisissez la référence de l’accord avant le dépôt.',
      );
      _showStatus();
      return;
    }
    if (widget.picker == null && !adminFilePickerSupported) {
      setState(
        () => _error =
            'Ouvrez le portail dans un navigateur pour déposer un fichier.',
      );
      return;
    }

    // Certains navigateurs ne signalent pas l’annulation. Le formulaire
    // reste utilisable jusqu’au choix effectif du fichier.
    final choice = ++_choice;
    void start(String name) {
      if (!mounted || choice != _choice || _busy) return;
      setState(() {
        _sending = name;
        _progress = null;
        _error = null;
        _stored = null;
      });
      widget.onSendingChanged(true);
      _showStatus();
    }

    try {
      final file = await (widget.picker ?? pickAdminFile)(
        accept: '.pdf,.jpg,.jpeg,.png,application/pdf,image/jpeg,image/png',
        onRead: start,
      );
      if (!mounted || choice != _choice || file == null || _opening != null) {
        return;
      }
      if (_sending == null) start(file.name);
      void progress(double value) {
        if (mounted && choice == _choice && _sending != null) {
          setState(() => _progress = value);
        }
      }

      final result = reference == null
          ? await widget.service.uploadGuardianConsentEvidence(
              uid: widget.uid,
              file: file,
              onProgress: progress,
            )
          : await widget.service.uploadClubAgreement(
              clubUid: widget.uid,
              agreementRef: reference,
              file: file,
              onProgress: progress,
            );
      if (!mounted) return;
      if (!result.success) {
        setState(() => _error = result.message);
        return;
      }
      final document = result.document!;
      setState(() {
        _stored = file.name;
        _documents = [
          document,
          ...?_documents?.where((d) => d.objectPath != document.objectPath),
        ];
      });
      _load();
    } catch (_) {
      if (mounted && choice == _choice) {
        setState(
          () => _error =
              'Dépôt non confirmé. Vérifiez le fichier et votre connexion avant de réessayer.',
        );
      }
    } finally {
      if (mounted && choice == _choice && _sending != null) {
        setState(() => _sending = null);
        widget.onSendingChanged(false);
        _showStatus();
      }
    }
  }

  String _size(int bytes) {
    if (bytes < 1024) return '$bytes o';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} Ko';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} Mo';
  }

  Widget _row(AdminStoredDocument document) {
    final details = [
      if (document.updatedAt != null) formatAdminDate(document.updatedAt!),
      if (document.sizeBytes != null) _size(document.sizeBytes!),
    ];
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(document.name, style: AdminType.bodyStrong),
              if (details.isNotEmpty)
                Text(details.join(' · '), style: AdminType.caption),
            ],
          ),
        ),
        const SizedBox(width: 8),
        if (_opening == document.objectPath)
          const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              semanticsLabel: 'Ouverture du document',
            ),
          )
        else
          TextButton(
            onPressed: _busy ? null : () => _open(document),
            child: const Text('Ouvrir'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final value = _progress;
    final sending = _sending != null;
    final status = value == null || value == 0
        ? 'Dépôt en cours…'
        : value >= 1
        ? 'Confirmation du dépôt…'
        : 'Dépôt en cours · ${(100 * value).round().clamp(0, 99)} %';
    return PopScope(
      canPop: !sending,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AdminTheme.space3),
        decoration: BoxDecoration(
          color: AdminTheme.surfaceSunken,
          borderRadius: BorderRadius.circular(AdminTheme.radiusMd),
          border: Border.all(color: AdminTheme.borderStrong),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _club ? 'Document de l’accord' : 'Justificatif parental',
              style: AdminType.bodyStrong,
            ),
            const SizedBox(height: 4),
            const Text(
              'Facultatif · PDF, JPG ou PNG · 8 Mo maximum. Accès réservé à l’administration.',
              style: AdminType.body,
            ),
            const SizedBox(height: 8),
            if (sending)
              Semantics(
                liveRegion: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(status, style: AdminType.bodyStrong),
                    Text(_sending!, style: AdminType.body),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      minHeight: 6,
                      value: value == 0 ? null : value,
                      semanticsLabel: 'Progression du dépôt',
                    ),
                  ],
                ),
              )
            else
              OutlinedButton.icon(
                onPressed: _busy ? null : _pick,
                icon: const Icon(Icons.upload_file_outlined, size: 18),
                label: Text(
                  _club ? 'Déposer l’accord signé' : 'Déposer un justificatif',
                ),
              ),
            if (_stored != null) ...[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Text(
                  _club
                      ? 'Accord déposé · $_stored\nCliquez sur « Accorder » pour valider l’habilitation.'
                      : 'Justificatif déposé · $_stored\nCliquez sur « Enregistrer » pour valider les autorisations.',
                  style: AdminType.body.copyWith(color: AdminTheme.accent),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: AdminType.body.copyWith(color: AdminTheme.danger),
                ),
              ),
            ],
            const SizedBox(height: 8),
            SizedBox(key: _statusKey, height: 1),
            if (_listFailed)
              Text(
                _club
                    ? 'Impossible de lire les accords déjà déposés.'
                    : 'Impossible de lire les justificatifs déjà déposés.',
                style: AdminType.body.copyWith(color: AdminTheme.warning),
              )
            else if (_documents == null)
              const Text('Lecture du dossier…', style: AdminType.body)
            else if (_documents!.isEmpty && !sending && _stored == null)
              Text(
                _club ? 'Aucun document déposé.' : 'Aucun justificatif déposé.',
                style: AdminType.body,
              ),
            for (final document
                in _documents ?? const <AdminStoredDocument>[]) ...[
              const Divider(height: 16),
              _row(document),
            ],
          ],
        ),
      ),
    );
  }
}
