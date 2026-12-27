import 'dart:async';
import 'dart:convert';

import 'package:booruflow/app/frost_config.dart';
import 'package:booruflow/features/booru/booru_logic.dart';
import 'package:booruflow/features/browse/collection_actions.dart';
import 'package:booruflow/features/browse/collection_logic.dart';
import 'package:booruflow/features/browse/widgets/post_waterfall.dart';
import 'package:booruflow/features/favorites/favorites_repository.dart';
import 'package:booruflow/features/favorites/logic.dart';
import 'package:booruflow/intl/translations.g.dart';
import 'package:booruflow/shared/app_toast.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frost_ui/frost_ui.dart';

/// The posts favorited on this device, newest first, of every source or of
/// the one chosen. The grid follows the favorites as they change, wherever
/// they change.
class FavoritesPage extends ConsumerStatefulWidget {
  const FavoritesPage({super.key});
  @override
  ConsumerState<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends ConsumerState<FavoritesPage>
    with CollectionActions<FavoritesPage> {
  final _waterfall = GlobalKey<PostWaterfallState>();

  final _filter = TextEditingController();
  FavoriteSort _sort = FavoriteSort.newest;

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  bool _busy = false;

  Future<void> _transfer({required bool importing}) async {
    if (_busy) return;
    _busy = true;
    final repository = ref.read(favoritesRepositoryProvider);
    try {
      await repository.initialize();
      if (importing) {
        final file = await FilePicker.pickFile();
        if (file == null) return;
        final result = await repository.importJson(
          utf8.decode(await file.readAsBytes()),
        );
        AppToast.success(
          'Imported ${result.added} · ${result.duplicates} duplicates skipped',
        );
      } else {
        final count = repository.all.length;
        final saved = await FilePicker.saveFile(
          fileName: 'booruflow-favorites.json',
          mimeType: 'application/json',
          bytes: utf8.encode(repository.exportJson()),
        );
        if (saved != null) AppToast.success('Exported $count favorites');
      }
    } catch (error) {
      AppToast.errorWithCause(
        importing ? 'Could not import favorites' : 'Could not export favorites',
        error,
      );
    } finally {
      _busy = false;
    }
  }

  /// The source shown, or empty for every source.
  String _sourceId = '';

  @override
  String get sourceId => _sourceId;

  @override
  CollectionKey get collectionKey => CollectionKey(
    sourceId: _sourceId,
    request: FavoritesCollectionRequest(
      sort: _sort,
      query: _filter.text.trim(),
    ),
    // The rating filter is for discovery; a favorite is always listed.
    ratings: const [],
    revision: ref.read(booruSessionProvider).revision,
  );

  @override
  String get batchName => _sourceId.isEmpty
      ? t.navigation.favorites
      : '${t.navigation.favorites} · ${source.displayName}';

  @override
  CollectionLoader get batchLoader =>
      ref.read(favoritesRepositoryProvider).load;

  /// Removed favorites leave the grid at once; added ones load with the rest.
  void _follow(FavoriteList? previous, FavoriteList next) {
    // A source whose last favorite went shows every source again.
    if (_sourceId.isNotEmpty &&
        !next.items.any((favorite) => favorite.post.sourceId == _sourceId)) {
      setState(() => _sourceId = '');
      return;
    }
    final list = _waterfall.currentState?.source;
    if (list == null) return;
    list.removeWhere((post) => !next.contains(favoriteKeyOf(post)));
    final added = next.items.any(
      (favorite) =>
          !(previous?.contains(favorite.key) ?? false) &&
          (_sourceId.isEmpty || favorite.post.sourceId == _sourceId),
    );
    if (added) unawaited(list.refresh());
  }

  @override
  Widget build(BuildContext context) {
    watchBatch();
    ref.watch(booruSessionProvider.select((session) => session.revision));
    ref.listen(favoritesProvider, _follow);
    final favorites = ref.watch(favoritesProvider);
    final present = {
      for (final favorite in favorites.items) favorite.post.sourceId,
    };
    final sources = [
      for (final item in ref.watch(booruSourcesProvider))
        if (present.contains(item.sourceId)) item,
    ];
    void select(String id) {
      if (id != _sourceId) setState(() => _sourceId = id);
    }

    return PostWaterfall(
      key: _waterfall,
      collection: (
        key: collectionKey,
        loader: ref.watch(favoritesRepositoryProvider).load,
      ),
      filterBar: Padding(
        padding: const EdgeInsets.symmetric(vertical: FrostGap.related),
        child: FrostTextField(
          controller: _filter,
          label: 'Filter by tags (space-separated)',
          onChanged: (_) => setState(() {}),
        ),
      ),
      header: (context, collection) => FrostPageHeader(
        title: FrostText(t.navigation.favorites),
        leading: [
          if (sources.length > 1 || _sourceId.isNotEmpty)
            FrostTitleMenu(
              title: _sourceId.isEmpty
                  ? t.favorites.allSources
                  : source.displayName,
              entries: [
                FrostMenuAction(
                  t.favorites.allSources,
                  checked: _sourceId.isEmpty,
                  onSelected: () => select(''),
                ),
                const FrostMenuDivider(),
                for (final item in sources)
                  FrostMenuAction(
                    item.displayName,
                    checked: item.sourceId == _sourceId,
                    onSelected: () => select(item.sourceId),
                  ),
              ],
            ),
        ],
        actions: [
          FrostToolbarItem.menu(
            label: t.discovery.sort.title,
            icon: appIcons.sort,
            showsLabel: false,
            entries: [
              for (final order in FavoriteSort.values)
                FrostMenuAction(
                  switch (order) {
                    FavoriteSort.newest => 'Recently added',
                    FavoriteSort.oldest => 'Oldest added',
                    FavoriteSort.score => t.discovery.sort.score,
                  },
                  checked: order == _sort,
                  onSelected: () => setState(() => _sort = order),
                ),
            ],
          ),
          FrostToolbarItem.action(
            icon: appIcons.download,
            label: t.batchDownload.title,
            onPressed: collection.items.isEmpty ? null : openBatchDownload,
          ),
          FrostToolbarItem.menu(
            label: t.frost.more,
            icon: appIcons.more,
            showsLabel: false,
            entries: [
              FrostMenuAction(
                'Export all favorites (JSON)',
                enabled: favorites.items.isNotEmpty,
                onSelected: () => _transfer(importing: false),
              ),
              FrostMenuAction(
                'Import favorites (JSON)',
                onSelected: () => _transfer(importing: true),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
