import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/core/widgets/smart_card.dart';
import 'package:smartclothes/core/widgets/smart_section_header.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/shopping/controllers/shopping_controller.dart';
import 'package:smartclothes/features/style_box/controllers/style_box_controller.dart';
import 'package:smartclothes/features/style_box/presentation/style_box_screen.dart';
import 'package:smartclothes/features/style_box/presentation/widgets/style_box_widgets.dart';

/// Compact home preview. The home screen never waits for the analysis: it
/// shows a placeholder line until the result is there.
class HomeStyleBoxSection extends StatefulWidget {
  const HomeStyleBoxSection({
    super.key,
    this.controller,
    this.ownerId,
    this.onAddClothes,
    this.shoppingController,
  });

  /// Defaults to [ShoppingController.instance].
  final ShoppingController? shoppingController;

  final StyleBoxController? controller;
  final String? ownerId;
  final VoidCallback? onAddClothes;

  @override
  State<HomeStyleBoxSection> createState() => _HomeStyleBoxSectionState();
}

class _HomeStyleBoxSectionState extends State<HomeStyleBoxSection> {
  late final StyleBoxController _controller =
      widget.controller ?? StyleBoxController.instance;
  late final ShoppingController _shopping =
      widget.shoppingController ?? ShoppingController.instance;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
    _shopping.addListener(_onChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final auth = AuthService.instance;
      final owner = widget.ownerId ??
          (auth.isDemoMode.value ? 'demo' : auth.currentUser?.uid);
      _controller.initialize(owner);
      _shopping.initialize(owner);
    });
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _shopping.removeListener(_onChanged);
    super.dispose();
  }

  /// Short shopping lines, only from the user's real list and budget.
  List<String> _shoppingLines() {
    if (_shopping.status != ShoppingLoadStatus.ready) return const [];
    final active = _shopping.activeItems.length;
    if (active == 0) return const [];
    final fitting = _shopping.itemsWithinBudget;
    return [
      'İstek listende $active parça var.',
      if (fitting > 0) '$fitting ürün belirlediğin bütçeye uygun.',
    ];
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _openStyleBox() => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => StyleBoxScreen(
          controller: _controller,
          shoppingController: widget.shoppingController,
          onAddClothes: widget.onAddClothes,
        ),
      ));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final result = _controller.result;
    final top = result?.top ?? const [];
    final String headline;
    String? detail;
    if (_controller.status == StyleBoxStatus.unavailable) {
      headline = 'Giriş yaptığında dolabına özel öneriler burada görünür.';
    } else if (result == null) {
      headline = _controller.status == StyleBoxStatus.error
          ? 'Öneriler şu an hazırlanamadı.'
          : 'Dolabın analiz ediliyor…';
    } else if (result.analysis.isEmpty) {
      headline = 'Önerilere başlamak için dolabına kıyafet ekle.';
    } else if (top.isEmpty) {
      headline = 'Gardırobun mevcut ihtiyaçlarını iyi karşılıyor.';
    } else {
      headline = 'Gardırobun için ${top.length} önerimiz var.';
      final best = top.first;
      detail = best.potential.newOutfits > 0
          ? '${best.template.name} ile ${best.potential.newOutfits} yeni '
              'kombin oluşturabilirsin.'
          : best.potentialLabel;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SmartSectionHeader(
          title: 'Stil Kutusu',
          subtitle: 'Dolabına göre eksik parçalar ve kombin potansiyeli',
        ),
        SmartCard(
          key: const ValueKey('home-style-box'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(headline,
                  key: const ValueKey('home-style-box-headline'),
                  style: theme.textTheme.titleSmall),
              if (detail != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(detail,
                      key: const ValueKey('home-style-box-detail'),
                      style: theme.textTheme.bodySmall),
                ),
              if (top.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                for (final r in top.take(3))
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                    child: Row(
                      children: [
                        TemplateTile(template: r.template, size: 40),
                        const SizedBox(width: AppSpacing.sm),
                        // Name and priority stacked: no overflow with
                        // large text on narrow screens.
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(r.template.name,
                                  maxLines: 2, overflow: TextOverflow.ellipsis),
                              PriorityChip(recommendation: r),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              for (final line in _shoppingLines())
                Text(line,
                    key: ValueKey('home-shopping-${line.split(' ').first}'),
                    style: theme.textTheme.bodySmall),
              if (_controller.status != StyleBoxStatus.unavailable)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    key: const ValueKey('home-style-box-open'),
                    onPressed: _openStyleBox,
                    icon: const Icon(Icons.inventory_2_outlined, size: 18),
                    label: const Text('Stil Kutusunu Aç'),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
