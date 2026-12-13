import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';

/// Small in-memory cache of garment photo loads, so collages and lists that
/// rebuild do not read the same photo again. Keyed by `updatedAt`, so an
/// edited garment (new photo) is loaded fresh.
class GarmentPhotoCache {
  GarmentPhotoCache._();

  static const int _maxEntries = 64;
  static final LinkedHashMap<String, Future<Uint8List?>> _entries =
      LinkedHashMap<String, Future<Uint8List?>>();

  static Future<Uint8List?> load(WardrobeImageStore store, ClothingItem item) {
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
  static void clear() => _entries.clear();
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

/// A garment photo with placeholders: a category icon when there is no
/// photo or it fails to load, and a "missing" icon when [item] is `null`
/// (the garment was deleted).
class GarmentPhoto extends StatelessWidget {
  const GarmentPhoto({
    super.key,
    required this.item,
    this.images,
    this.size = 56,
    this.radius = 8,
  });

  final ClothingItem? item;
  final WardrobeImageStore? images;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final garment = item;
    Widget placeholder(IconData icon, Color color) => Container(
          width: size,
          height: size,
          color: colors.surfaceContainerHighest,
          alignment: Alignment.center,
          child: Icon(icon, size: size * 0.45, color: color),
        );

    final Widget content;
    if (garment == null) {
      content = placeholder(Icons.link_off, colors.error);
    } else {
      final fallback =
          placeholder(categoryIcon(garment.category), colors.primary);
      final store = images;
      if (garment.photoPath == null || store == null) {
        content = fallback;
      } else {
        content = FutureBuilder<Uint8List?>(
          future: GarmentPhotoCache.load(store, garment),
          builder: (context, snapshot) {
            final bytes = snapshot.data;
            if (bytes == null || bytes.isEmpty) return fallback;
            return Image.memory(
              bytes,
              width: size,
              height: size,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => fallback,
            );
          },
        );
      }
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(width: size, height: size, child: content),
    );
  }
}
