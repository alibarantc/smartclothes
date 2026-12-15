import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';

/// Small in-memory cache of garment photo loads, so collages and lists that
/// rebuild do not read the same photo again. Keyed by `updatedAt`, so an
/// edited garment (new photo) is loaded fresh. Holds one account's photos
/// at a time: the first load for another owner (account switch) drops the
/// previous account's photos from memory.
class GarmentPhotoCache {
  GarmentPhotoCache._();

  static const int _maxEntries = 64;
  static final LinkedHashMap<String, Future<Uint8List?>> _entries =
      LinkedHashMap<String, Future<Uint8List?>>();

  static String? _owner;

  static Future<Uint8List?> load(WardrobeImageStore store, ClothingItem item) {
    if (_owner != item.ownerId) {
      _entries.clear();
      _owner = item.ownerId;
    }
    final key = '${item.ownerId}/${item.id}/'
        '${item.updatedAt.millisecondsSinceEpoch}';
    final cached = _entries.remove(key);
    if (cached != null) {
      _entries[key] = cached;
      return cached;
    }
    final future = store
        .read(ownerId: item.ownerId, itemId: item.id)
        .then<Uint8List?>((bytes) => bytes, onError: (Object _) => null);
    _entries[key] = future;
    while (_entries.length > _maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    return future;
  }

  @visibleForTesting
  static int get debugLength => _entries.length;

  @visibleForTesting
  static void clear() {
    _entries.clear();
    _owner = null;
  }
}

/// The current session's photo store, or `null` when there is none.
WardrobeImageStore? currentImageStore() {
  try {
    return WardrobeImageStoreFactory.forCurrentSession();
  } catch (_) {
    return null;
  }
}

IconData categoryIcon(ClothingCategory category) => switch (category) {
      ClothingCategory.tops => Icons.checkroom_outlined,
      ClothingCategory.bottoms => Icons.straighten,
      ClothingCategory.outerwear => Icons.dry_cleaning_outlined,
      ClothingCategory.dresses => Icons.woman_outlined,
      ClothingCategory.shoes => Icons.directions_walk,
      ClothingCategory.accessories => Icons.watch_outlined,
      ClothingCategory.other => Icons.category_outlined,
    };

/// Decodes a photo at most at the size it is shown, instead of the camera's
/// full resolution (a 3024×4032 photo is ~46 MB once decoded). The longer
/// side may be up to twice the box's longer side so `BoxFit.cover` still has
/// enough pixels for photos up to a 2:1 aspect ratio.
@visibleForTesting
ImageProvider<Object> thumbnailProvider(
  ImageProvider<Object> source, {
  required double boxWidth,
  required double boxHeight,
  required double devicePixelRatio,
}) {
  final longest = boxWidth > boxHeight ? boxWidth : boxHeight;
  final target = (longest * devicePixelRatio * 2).ceil().clamp(1, 4096);
  return ResizeImage(
    source,
    width: target,
    height: target,
    policy: ResizeImagePolicy.fit,
    allowUpscaling: false,
  );
}

/// A garment photo with one consistent placeholder: the same box (size,
/// radius, colour) while loading, without a photo, when it cannot be read,
/// and — with a broken-link icon — when [item] is `null` (deleted garment).
class GarmentPhoto extends StatelessWidget {
  const GarmentPhoto({
    super.key,
    required this.item,
    this.images,
    this.size = 56,
    this.radius = 8,
    this.width,
  });

  final ClothingItem? item;
  final WardrobeImageStore? images;
  final double size;
  final double radius;

  /// Optional width for non-square tiles (height stays [size]).
  final double? width;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final garment = item;
    final w = width ?? size;
    Widget placeholder(IconData icon, Color color, {bool loading = false}) =>
        Container(
          key: loading ? const ValueKey('garment-photo-loading') : null,
          width: w,
          height: size,
          color: colors.surfaceContainerHighest,
          alignment: Alignment.center,
          child: Icon(icon,
              size: size * 0.42,
              color: loading ? color.withOpacity(0.35) : color),
        );

    final Widget content;
    if (garment == null) {
      content = placeholder(Icons.link_off, colors.error);
    } else {
      final icon = categoryIcon(garment.category);
      final fallback = placeholder(icon, colors.onSurfaceVariant);
      final store = images;
      if (garment.photoPath == null || store == null) {
        content = fallback;
      } else {
        content = FutureBuilder<Uint8List?>(
          future: GarmentPhotoCache.load(store, garment),
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return placeholder(icon, colors.onSurfaceVariant, loading: true);
            }
            final bytes = snapshot.data;
            if (bytes == null || bytes.isEmpty) return fallback;
            return Image(
              image: thumbnailProvider(
                MemoryImage(bytes),
                boxWidth: w,
                boxHeight: size,
                devicePixelRatio:
                    MediaQuery.maybeDevicePixelRatioOf(context) ?? 1,
              ),
              width: w,
              height: size,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => fallback,
            );
          },
        );
      }
    }
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox(width: w, height: size, child: content),
      ),
    );
  }
}
