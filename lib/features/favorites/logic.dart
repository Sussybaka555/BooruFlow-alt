import 'package:booruflow/features/favorites/favorites_repository.dart';
import 'package:booruflow/features/posts/models/post.dart';
import 'package:booruflow/intl/translations.g.dart';
import 'package:booruflow/shared/app_toast.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'logic.g.dart';

@Riverpod(keepAlive: true)
FavoritesRepository favoritesRepository(Ref ref) =>
    FavoritesRepository.instance;

/// The favorites now, newest first. A widget that shows one post selects
/// [FavoriteList.selected] so it rebuilds only when that post changes.
final class FavoriteList {
  FavoriteList(
    List<Favorite> items, [
    Map<FavoriteKey, bool> pending = const {},
  ]) : items = List.unmodifiable(items),
       _pending = Map.unmodifiable(pending),
       _keys = {for (final favorite in items) favorite.key};
  final Map<FavoriteKey, bool> _pending;
  bool selected(FavoriteKey key) => _pending[key] ?? contains(key);
  final List<Favorite> items;
  final Set<FavoriteKey> _keys;
  bool contains(FavoriteKey key) => _keys.contains(key);
}

@Riverpod(keepAlive: true)
class Favorites extends _$Favorites {
  final _pending = <FavoriteKey, bool>{};
  final _latest = <FavoriteKey, Object>{};
  Future<void> _writes = Future.value();

  @override
  FavoriteList build() {
    final repository = ref.watch(favoritesRepositoryProvider);
    final subscription = repository.changes.listen(
      (_) => state = FavoriteList(repository.all, _pending),
    );
    ref.onDispose(subscription.cancel);
    return FavoriteList(repository.all);
  }

  /// Reflect taps immediately while keeping disk writes in tap order.
  Future<void> toggle(Post post, {bool announce = true}) {
    final repository = ref.read(favoritesRepositoryProvider);
    final key = favoriteKeyOf(post);
    final add = !state.selected(key);
    _pending[key] = add;
    final token = _latest[key] = Object();
    state = FavoriteList(repository.all, _pending);
    return _writes = _writes.then((_) async {
      try {
        if (add) {
          await repository.add(post);
        } else {
          await repository.remove(key);
        }
        if (announce) {
          AppToast.success(add ? t.favorites.added : t.favorites.removed);
        }
      } catch (error) {
        AppToast.errorWithCause(t.favorites.saveFailed, error);
      } finally {
        if (ref.mounted && _latest[key] == token) {
          _latest.remove(key);
          _pending.remove(key);
          state = FavoriteList(repository.all, _pending);
        }
      }
    });
  }
}
