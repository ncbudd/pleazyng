import 'package:flutter/foundation.dart';

/// A page that sits over the shell (the "gone" detail page, say) asks it to open the global search with a title
/// typed in. The shell listens, brings the search tab up and clears the request.
abstract final class NgSearchRequest {
  static final ValueNotifier<String?> pending = ValueNotifier<String?>(null);

  /// Asks for a search of [query]; the page asking has already left (or is about to).
  static void ask(String query) => pending.value = query;
}
