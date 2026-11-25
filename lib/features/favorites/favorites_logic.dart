import 'package:booruflow/features/booru/booru_logic.dart';
import 'package:booruflow/features/favorites/favorite_post.dart';
import 'package:booruflow/features/favorites/favorites_storage.dart';
import 'package:booruflow/features/posts/models/post.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final favoritesStorageServiceProvider = Provider<FavoritesStorageService>(
  (ref) => FavoritesStorageService(),
);

final favoritesProvider =
    NotifierProvider<FavoritesNotifier, FavoritesState>(
      FavoritesNotifier.new,
    );

class FavoritesState {
  FavoritesState({
    List<FavoritePost> items = const [],
    this.loading = false,
    this.error,
    this.revision = 0,
  }) : items = List.unmodifiable(items);

  final List<FavoritePost> items;
  final bool loading;
  final Object? error;
  final int revision;

  bool contains(Post post) =>
      items.any((favorite) => favorite.key == '${post.sourceId}:${post.id}');
}

class FavoritesNotifier extends Notifier<FavoritesState> {
  Future<void>? _loadFuture;

  @override
  FavoritesState build() {
    final service = ref.watch(favoritesStorageServiceProvider);
    _loadFuture = Future<void>.microtask(() => _load(service));
    return FavoritesState(loading: true);
  }

  Future<void> reload() async {
    final service = ref.read(favoritesStorageServiceProvider);
    state = FavoritesState(items: state.items, loading: true, revision: state.revision);
    final load = Future<void>.microtask(() => _load(service));
    _loadFuture = load;
    await load;
  }

  Future<void> _load(FavoritesStorageService service) async {
    try {
      final items = await service.load();
      if (!ref.mounted) return;
      state = FavoritesState(items: items, revision: state.revision + 1);
    } catch (error) {
      if (!ref.mounted) return;
      state = FavoritesState(
        items: state.items,
        error: error,
        revision: state.revision + 1,
      );
    }
  }

  /// Adds or removes [post]. The visible collection changes before the disk
  /// write, so the button responds immediately; a failed write restores it.
  Future<bool> toggle(Post post) async {
    await _loadFuture;
    final previous = state.items;
    final key = '${post.sourceId}:${post.id}';
    final existing = previous.indexWhere((favorite) => favorite.key == key);
    final next = [...previous];
    final added = existing < 0;
    if (added) {
      final sourceName = ref
          .read(booruServiceProvider)
          .sources
          .where((source) => source.sourceId == post.sourceId)
          .firstOrNull
          ?.displayName;
      next.add(
        FavoritePost.fromPost(post, sourceName: sourceName ?? post.sourceId),
      );
    } else {
      next.removeAt(existing);
    }
    final revision = state.revision + 1;
    state = FavoritesState(items: next, revision: revision);
    try {
      await ref.read(favoritesStorageServiceProvider).save(next);
      return added;
    } catch (error, stackTrace) {
      if (ref.mounted && state.revision == revision) {
        state = FavoritesState(
          items: previous,
          error: error,
          revision: revision + 1,
        );
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }
}
