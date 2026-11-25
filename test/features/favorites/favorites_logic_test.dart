import 'dart:io';

import 'package:booruflow/features/booru/booru_logic.dart';
import 'package:booruflow/features/favorites/favorites_logic.dart';
import 'package:booruflow/features/favorites/favorites_storage.dart';
import 'package:booruflow/features/posts/models/post.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../support/browse_support.dart';
import '../discovery/search_interaction_test.dart' show testSource;

void main() {
  test('a post can be favorited, persisted, and removed', () async {
    final directory = await Directory.systemTemp.createTemp(
      'booruflow-favorite-state-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = File(p.join(directory.path, FavoritesStorageService.fileName));
    final storage = FavoritesStorageService(fileProvider: () async => file);
    final booru = PendingMediaService()
      ..useSourcesForTesting([testSource('yande')]);
    final container = ProviderContainer(
      overrides: [
        favoritesStorageServiceProvider.overrideWithValue(storage),
        booruServiceProvider.overrideWithValue(booru),
      ],
    );
    addTearDown(container.dispose);

    final post = Post(browsePost(7));
    final notifier = container.read(favoritesProvider.notifier);
    expect(await notifier.toggle(post), isTrue);

    var state = container.read(favoritesProvider);
    expect(state.items, hasLength(1));
    expect(state.contains(post), isTrue);
    expect(state.items.single.postId, '7');
    expect(state.items.single.sourceId, 'yande');
    expect(state.items.single.sourceName, 'yande');
    expect(state.items.single.previewUrl, post.previewUrl);
    expect(state.items.single.imageUrl, post.originalMedia.url);
    expect(await storage.load(), hasLength(1));

    expect(await notifier.toggle(post), isFalse);
    state = container.read(favoritesProvider);
    expect(state.items, isEmpty);
    expect(state.contains(post), isFalse);
    expect(await storage.load(), isEmpty);
  });
}
