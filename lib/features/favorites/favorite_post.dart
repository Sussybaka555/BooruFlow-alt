import 'package:booruflow/features/posts/media_presentation.dart';
import 'package:booruflow/features/posts/models/post.dart';
import 'package:booruflow/src/rust/api/booru_models.dart';

/// A locally saved post. The saved data is enough to show the post in the
/// favorites grid and open its detail without relying on a live feed.
class FavoritePost {
  FavoritePost({
    required this.postId,
    required this.sourceId,
    required this.sourceName,
    required this.previewUrl,
    required this.imageUrl,
    required List<String> tags,
    required this.width,
    required this.height,
    required this.rating,
    this.postKey,
    this.previewMediaType,
    this.imageMediaType,
  }) : tags = List.unmodifiable(tags);

  factory FavoritePost.fromPost(
    Post post, {
    required String sourceName,
  }) {
    final dimensions = post.dimensions;
    return FavoritePost(
      postId: post.id,
      sourceId: post.sourceId,
      sourceName: sourceName,
      previewUrl: post.previewUrl,
      imageUrl: post.originalMedia.url,
      tags: [for (final tag in post.data.tags) tag.name],
      width: dimensions?.$1 ?? post.width,
      height: dimensions?.$2 ?? post.height,
      rating: post.rating,
      postKey: post.postKey,
      previewMediaType: postMediaType(post.displayMedia),
      imageMediaType: postMediaType(post.originalMedia),
    );
  }

  final String postId;
  final String sourceId;
  final String sourceName;
  final String previewUrl;
  final String imageUrl;
  final List<String> tags;
  final int width;
  final int height;
  final ContentRating rating;
  final String? postKey;
  final MediaType? previewMediaType;
  final MediaType? imageMediaType;

  /// A post's identity across the sites that may use the same numeric id.
  String get key => '$sourceId:$postId';

  Map<String, Object?> toJson() => {
    'postId': postId,
    'sourceId': sourceId,
    'sourceName': sourceName,
    'previewUrl': previewUrl,
    'imageUrl': imageUrl,
    'tags': tags,
    'width': width,
    'height': height,
    'rating': rating.name,
    if (postKey case final key?) 'postKey': key,
    if (previewMediaType case final type?) 'previewMediaType': type.name,
    if (imageMediaType case final type?) 'imageMediaType': type.name,
  };

  static FavoritePost? fromJson(Object? value) {
    if (value is! Map) return null;
    final postId = _string(value['postId']);
    final sourceId = _string(value['sourceId']);
    final previewUrl = _string(value['previewUrl']);
    final imageUrl = _string(value['imageUrl']);
    if (postId == null ||
        sourceId == null ||
        previewUrl == null ||
        imageUrl == null) {
      return null;
    }
    final rawTags = value['tags'];
    final tags = rawTags is List
        ? [for (final tag in rawTags) if (tag is String) tag]
        : const <String>[];
    final ratingName = _string(value['rating']);
    final rating = ContentRating.values
        .where((rating) => rating.name == ratingName)
        .firstOrNull;
    return FavoritePost(
      postId: postId,
      sourceId: sourceId,
      sourceName: _string(value['sourceName']) ?? sourceId,
      previewUrl: previewUrl,
      imageUrl: imageUrl,
      tags: tags,
      width: _positiveInt(value['width']) ?? 1,
      height: _positiveInt(value['height']) ?? 1,
      rating: rating ?? ContentRating.unknown,
      postKey: _string(value['postKey']),
      previewMediaType: _mediaType(value['previewMediaType']),
      imageMediaType: _mediaType(value['imageMediaType']),
    );
  }

  /// Rebuilds the post model used by the existing cards and detail page.
  Post toPost() {
    final previewType =
        previewMediaType ??
        mediaTypeForExtension(_extension(previewUrl)) ??
        MediaType.jpeg;
    final imageType =
        imageMediaType ??
        mediaTypeForExtension(_extension(imageUrl)) ??
        MediaType.jpeg;
    return Post(
      BooruPost(
        sourceId: sourceId,
        postId: postId,
        postKey: postKey ?? key,
        rating: rating,
        width: width,
        height: height,
        tags: [
          for (final tag in tags)
            BooruTag(name: tag, category: TagCategory.general),
        ],
        media: [
          MediaVariant(
            kind: MediaVariantKind.preview,
            url: previewUrl,
            width: width,
            height: height,
            mediaType: previewType,
            extension_: _extension(previewUrl),
          ),
          MediaVariant(
            kind: MediaVariantKind.original,
            url: imageUrl,
            width: width,
            height: height,
            mediaType: imageType,
            extension_: _extension(imageUrl),
          ),
        ],
        flags: const PostFlags(
          hasChildren: false,
          isPending: false,
          isDeleted: false,
          isAiGenerated: false,
        ),
      ),
    );
  }
}

String? _string(Object? value) {
  if (value is! String) return null;
  final text = value.trim();
  return text.isEmpty ? null : text;
}

int? _positiveInt(Object? value) {
  if (value is! num) return null;
  final result = value.toInt();
  return result > 0 ? result : null;
}

MediaType? _mediaType(Object? value) {
  final name = _string(value);
  if (name == null) return null;
  return MediaType.values.where((type) => type.name == name).firstOrNull;
}

String? _extension(String url) {
  final path = Uri.tryParse(url)?.path;
  if (path == null) return null;
  final name = path.split('/').last;
  final dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) return null;
  return name.substring(dot + 1);
}
