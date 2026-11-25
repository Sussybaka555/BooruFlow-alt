// app-owned: local favorites toggle.
import 'dart:async';

import 'package:booruflow/app/icons.g.dart';
import 'package:booruflow/features/favorites/favorites_logic.dart';
import 'package:booruflow/features/posts/models/post.dart';
import 'package:booruflow/intl/translations.g.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frost_ui/frost_ui.dart';

/// The heart control used by the post detail and the favorites grid.
class FavoriteToggleButton extends ConsumerWidget {
  const FavoriteToggleButton({
    required this.post,
    this.onMedia = false,
    super.key,
  });

  final Post post;
  final bool onMedia;

  Future<void> _toggle(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(favoritesProvider.notifier).toggle(post);
    } catch (error) {
      if (context.mounted) FrostToast.fromError(context, error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = Translations.of(context);
    final favorite = ref.watch(favoritesProvider).contains(post);
    final label = favorite
        ? labels.favorites.removeFromFavorites
        : labels.favorites.addToFavorites;
    final icon = FrostIconData.glyph(
      favorite ? BooruFlowIcons.heartFilled : BooruFlowIcons.heart,
    );
    if (onMedia) {
      return FrostButton.iconOnMedia(
        label: label,
        icon: icon,
        size: FrostControlSize.compact,
        onPressed: () => unawaited(_toggle(context, ref)),
      );
    }
    return FrostButton.icon(
      label: label,
      icon: icon,
      selected: favorite,
      onPressed: () => unawaited(_toggle(context, ref)),
    );
  }
}
