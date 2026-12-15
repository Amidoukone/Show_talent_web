// La fusion page-temps-reel + pages-par-curseur, partagee par
// OffreController et ClubLinkController.
//
// Avant cette classe, exactement la meme boucle (deux tables par id, triees,
// fusionnees) vivait recopiee dans chacun des deux controleurs. Ces tests
// portent directement sur la mecanique partagee : un bug corrige ici est
// corrige dans les deux a la fois, et ne peut plus diverger silencieusement
// entre les deux copies.
//
// Le curseur est un entier de test, pas un DocumentSnapshot : la classe est
// generique sur le type du curseur precisement pour pouvoir la tester sans
// construire un vrai document Firestore (DocumentSnapshot/
// QueryDocumentSnapshot sont des classes scellees qu'aucun bouchon de test
// ne peut implementer hors du paquet qui les declare).
import 'package:flutter_test/flutter_test.dart';
import 'package:show_talent/controller/paged_firestore_merge.dart';

void main() {
  test('1 001 dossiers, suppression, suivi et changement de frontière', () {
    final pages = PagedFirestoreMerge<String, int>(
      idOf: (value) => value.split('/').first,
      compare: (a, b) => a.compareTo(b),
    );
    final ids = List.generate(1001, (i) => '$i');
    final first = ids.take(500).toList();
    pages.applyFirstPage(first, 499);
    pages.appendPage(ids.sublist(500, 1000), 999);
    pages.replace('501/traité');
    pages.removeWhere((id) => id == '502');
    final next = pages.applyFirstPage(first, 499);
    expect(next, contains('501/traité'));
    expect(next, isNot(contains('502')));
    expect(pages.cursor, 999);
    expect(pages.appendPage(['1000'], 1000), hasLength(1000));
    final generation = pages.generation;
    pages.applyFirstPage(['nouveau', ...first.take(499)], 498);
    expect(pages.generation, greaterThan(generation));
    expect(pages.cursor, 498);
    pages.reset();
    expect(pages.cursor, isNull);
  });

  late PagedFirestoreMerge<int, int> merge;
  test('les erreurs de lecture suivent la fenêtre et le curseur bruts', () {
    final items = parsePageItems(['2', 'invalide', '1'], int.parse);
    expect(merge.applyFirstPage(items, 3, rawCount: 3, boundary: 3), [1, 2]);
    expect(merge.unreadableCount, 1);
    merge.appendPage([], 5, rawCount: 2);
    expect(merge.unreadableCount, 3);
    merge.applyFirstPage([1, 2, 3], 3, rawCount: 3, boundary: 3);
    expect(merge.unreadableCount, 2);
    expect(merge.cursor, 5);
    merge.applyFirstPage([1], 1);
    expect(merge.unreadableCount, 0);
    merge.applyFirstPage([], 2, rawCount: 2, boundary: 2);
    expect(merge.unreadableCount, 2);
    merge.reset();
    expect(merge.unreadableCount, 0);
  });
  test('la pagination évolue sans invalider la session courante', () {
    final session = merge.session;
    merge.applyFirstPage([1], 1);
    final request = merge.generation;
    merge.applyFirstPage([2], 2);
    expect(merge.generation, isNot(request));
    merge.reset(endSession: false);
    expect(merge.session, session);
    merge.reset();
    expect(merge.session, isNot(session));
  });

  setUp(() {
    // Identite = la valeur elle-meme, tri croissant : assez pour observer
    // la fusion sans que la forme d'un vrai modele n'ajoute du bruit.
    merge = PagedFirestoreMerge<int, int>(
      idOf: (value) => value.toString(),
      compare: (a, b) => a.compareTo(b),
    );
  });

  test('la premiere page seule se rend triee', () {
    final result = merge.applyFirstPage([3, 1, 2], 1);
    expect(result, [1, 2, 3]);
  });

  test('curseur pose seulement si un curseur non nul est fourni', () {
    expect(merge.cursor, isNull);
    merge.applyFirstPage([1], 1);
    expect(merge.cursor, 1);
  });

  test('un lot sans curseur (page vide) ne deplace pas le curseur', () {
    merge.applyFirstPage([1], 1);
    merge.appendPage(<int>[], null);
    expect(merge.cursor, 1);
  });

  test('page supplementaire et premiere page se fusionnent, triees', () {
    merge.applyFirstPage([5, 1], 1);
    final result = merge.appendPage([3, 2], 2);
    expect(result, [1, 2, 3, 5]);
    expect(merge.cursor, 2);
  });

  test('un meme identifiant present dans les deux pages ne compte qu une fois, '
      'et la premiere page l emporte', () {
    // La page temps reel est la plus fraiche : si un document a bouge
    // entre deux "charger plus", sa version a jour doit gagner.
    final tagged = PagedFirestoreMerge<_Tagged, int>(
      idOf: (value) => value.id,
      compare: (a, b) => a.id.compareTo(b.id),
    );
    tagged.applyFirstPage([_Tagged('a', 'frais')], 1);
    final result = tagged.appendPage([_Tagged('a', 'perime')], 2);

    expect(result, hasLength(1));
    expect(result.single.tag, 'frais');
  });

  test(
    'une mise à jour stable conserve le curseur et une nouvelle frontière recharge la suite',
    () {
      merge.applyFirstPage([2, 3], 3);
      merge.appendPage([4, 5], 5);
      merge.applyFirstPage([2, 3], 3);
      expect(merge.cursor, 5);
      final previous = merge.generation;
      expect(merge.applyFirstPage([1, 2], 2), [1, 2]);
      expect(merge.cursor, 2);
      expect(merge.generation, greaterThan(previous));
      expect(merge.appendPage([3, 4], 4), [1, 2, 3, 4]);
    },
  );

  test('un changement de tri du document curseur invalide la suite', () {
    merge.applyFirstPage([1], 1, boundary: ('a', 10));
    merge.appendPage([2], 2);
    expect(merge.applyFirstPage([1], 1, boundary: ('a', 10)), [1, 2]);
    expect(merge.applyFirstPage([1], 3, boundary: ('a', 20)), [1]);
    expect(merge.cursor, 3);
    expect(merge.hasExtraPage, isFalse);
  });

  test('removeWhere retire de la fenetre chargee, premiere page et extra', () {
    merge.applyFirstPage([1, 2], 1);
    merge.appendPage([3, 4], 2);

    final result = merge.removeWhere((id) => id == '2' || id == '3');

    expect(result, [1, 4]);
  });

  test('reset repart de zero : plus de curseur, plus de contenu', () {
    merge.applyFirstPage([1, 2], 1);
    merge.appendPage([3], 2);

    merge.reset();

    expect(merge.cursor, isNull);
    expect(merge.applyFirstPage(<int>[], null), isEmpty);
  });

  test('un nouveau flux (reapplyFirstPage) remplace la premiere page sans '
      'garder les anciennes entrees qui en ont disparu', () {
    // La premiere page est un flux temps reel : un document qui en sort
    // (supprime, ou sorti de la fenetre) ne doit pas survivre fantome dans
    // la liste fusionnee.
    merge.applyFirstPage([1, 2, 3], 1);
    final result = merge.applyFirstPage([1, 3], 2);

    expect(result, [1, 3]);
  });
}

class _Tagged {
  const _Tagged(this.id, this.tag);
  final String id;
  final String tag;
}
