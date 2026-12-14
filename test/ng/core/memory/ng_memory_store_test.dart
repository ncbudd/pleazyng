import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/core/memory/ng_memory_store.dart';
import 'package:plezy/ng/tv/focus/ng_focus_key.dart';

class _EqualByValueToken {
  const _EqualByValueToken();

  @override
  bool operator ==(Object other) => other is _EqualByValueToken;

  @override
  int get hashCode => 1;
}

void main() {
  group('NgMemoryStore', () {
    test('returns same memory per route identity and separates equal non-identical instances', () {
      final store = NgMemoryStore();
      final routeA = _EqualByValueToken();
      final routeB = _EqualByValueToken();
      expect(routeA == routeB, isTrue);
      expect(identical(routeA, routeB), isFalse);

      final memA1 = store.routeMemory(routeA);
      final memA2 = store.routeMemory(routeA);
      final memB = store.routeMemory(routeB);

      expect(identical(memA1, memA2), isTrue);
      expect(identical(memA1, memB), isFalse);
      expect(store.routeCount, 2);

      memA1.rememberTab(NgFocusKey('library'), 'browse');
      expect(memB.tab(NgFocusKey('library')), isNull);
    });

    test('forgetRoute drops only that route memory', () {
      final store = NgMemoryStore();
      final routeA = Object();
      final routeB = Object();

      store.routeMemory(routeA).rememberTab(NgFocusKey('home'), 'discover');
      store.routeMemory(routeB).rememberTab(NgFocusKey('home'), 'favorites');
      expect(store.routeCount, 2);

      store.forgetRoute(routeA);
      expect(store.routeCount, 1);
      expect(store.routeMemory(routeB).tab(NgFocusKey('home')), 'favorites');

      final freshA = store.routeMemory(routeA);
      expect(freshA.tab(NgFocusKey('home')), isNull);
      expect(store.routeCount, 2);
    });
  });

  group('NgRouteMemory', () {
    test('round-trips focus, tab, and scroll entries and enforces focus containment', () {
      final memory = NgRouteMemory();
      final shelf = NgFocusKey('home/shelf:1');
      final item = shelf.child('item:4');
      final library = NgFocusKey('library:movies');

      expect(memory.focusIn(shelf), isNull);
      expect(memory.tab(library), isNull);
      expect(memory.scrollOffset(shelf), isNull);

      memory.rememberFocus(shelf, item);
      memory.rememberTab(library, 'genres');
      memory.rememberScroll(shelf, 128.5);

      expect(memory.focusIn(shelf), item);
      expect(memory.tab(library), 'genres');
      expect(memory.scrollOffset(shelf), 128.5);

      expect(() => memory.rememberFocus(shelf, NgFocusKey('home/shelf:2/item:0')), throwsAssertionError);
    });

    test('forgetWithin removes entries within region and preserves unrelated entries', () {
      final memory = NgRouteMemory();
      final home = NgFocusKey('home');
      final shelf1 = home.child('shelf:1');
      final shelf1Item = shelf1.child('item:0');
      final shelf1Sub = shelf1.child('sub');
      final shelf1SubItem = shelf1Sub.child('item:1');
      final shelf10 = home.child('shelf:10');
      final shelf10Item = shelf10.child('item:0');
      final library = NgFocusKey('library');

      memory.rememberFocus(shelf1, shelf1Item);
      memory.rememberFocus(shelf1Sub, shelf1SubItem);
      memory.rememberScroll(shelf1, 42.0);
      memory.rememberTab(shelf1, 'tabA');

      memory.rememberFocus(shelf10, shelf10Item);
      memory.rememberScroll(shelf10, 99.0);
      memory.rememberTab(library, 'browse');

      memory.forgetWithin(shelf1);

      expect(memory.focusIn(shelf1), isNull);
      expect(memory.focusIn(shelf1Sub), isNull);
      expect(memory.scrollOffset(shelf1), isNull);
      expect(memory.tab(shelf1), isNull);

      expect(memory.focusIn(shelf10), shelf10Item);
      expect(memory.scrollOffset(shelf10), 99.0);
      expect(memory.tab(library), 'browse');

      memory.clear();
      expect(memory.focusIn(shelf10), isNull);
      expect(memory.scrollOffset(shelf10), isNull);
      expect(memory.tab(library), isNull);
    });
  });
}
