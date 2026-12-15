/// Fusionne une première page temps réel et des pages supplémentaires
/// chargées par curseur, en dédoublonnant par identifiant.
///
/// Les offres, événements et rattachements suivent la première page en
/// temps réel. Les pages suivantes sont chargées par `startAfterDocument`.
/// En cas de doublon, la version du flux temps réel est affichée.
/// `ContractProofController` ne le suit volontairement pas : l'absence d'un
/// index composite côté mobile l'oblige à un flux unique à limite
/// croissante, un compromis différent, pas un oubli à corriger ici.
///
/// Avant cette classe, la même boucle de fusion (deux `Map` par identifiant,
/// triées, assignées) vivait recopiée dans chaque contrôleur : un correctif à
/// cette mécanique — par exemple un bug de bord sur `hasMore` — devait être
/// retrouvé et appliqué séparément dans chacun.
///
/// Générique sur le type du curseur ([C], typiquement
/// `DocumentSnapshot<Map<String, dynamic>>`) plutôt que de dépendre de
/// `cloud_firestore` directement : `DocumentSnapshot` et
/// `QueryDocumentSnapshot` sont des classes scellées que rien, pas même un
/// bouchon de test, ne peut implémenter hors du paquet qui les déclare. Cette
/// classe n'a d'ailleurs besoin de rien savoir d'un curseur au-delà de le
/// conserver et de le rendre — l'appelant reste seul à savoir comment en
/// extraire un depuis une page de documents.
class PagedFirestoreMerge<T, C> {
  PagedFirestoreMerge({required this.idOf, required this.compare});

  /// L'identifiant qui dédoublonne deux occurrences d'un même document.
  final String Function(T item) idOf;

  /// L'ordre d'affichage de la liste fusionnée.
  final Comparator<T> compare;

  List<T> _firstPage = <T>[];
  List<T> _extraPages = <T>[];
  C? _lastCursor;
  Object? _firstPageEnd;
  bool hasExtraPage = false;
  int generation = 0;

  // Une nouvelle frontière invalide la pagination, sans interrompre l'écoute.
  int _session = 0;
  int get session => _session;
  int _firstUnreadable = 0;
  int _extraUnreadable = 0;
  int get unreadableCount => _firstUnreadable + _extraUnreadable;

  /// Le curseur du dernier document chargé, toutes pages confondues.
  C? get cursor => _lastCursor;

  /// Repart de zéro : nouvelle session, flux relancé.
  void reset({bool endSession = true}) {
    if (endSession) _session++;
    _firstUnreadable = 0;
    _extraUnreadable = 0;
    generation++;
    hasExtraPage = false;
    _firstPageEnd = null;
    _firstPage = <T>[];
    _extraPages = <T>[];
    _lastCursor = null;
  }

  /// Remplace la première page (ce que le flux temps réel vient d'émettre) et
  /// rend la liste fusionnée, triée.
  ///
  /// [lastCursor] est `null` quand la page reçue est vide : il n'y a alors
  /// aucun curseur à conserver. [boundary] identifie la fin de la page
  /// brute, même si le dernier document a été écarté lors de la lecture.
  List<T> applyFirstPage(
    List<T> items,
    C? lastCursor, {
    Object? boundary,
    int? rawCount,
  }) {
    _firstUnreadable = (rawCount ?? items.length) - items.length;
    final end = boundary ?? (items.isEmpty ? null : idOf(items.last));
    if (end != _firstPageEnd) {
      // The live window moved. Re-read the suffix from its new boundary.
      generation++;
      hasExtraPage = false;
      _extraPages = <T>[];
      _extraUnreadable = 0;
      _firstPageEnd = end;
    }
    _firstPage = items;
    if (!hasExtraPage) _lastCursor = lastCursor;
    return _merge();
  }

  /// Ajoute un lot chargé par curseur (« charger plus ») et rend la liste
  /// fusionnée, triée.
  List<T> appendPage(List<T> items, C? lastCursor, {int? rawCount}) {
    _extraUnreadable += (rawCount ?? items.length) - items.length;
    hasExtraPage = true;
    _extraPages.addAll(items);
    if (lastCursor != null) {
      _lastCursor = lastCursor;
    }
    return _merge();
  }

  /// Retire de la fenêtre chargée tout élément dont l'identifiant satisfait
  /// [shouldRemove], et rend la liste fusionnée restante.
  ///
  /// Pour un retrait local immédiat après une action réussie (clôture,
  /// suppression) : le flux temps réel l'aurait retiré de lui-même pour la
  /// première page, mais pas des pages supplémentaires, qui sont statiques.
  List<T> removeWhere(bool Function(String id) shouldRemove) {
    _firstPage = _firstPage.where((item) => !shouldRemove(idOf(item))).toList();
    _extraPages = _extraPages
        .where((item) => !shouldRemove(idOf(item)))
        .toList();
    return _merge();
  }

  /// Applique une modification locale dans les deux fenêtres déjà chargées.
  List<T> replace(T updated) {
    final id = idOf(updated);
    T patch(T item) => idOf(item) == id ? updated : item;
    _firstPage = _firstPage.map(patch).toList();
    _extraPages = _extraPages.map(patch).toList();
    return _merge();
  }

  List<T> _merge() {
    final byId = <String, T>{};
    for (final item in _extraPages) {
      byId[idOf(item)] = item;
    }
    for (final item in _firstPage) {
      byId[idOf(item)] = item;
    }
    final merged = byId.values.toList()..sort(compare);
    return merged;
  }
}

/// Le curseur et le nombre de documents viennent toujours de la page brute.
/// Une donnée illisible ne doit ni bloquer la page ni finir dans les journaux.
List<T> parsePageItems<D, T>(Iterable<D> docs, T Function(D) parse) {
  final items = <T>[];
  for (final doc in docs) {
    try {
      items.add(parse(doc));
    } catch (_) {
      // L'écart entre rawCount et items.length est présenté à l'opérateur.
    }
  }
  return items;
}
