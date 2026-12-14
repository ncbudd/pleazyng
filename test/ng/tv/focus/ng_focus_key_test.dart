import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/focus/ng_focus_key.dart';

void main() {
  group('NgFocusKey', () {
    test('parses path into unmodifiable segments and formats toString', () {
      final key = NgFocusKey('home/row:continue/item:plex:abc:123');

      expect(key.path, 'home/row:continue/item:plex:abc:123');
      expect(key.segments, ['home', 'row:continue', 'item:plex:abc:123']);
      expect(key.toString(), 'home/row:continue/item:plex:abc:123');
      expect(() => key.segments.add('extra'), throwsUnsupportedError);
    });

    test('NgFocusKey.of builds key from segments', () {
      final key = NgFocusKey.of(['home', 'row:continue', 'item:1']);

      expect(key.path, 'home/row:continue/item:1');
      expect(key.segments, ['home', 'row:continue', 'item:1']);
    });

    test('asserts on empty paths or empty segments', () {
      expect(() => NgFocusKey(''), throwsAssertionError);
      expect(() => NgFocusKey('/home'), throwsAssertionError);
      expect(() => NgFocusKey('home/'), throwsAssertionError);
      expect(() => NgFocusKey('home//item'), throwsAssertionError);
      expect(() => NgFocusKey.of([]), throwsAssertionError);
      expect(() => NgFocusKey.of(['home', '']), throwsAssertionError);
      expect(() => NgFocusKey.of(['home/row']), throwsAssertionError);
    });

    test('child and parent navigate segments accurately', () {
      final root = NgFocusKey('home');
      expect(root.parent, isNull);

      final row = root.child('row:continue');
      expect(row.path, 'home/row:continue');
      expect(row.parent, root);

      final item = row.child('item:1');
      expect(item.path, 'home/row:continue/item:1');
      expect(item.parent, row);

      expect(() => root.child(''), throwsAssertionError);
      expect(() => root.child('a/b'), throwsAssertionError);
    });

    test('isWithin checks equality and strict segment prefix', () {
      final shelf = NgFocusKey('shelf');
      final shelfRow = shelf.child('row:0');
      final shelfItem = shelfRow.child('item:1');
      final shelf2Item = NgFocusKey('shelf2/item:1');
      final railItem = NgFocusKey('rail/item:0');

      expect(shelf.isWithin(shelf), isTrue);
      expect(shelfRow.isWithin(shelf), isTrue);
      expect(shelfItem.isWithin(shelf), isTrue);
      expect(shelfItem.isWithin(shelfRow), isTrue);

      expect(shelf.isWithin(shelfRow), isFalse);
      expect(shelf2Item.isWithin(shelf), isFalse);
      expect(railItem.isWithin(shelf), isFalse);
    });

    test('equality and hashCode compare by path', () {
      final a = NgFocusKey('home/row:1/item:2');
      final b = NgFocusKey.of(['home', 'row:1', 'item:2']);
      final c = NgFocusKey('home').child('row:1').child('item:2');
      final different = NgFocusKey('home/row:1/item:3');

      expect(a, b);
      expect(a, c);
      expect(a.hashCode, b.hashCode);
      expect(a.hashCode, c.hashCode);
      expect(a == different, isFalse);
    });
  });
}
