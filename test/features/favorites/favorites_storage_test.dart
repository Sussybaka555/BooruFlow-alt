import 'dart:convert';
import 'dart:io';

import 'package:booruflow/features/favorites/favorite_post.dart';
import 'package:booruflow/features/favorites/favorites_storage.dart';
import 'package:booruflow/src/rust/api/booru_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

FavoritePost _favorite({
  String postId = '42',
  String sourceId = 'yande',
  String sourceName = 'Yande.re',
}) => FavoritePost(
  postId: postId,
  sourceId: sourceId,
  sourceName: sourceName,
  previewUrl: 'https://example.invalid/preview.jpg',
  imageUrl: 'https://example.invalid/original.jpg',
  tags: const ['sky', 'blue_eyes'],
  width: 1920,
  height: 1080,
  rating: ContentRating.general,
  postKey: '$sourceId:$postId',
  previewMediaType: MediaType.jpeg,
  imageMediaType: MediaType.jpeg,
);

void main() {
  late Directory directory;
  late File file;
  late FavoritesStorageService storage;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('booruflow-favorites-');
    file = File(p.join(directory.path, FavoritesStorageService.fileName));
    storage = FavoritesStorageService(fileProvider: () async => file);
  });

  tearDown(() async => directory.delete(recursive: true));

  test('favorites are persisted as JSON with all post fields', () async {
    final favorite = _favorite();
    await storage.save([favorite]);

    final document = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    expect(document['version'], 1);
    final records = document['favorites'] as List<dynamic>;
    expect(records, hasLength(1));
    final record = records.single as Map<String, dynamic>;
    expect(record['postId'], '42');
    expect(record['sourceId'], 'yande');
    expect(record['sourceName'], 'Yande.re');
    expect(record['previewUrl'], favorite.previewUrl);
    expect(record['imageUrl'], favorite.imageUrl);
    expect(record['tags'], ['sky', 'blue_eyes']);
    expect(record['width'], 1920);
    expect(record['height'], 1080);
    expect(record['rating'], 'general');

    final loaded = await storage.load();
    expect(loaded, hasLength(1));
    expect(loaded.single.postId, favorite.postId);
    expect(loaded.single.sourceId, favorite.sourceId);
    expect(loaded.single.sourceName, favorite.sourceName);
    expect(loaded.single.previewUrl, favorite.previewUrl);
    expect(loaded.single.imageUrl, favorite.imageUrl);
    expect(loaded.single.tags, favorite.tags);
    expect(loaded.single.width, favorite.width);
    expect(loaded.single.height, favorite.height);
    expect(loaded.single.rating, favorite.rating);
  });

  test('a missing file is an empty collection and malformed rows are skipped', () async {
    expect(await storage.load(), isEmpty);

    await file.writeAsString(
      jsonEncode({
        'favorites': [
          {'postId': 'missing-required-fields'},
          _favorite().toJson(),
        ],
      }),
    );
    final loaded = await storage.load();
    expect(loaded, hasLength(1));
    expect(loaded.single.postId, '42');
  });

  test('later saves win when writes overlap', () async {
    await storage.save([_favorite(postId: 'first')]);
    await Future.wait([
      storage.save([_favorite(postId: 'second')]),
      storage.save([_favorite(postId: 'third')]),
    ]);

    final loaded = await storage.load();
    expect(loaded.single.postId, 'third');
  });
}
