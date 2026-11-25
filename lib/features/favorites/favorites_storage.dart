import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:booruflow/core/hive_storage.dart';
import 'package:booruflow/features/favorites/favorite_post.dart';
import 'package:path/path.dart' as p;

/// Persists favorites as a JSON document in the application's support folder.
class FavoritesStorageService {
  FavoritesStorageService({Future<File> Function()? fileProvider})
    : _fileProvider = fileProvider ?? _defaultFile;

  static const fileName = 'favorites.json';
  static const _formatVersion = 1;

  final Future<File> Function() _fileProvider;
  Future<void> _writes = Future<void>.value();

  static Future<File> _defaultFile() async {
    final support = await appSupportDirectory();
    return File(p.join(support.path, fileName));
  }

  Future<List<FavoritePost>> load() async {
    await _writes;
    final file = await _fileProvider();
    if (!await file.exists()) return const [];
    final decoded = jsonDecode(await file.readAsString());
    final records = switch (decoded) {
      {'favorites': final List favorites} => favorites,
      final List favorites => favorites,
      _ => const <Object?>[],
    };
    return [
      for (final record in records)
        if (FavoritePost.fromJson(record) case final favorite?) favorite,
    ];
  }

  /// Saves the complete collection. Writes are serialized so a later change
  /// cannot be overwritten by an earlier, slower disk operation.
  Future<void> save(List<FavoritePost> favorites) {
    final snapshot = List<FavoritePost>.unmodifiable(favorites);
    final operation = _writes.then((_) => _write(snapshot));
    _writes = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }

  Future<void> _write(List<FavoritePost> favorites) async {
    final file = await _fileProvider();
    await file.parent.create(recursive: true);
    final document = {
      'version': _formatVersion,
      'favorites': [for (final favorite in favorites) favorite.toJson()],
    };
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(document),
      flush: true,
    );
  }
}
