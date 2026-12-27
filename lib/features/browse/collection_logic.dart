import 'dart:convert';

import 'package:booruflow/features/booru/booru_error_presentation.dart';
import 'package:booruflow/features/booru/booru_logic.dart';
import 'package:booruflow/features/booru/services/booru_service.dart';
import 'package:booruflow/features/posts/models/post.dart';
import 'package:booruflow/src/rust/api/booru_auth.dart';
import 'package:booruflow/src/rust/api/booru_models.dart';
import 'package:frost_data/frost_data.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'collection_logic.g.dart';

sealed class PostCollectionRequest {
  const PostCollectionRequest();
  List<Object?> get identity;
}

final class FeedCollectionRequest extends PostCollectionRequest {
  const FeedCollectionRequest({
    this.kind = FeedKind.all,
    this.range,
    this.date,
    this.sort = SortOrder.latest,
  });
  final FeedKind kind;
  final PopularRange? range;
  final String? date;

  /// How the all-posts feed is ordered; the popular feeds have their own order.
  final SortOrder sort;
  @override
  List<Object?> get identity => [
    'feed',
    kind.name,
    range?.name,
    date,
    sort.name,
  ];
}

final class TagSearchCollectionRequest extends PostCollectionRequest {
  TagSearchCollectionRequest(
    Iterable<String> tags, {
    this.sort = SortOrder.latest,
  }) : tags = List.unmodifiable(
         tags.map((t) => t.trim()).where((t) => t.isNotEmpty),
       );
  final List<String> tags;
  final SortOrder sort;
  @override
  List<Object?> get identity => ['search', sort.name, ...tags];
}

String normalizedTag(String name) =>
    name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '_');

Set<String> tagTerms(String query) => query
    .split(RegExp(r'\s+'))
    .where((tag) => tag.isNotEmpty)
    .map(normalizedTag)
    .toSet();

bool matchesTags(BooruPost post, Iterable<String> terms) {
  if (terms.isEmpty) return true;
  final names = post.tags.map((tag) => normalizedTag(tag.name)).toSet();
  return terms.every(
    (term) => term.startsWith('-')
        ? !names.contains(term.substring(1))
        : names.contains(term),
  );
}

typedef SearchSplit = ({String query, List<String> local});

/// Rust appends one order term unless the user supplied it explicitly.
SearchSplit splitSearch(
  String sourceId,
  String query,
  SortOrder sort, {
  required bool Function() anonymous,
}) {
  final unchanged = (query: query, local: const <String>[]);
  if (sourceId != 'danbooru') return unchanged;
  final terms = tagTerms(query);
  final implicitOrder =
      sort != SortOrder.latest &&
      !terms.any((term) => term.startsWith('order:'));
  final limit = implicitOrder ? 1 : 2;
  if (terms.length <= limit || !anonymous()) return unchanged;
  // Operators require server evaluation. Never treat them as literal tags.
  final remote = terms
      .where(
        (term) =>
            term.contains(':') || term.contains('*') || term.startsWith('~'),
      )
      .toList();
  if (remote.length > limit) return unchanged;
  final local = <String>[];
  for (final term in terms) {
    if (remote.contains(term)) continue;
    (remote.length < limit ? remote : local).add(term);
  }
  return (query: remote.join(' '), local: local);
}

SearchSplit searchSplit(
  BooruService service,
  String sourceId,
  List<String> tags,
  SortOrder sort,
) => splitSearch(
  sourceId,
  tags.join(' '),
  sort,
  anonymous: () =>
      service.authState(sourceId).status == AuthStatus.notConfigured,
);

enum FavoriteSort { newest, oldest, score }

/// The favorites saved on this device. They load from FavoritesRepository,
/// never from a source; an empty [CollectionKey.sourceId] lists every source.
final class FavoritesCollectionRequest extends PostCollectionRequest {
  const FavoritesCollectionRequest({
    this.sort = FavoriteSort.newest,
    this.query = '',
  });
  final FavoriteSort sort;
  final String query;
  @override
  List<Object?> get identity => ['favorites', sort.name, query];
}

final class CollectionKey {
  CollectionKey({
    required this.sourceId,
    required this.request,
    required Iterable<ContentRating> ratings,
    required this.revision,
  }) : ratings = List.unmodifiable(
         ratings.toSet().toList()..sort((a, b) => a.index.compareTo(b.index)),
       );
  final String sourceId;
  final PostCollectionRequest request;
  final List<ContentRating> ratings;
  final int revision;
  String get value => jsonEncode([
    sourceId,
    request.identity,
    ratings.map((r) => r.name).toList(),
    revision,
  ]);
  @override
  bool operator ==(Object other) =>
      other is CollectionKey && value == other.value;
  @override
  int get hashCode => value.hashCode;
}

typedef CollectionLoader = Future<PostPage> Function(
  CollectionKey key,
  String? cursor,
);

class NoSupportedRatings implements Exception {}

List<ContentRating> ratingsForSource(
  CollectionKey key,
  Iterable<ContentRating> supported,
) {
  if (key.ratings.isEmpty) {
    return const []; // Engine resolves the session default.
  }
  final values = key.ratings.where(supported.contains).toList();
  if (values.isEmpty) {
    throw NoSupportedRatings();
  }
  return values;
}

Future<PostPage> loadCollection(
  CollectionKey key,
  String? cursor, {
  BooruService? service,
}) {
  service ??= BooruService.instance;
  final engine = service.engine;
  List<ContentRating> ratings() => ratingsForSource(
    key,
    service!.sourceById(key.sourceId).capabilities.ratings,
  );
  Future<PostPage> search(List<String> tags, SortOrder sort) async {
    final split = searchSplit(service!, key.sourceId, tags, sort);
    final page = await engine.search(
      request: SearchRequest(
        sourceId: key.sourceId,
        queryText: split.query,
        sort: sort,
        ratings: ratings(),
        pageSize: 40,
        cursor: cursor,
      ),
    );
    if (split.local.isEmpty) return page;
    return PostPage(
      items: page.items
          .where((post) => matchesTags(post, split.local))
          .toList(),
      nextCursor: page.nextCursor,
      exhausted: page.exhausted,
    );
  }

  return switch (key.request) {
    FeedCollectionRequest(
      :final kind,
      :final range,
      :final date,
      :final sort,
    ) =>
      engine.feed(
        request: FeedRequest(
          sourceId: key.sourceId,
          kind: kind,
          range: range,
          date: date,
          sort: kind == FeedKind.all ? sort : null,
          ratings: ratings(),
          pageSize: 40,
          cursor: cursor,
        ),
      ),
    TagSearchCollectionRequest(:final tags, :final sort) => search(tags, sort),
    FavoritesCollectionRequest() => throw ArgumentError.value(
      key.value,
      'key',
      'Favorites load from FavoritesRepository, not from a source',
    ),
  };
}

typedef CollectionIdentity = ({CollectionKey key, CollectionLoader? loader});
@Riverpod(keepAlive: true)
CollectionLoader collectionLoader(Ref ref) {
  final service = ref.watch(booruServiceProvider);
  return (key, cursor) => loadCollection(key, cursor, service: service);
}

/// The page owns this source. Switching collection identity creates a new
/// instance; returning from detail keeps the existing page/source/scroll alive.
class PostListSource extends FrostListSource<Post> {
  PostListSource(this.key, {required this.loader});
  final CollectionKey key;
  final CollectionLoader loader;
  String? _cursor;
  bool _exhausted = false;

  /// Whether another page may exist and this source is still live.
  bool get canLoadMore => !isDisposed && hasMore;

  /// Loads the next page for a detail opened from this list and returns the
  /// whole list after it. A failed load throws and leaves the source ready to
  /// retry.
  Future<List<Post>> loadNext() async {
    if (!await loadMore()) throw lastError ?? StateError('Page load failed');
    return List.of(items);
  }

  @override
  Future<List<Post>> initList() => _fetch(null);
  @override
  Future<List<Post>> nextList() =>
      _exhausted ? Future.value([]) : _fetch(_cursor);
  @override
  bool hasMoreByResult(List<Post> list) => !_exhausted;

  Future<List<Post>> _fetch(String? cursor) async {
    if (key.request case TagSearchCollectionRequest(tags: [])) {
      _exhausted = true;
      return [];
    }
    var next = cursor;
    final visited = <String?>{};
    final seen = cursor == null
        ? <String>{}
        : items.map((post) => post.postKey).toSet();
    try {
      while (!isDisposed) {
        if (!visited.add(next)) {
          throw StateError('Source returned a cyclic cursor');
        }
        final page = await loader(key, next);
        if (isDisposed) return [];
        if (!page.exhausted &&
            (page.nextCursor == null || page.nextCursor == next)) {
          throw StateError('Source returned a non-advancing cursor');
        }
        final posts = [
          for (final item in page.items)
            if ((key.ratings.isEmpty || key.ratings.contains(item.rating)) &&
                seen.add(item.postKey))
              Post(item),
        ];
        next = page.nextCursor;
        if (posts.isNotEmpty || page.exhausted) {
          // Commit cursor state only with the page handed to FrostListSource.
          // An all-filtered page continues fetching instead of exposing a
          // second paging state or a manual 'continue' button to the view.
          _cursor = next;
          _exhausted = page.exhausted;
          return posts;
        }
      }
      return [];
    } catch (error) {
      throw makeBooruErrorReadable(error);
    }
  }
}
