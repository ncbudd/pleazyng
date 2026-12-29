import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_rating.dart';
import 'package:plezy/ng/core/detail/ng_detail_controller.dart';

/// Answers from memory, at once.
class FakeDetailSource implements NgDetailSource {
  FakeDetailSource({
    this.copyList = const [],
    this.relatedList = const [],
    this.extrasList = const [],
    this.watchlist,
    this.fulls = const {},
    this.goneIds = const {},
    this.seasonsList = const [],
    this.episodesBySeason = const {},
    this.onDeckItem,
    this.parents = const {},
  });

  /// Parent of a child, by the child's id.
  final Map<String, MediaItem> parents;

  final List<MediaItem> seasonsList;
  final Map<String, List<MediaItem>> episodesBySeason;
  final MediaItem? onDeckItem;

  final List<MediaItem> copyList;
  final List<MediaItem> relatedList;
  final List<MediaItem> extrasList;
  final bool? watchlist;
  final Map<String, MediaItem> fulls;

  /// Items the server says are not there (a 404).
  final Set<String> goneIds;

  @override
  Future<MediaItem?> full(MediaItem item) async => goneIds.contains(item.id) ? null : (fulls[item.id] ?? item);

  @override
  Future<List<MediaItem>> copies(MediaItem item) async => copyList;

  @override
  Future<List<MediaItem>> related(MediaItem item) async => relatedList;

  @override
  Future<List<MediaItem>> extras(MediaItem item) async => extrasList;

  @override
  Future<List<MediaItem>> children(MediaItem parent) async =>
      parent.kind == MediaKind.show ? seasonsList : (episodesBySeason[parent.id] ?? const []);

  @override
  Future<MediaItem?> parent(MediaItem item) async => parents[item.id];

  @override
  Future<MediaItem?> onDeck(MediaItem show) async => onDeckItem;

  /// Tracker scores the source answers with (tests set them).
  List<MediaRatingSource> community = const [];

  @override
  Stream<List<MediaRatingSource>> communityRatings(MediaItem item) =>
      community.isEmpty ? const Stream.empty() : Stream.value(community);

  @override
  Future<bool?> inWatchlist(MediaItem item) async => watchlist;
}
