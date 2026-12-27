import 'dart:convert';

import 'package:booruflow/app/frost_config.dart';
import 'package:booruflow/core/settings/settings_service.dart';
import 'package:booruflow/features/booru/booru_logic.dart';
import 'package:booruflow/features/booru/services/booru_service.dart';
import 'package:booruflow/features/browse/widgets/browse_card.dart';
import 'package:booruflow/features/downloads/logic.dart';
import 'package:booruflow/features/downloads/models/booru_download_item.dart';
import 'package:booruflow/features/favorites/favorites_page.dart';
import 'package:booruflow/features/favorites/favorites_repository.dart';
import 'package:booruflow/features/favorites/logic.dart';
import 'package:booruflow/intl/translations.g.dart';
import 'package:booruflow/shared/app_navigation.dart';
import 'package:booruflow/src/rust/api/booru_download.dart';
import 'package:booruflow/src/rust/api/booru_engine.dart';
import 'package:booruflow/src/rust/api/booru_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frost_ui/frost_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/frost_app_layers.dart';
import '../discovery/search_interaction_test.dart' show testSource;
import 'favorites_repository_test.dart' show favoritePost;

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

class _Store implements SettingsServiceStore {
  final values = <String, dynamic>{};
  @override
  Map<String, dynamic> load() => Map.of(values);
  @override
  Future<void> write(String key, dynamic value) async => values[key] = value;
}

class _Downloads extends DownloadItems {
  @override
  List<BooruDownloadItem> build() => const [];
}

class _Engine implements BooruEngine {
  @override
  Future<MediaRequest> prepareMediaUrl({
    required String sourceId,
    required String postId,
    required MediaVariantKind variant,
    required String url,
    required bool allowDiskCache,
  }) async => MediaRequest(
    sourceId: sourceId,
    postId: postId,
    variant: variant,
    url: url,
    headers: [],
    routeKey: 'test',
    cacheKey: 'favorite-$sourceId-$postId-${variant.name}',
    authRevision: 0,
    routeRevision: '0',
    allowDiskCache: false,
  );
  @override
  Stream<MediaFetchEvent> streamMedia({
    required MediaRequest request,
    required MediaCancel cancel,
  }) async* {
    final bytes = base64Decode(_png);
    yield MediaFetchEvent.chunk(
      bytes: bytes,
      receivedBytesDecimal: '${bytes.length}',
      totalBytesDecimal: '${bytes.length}',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Service extends BooruService {
  @override
  final _Engine engine = _Engine();
}

void main() {
  late FavoritesRepository repository;
  late _Service service;

  setUp(() async {
    await SettingsService.initialize(store: _Store());
    LocaleSettings.setLocaleSync(AppLocale.en);
    final sources = [testSource('yande'), testSource('konachan')];
    service = _Service()..useSourcesForTesting(sources);
    BooruService.instance.useSourcesForTesting(sources);
    repository = FavoritesRepository(
      open: () async => MemoryFavoritesStorage(),
    );
  });

  Future<void> settle(WidgetTester tester) async {
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> pumpPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1147, 717);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const FavoritesPage()),
        GoRoute(
          path: AppRoute.postDetail.path,
          name: AppRoute.postDetail.name,
          builder: (_, _) => const SizedBox(),
        ),
      ],
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      router.dispose();
    });
    await tester.pumpWidget(
      TranslationProvider(
        child: ProviderScope(
          overrides: [
            booruServiceProvider.overrideWithValue(service),
            downloadItemsProvider.overrideWith(_Downloads.new),
            favoritesRepositoryProvider.overrideWithValue(repository),
          ],
          child: FrostScope(
            config: appFrostConfig,
            child: MaterialApp.router(
              routerConfig: router,
              theme: FrostTheme.build(
                config: appFrostConfig,
                brightness: Brightness.light,
                platform: TargetPlatform.windows,
                locale: const Locale('en'),
              ),
              builder: (context, child) =>
                  FrostLayoutScope(child: frostAppLayers(child!)),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  List<String> shown(WidgetTester tester) => [
    for (final card in tester.widgetList<BrowseCard>(find.byType(BrowseCard)))
      '${card.post.sourceId}#${card.post.id}',
  ];

  testWidgets(
    'favorite tags keep editing focus through filtering and completion',
    (tester) async {
      await repository.add(
        favoritePost('yande', '1', names: ['Blue Sky', 'cloud']),
      );
      await repository.add(
        favoritePost('yande', '2', names: ['blue_sky', 'cloudy']),
      );
      await repository.add(favoritePost('yande', '3', names: ['azure_sky']));
      await pumpPage(tester);

      final editor = find.byType(EditableText);
      await tester.showKeyboard(editor);
      await settle(tester);
      final field = tester.widget<EditableText>(editor);
      void expectEditing(String text) {
        final current = tester.widget<EditableText>(editor);
        expect(current.focusNode, same(field.focusNode));
        expect(current.focusNode.hasFocus, isTrue);
        expect(current.controller.text, text);
        expect(tester.testTextInput.isVisible, isTrue);
      }

      // Use the existing input connection. tester.enterText would refocus it.
      for (final text in ['s', 'sK', 'sKz', 'sK']) {
        tester.testTextInput.enterText(text);
        await settle(tester);
        expectEditing(text);
        expect(shown(tester), isEmpty);
      }
      final rows = find.byType(FrostSearchSuggestionRow);
      expect(
        tester
            .widgetList<FrostSearchSuggestionRow>(rows)
            .map((row) => row.label),
        ['blue_sky', 'azure_sky'],
      );
      await tester.tap(rows.first);
      await settle(tester);
      expectEditing('blue_sky ');
      expect(shown(tester), hasLength(2));

      tester.testTextInput.enterText('blue_sky cl');
      await settle(tester);
      expectEditing('blue_sky cl');
      await tester.tap(rows.first);
      await settle(tester);
      expectEditing('blue_sky cloud ');
      expect(shown(tester), ['yande#1']);

      await tester.tap(
        find
            .byWidgetPredicate(
              (w) => w is FrostButton && w.label == t.frost.clearText,
            )
            .hitTestable(),
      );
      await settle(tester);
      expectEditing('');
      expect(shown(tester), hasLength(3));
    },
  );

  testWidgets('favorites list newest first and follow every change', (
    tester,
  ) async {
    final start = DateTime(2026);
    await repository.add(favoritePost('yande', '1'), at: start);
    await repository.add(
      favoritePost('konachan', '1'),
      at: start.add(const Duration(seconds: 1)),
    );
    await repository.add(
      favoritePost('yande', '2'),
      at: start.add(const Duration(seconds: 2)),
    );
    await pumpPage(tester);
    expect(shown(tester), ['yande#2', 'konachan#1', 'yande#1']);

    // One source at a time.
    await tester.tap(find.text(t.favorites.allSources));
    await settle(tester);
    await tester.tap(find.text('konachan').last);
    await settle(tester);
    expect(shown(tester), ['konachan#1']);

    // Removing the last favorite of that source shows every source again.
    await tester.longPress(find.byType(BrowseCard));
    await settle(tester);
    await tester.tap(find.text(t.favorites.remove));
    await settle(tester);
    expect(shown(tester), ['yande#2', 'yande#1']);
    expect(repository.contains((sourceId: 'konachan', postId: '1')), isFalse);

    // A favorite added elsewhere appears without a refresh.
    await repository.add(favoritePost('konachan', '3'), at: DateTime(2027));
    await settle(tester);
    expect(shown(tester), ['konachan#3', 'yande#2', 'yande#1']);

    // Batch download takes the favorites, named after them.
    final semantics = tester.ensureSemantics();
    await tester.tap(find.bySemanticsLabel(t.batchDownload.title));
    await settle(tester);
    expect(find.text(t.batchDownload.limitLabel), findsOneWidget);
    expect(find.text(t.navigation.favorites), findsWidgets);
    semantics.dispose();
    expect(tester.takeException(), isNull);
  });

  testWidgets('no favorites shows the empty state and no batch download', (
    tester,
  ) async {
    await pumpPage(tester);
    expect(find.text(t.favorites.empty), findsOneWidget);
    expect(find.text(t.favorites.emptyMessage), findsOneWidget);
    final semantics = tester.ensureSemantics();
    await tester.tap(find.bySemanticsLabel(t.batchDownload.title));
    await settle(tester);
    expect(find.text(t.batchDownload.limitLabel), findsNothing);
    semantics.dispose();
    expect(tester.takeException(), isNull);
  });
}
