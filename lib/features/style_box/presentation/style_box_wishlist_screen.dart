import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/style_box/controllers/style_box_controller.dart';
import 'package:smartclothes/features/style_box/presentation/style_box_actions.dart';
import 'package:smartclothes/features/style_box/presentation/style_box_detail_screen.dart';
import 'package:smartclothes/features/style_box/presentation/widgets/style_box_widgets.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_labels.dart';
import 'package:smartclothes/features/wardrobe/repositories/wardrobe_repository.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';

/// Saved suggestions.
class StyleBoxWishlistScreen extends StatefulWidget {
  const StyleBoxWishlistScreen({
    super.key,
    required this.controller,
    this.images,
    this.wardrobeRepository,
  });

  final StyleBoxController controller;
  final WardrobeImageStore? images;
  final WardrobeRepository? wardrobeRepository;

  @override
  State<StyleBoxWishlistScreen> createState() => _StyleBoxWishlistScreenState();
}

class _StyleBoxWishlistScreenState extends State<StyleBoxWishlistScreen> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final wishlist = widget.controller.wishlist;
    return Scaffold(
      appBar: AppBar(title: const Text('İstek listem')),
      body: SafeArea(
        child: wishlist.isEmpty
            ? const Center(
                key: ValueKey('style-box-wishlist-empty'),
                child: Padding(
                  padding: EdgeInsets.all(AppSpacing.lg),
                  child: Text(
                    'İstek listen boş. Stil Kutusu önerilerindeki yer imi '
                    'simgesiyle kaydedebilirsin.',
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : ListView(
                key: const ValueKey('style-box-wishlist'),
                padding: const EdgeInsets.all(AppSpacing.md),
                children: [
                  for (final template in wishlist)
                    Card(
                      child: ListTile(
                        key: ValueKey('style-box-wishlist-row-${template.id}'),
                        leading: TemplateTile(template: template, size: 44),
                        title: Text(template.name),
                        subtitle: Text(
                          widget.controller.result
                                  ?.byTemplate(template.id)
                                  ?.potentialLabel ??
                              '${template.category.label} · ${template.color}',
                        ),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => StyleBoxDetailScreen(
                              controller: widget.controller,
                              templateId: template.id,
                              images: widget.images,
                              wardrobeRepository: widget.wardrobeRepository,
                            ),
                          ),
                        ),
                        trailing: IconButton(
                          key: ValueKey(
                              'style-box-wishlist-remove-${template.id}'),
                          tooltip: 'İstek listesinden çıkar',
                          icon: const Icon(Icons.bookmark_remove_outlined),
                          onPressed: () => runStyleBoxAction(
                            context,
                            () => widget.controller
                                .removeFromWishlist(template.id),
                            success: 'İstek listesinden çıkarıldı.',
                          ),
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
