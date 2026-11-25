// app-owned: local favorites waterfall and source filtering.
import 'dart:async';

import 'package:booruflow/app/frost_config.dart';
import 'package:booruflow/features/browse/collection_logic.dart';
import 'package:booruflow/features/browse/widgets/post_waterfall.dart';
import 'package:booruflow/features/favorites/favorite_post.dart';
import 'package:booruflow/features/favorites/favorites_logic.dart';
import 'package:booruflow/features/posts/models/post.dart';
import 'package:booruflow/intl/translations.g.dart';
import 'package:booruflow/shared/app_page.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frost_ui/frost_ui.dart';

/// The locally saved posts, in the same waterfall as Browse.
class FavoritesPage extends ConsumerStatefulWidget {
  const FavoritesPage({super.key});

  @override
  ConsumerState<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends ConsumerState<FavoritesPage> {
  final _scroll = ScrollController();
  final _waterfall = FrostWaterfallController();
  PostListSource? _source;
  String _identity = '';
  String? _sourceFilter;

  @override
  void dispose() {
    _source?.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _syncSource(
    FavoritesState favorites,
    List<FavoritePost> items,
  ) {
    final identity = [
      favorites.revision,
      _sourceFilter ?? '',
      for (final item in items) item.key,
    ].join('|');
    if (_identity == identity && _source != null) return;
    final previous = _source;
    final posts = [for (final item in items) item.toPost()];
    final key = CollectionKey(
      sourceId: 'favorites',
      request: const FeedCollectionRequest(),
      ratings: const [],
      revision: favorites.revision,
    );
    _identity = identity;
    _source = _FavoritesPostListSource(posts, key);
    WidgetsBinding.instance.addPostFrameCallback((_) => previous?.dispose());
  }

  List<FavoritePost> _filtered(FavoritesState favorites) => [
    for (final item in favorites.items)
      if (_sourceFilter == null || item.sourceId == _sourceFilter) item,
  ];

  List<FavoritePost> _sources(FavoritesState favorites) {
    final byId = <String, FavoritePost>{};
    for (final item in favorites.items) {
      byId.putIfAbsent(item.sourceId, () => item);
    }
    final sources = byId.values.toList()
      ..sort((a, b) => a.sourceName.compareTo(b.sourceName));
    return sources;
  }

  Widget _header(FavoritesState favorites) {
    final sources = _sources(favorites);
    final selected = sources
        .where((source) => source.sourceId == _sourceFilter)
        .firstOrNull;
    return FrostPageHeader(
      title: FrostText(t.navigation.favorites),
      leading: [
        if (sources.isNotEmpty)
          FrostTitleMenu(
            title: selected?.sourceName ?? t.favorites.allSources,
            entries: [
              FrostMenuAction(
                t.favorites.allSources,
                checked: _sourceFilter == null,
                onSelected: () => setState(() => _sourceFilter = null),
              ),
              for (final source in sources)
                FrostMenuAction(
                  source.sourceName,
                  checked: source.sourceId == _sourceFilter,
                  onSelected: () =>
                      setState(() => _sourceFilter = source.sourceId),
                ),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final favorites = ref.watch(favoritesProvider);
    if (_sourceFilter != null &&
        !favorites.items.any((item) => item.sourceId == _sourceFilter)) {
      _sourceFilter = null;
    }
    final header = _header(favorites);
    if (favorites.loading && favorites.items.isEmpty) {
      return AppPage(
        header: header,
        slivers: const [],
        empty: FrostEmptyState(
          icon: appIcons.empty,
          title: t.favorites.loading,
        ),
      );
    }
    if (favorites.error != null && favorites.items.isEmpty) {
      return AppPage(
        header: header,
        slivers: const [],
        empty: FrostEmptyState(
          icon: appIcons.error,
          title: t.favorites.loadFailed,
          actionLabel: t.generic.retry,
          onAction: () => unawaited(
            ref.read(favoritesProvider.notifier).reload(),
          ),
        ),
      );
    }
    final items = _filtered(favorites);
    _syncSource(favorites, items);
    final source = _source!;
    return FrostRefreshView(
      scrollController: _scroll,
      onRefresh: () async {
        await ref.read(favoritesProvider.notifier).reload();
        return true;
      },
      builder: (context, _, locators) => AppPage(
        maxWidth: double.infinity,
        header: header,
        slivers: [
          ?locators.sliverHeader,
          PostGrid(
            source: source,
            controller: _waterfall,
            collection: source.key,
            showFavoriteAction: true,
            empty: FrostEmptyState(
              icon: appIcons.empty,
              title: t.favorites.empty,
            ),
          ),
        ],
      ),
    );
  }
}

/// A local, non-paged source for the existing post grid.
class _FavoritesPostListSource extends PostListSource {
  _FavoritesPostListSource(this.posts, CollectionKey key)
    : super(key, loader: (_, _) => throw StateError('Favorites are local'));

  final List<Post> posts;

  @override
  Future<List<Post>> initList() async => posts;

  @override
  Future<List<Post>> nextList() async => const [];

  @override
  bool hasMoreByResult(List<Post> list) => false;
}
