import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/shopping/controllers/shopping_controller.dart';
import 'package:smartclothes/features/shopping/data/retailer_catalog.dart';
import 'package:smartclothes/features/shopping/models/shopping_list_item.dart';
import 'package:smartclothes/features/shopping/presentation/shopping_actions.dart';
import 'package:smartclothes/features/shopping/presentation/widgets/shopping_widgets.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_labels.dart';

/// Adds a product by hand, or edits a list item's details.
class ShoppingItemFormScreen extends StatefulWidget {
  const ShoppingItemFormScreen(
      {super.key, required this.controller, this.item});

  final ShoppingController controller;

  /// `null` adds a new manual item.
  final ShoppingListItem? item;

  @override
  State<ShoppingItemFormScreen> createState() => _ShoppingItemFormScreenState();
}

class _ShoppingItemFormScreenState extends State<ShoppingItemFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final ShoppingListItem? _item = widget.item;
  late final _name = TextEditingController(text: _item?.name ?? '');
  late final _color = TextEditingController(text: _item?.preferredColor ?? '');
  late final _size = TextEditingController(text: _item?.preferredSize ?? '');
  late final _brand = TextEditingController(text: _item?.preferredBrand ?? '');
  late final _notes = TextEditingController(text: _item?.notes ?? '');
  late final _price =
      TextEditingController(text: MoneyField.initial(_item?.targetPriceMinor));
  late ClothingCategory? _category = _item?.category;
  late ShoppingPriority _priority = _item?.priority ?? ShoppingPriority.normal;
  late String? _retailerId = _item?.preferredRetailerId;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_name, _color, _size, _brand, _notes, _price]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _clean(TextEditingController c) {
    final text = c.text.trim();
    return text.isEmpty ? null : text;
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final controller = widget.controller;
    final price = MoneyField.parse(_price.text);
    final existing = _item;
    final saved = await runShoppingAction(
      context,
      () => existing == null
          ? controller.addManual(
              name: _name.text,
              category: _category,
              preferredColor: _clean(_color),
              preferredSize: _clean(_size),
              preferredBrand: _clean(_brand),
              preferredRetailerId: _retailerId,
              targetPriceMinor: price,
              priority: _priority,
              notes: _clean(_notes),
            )
          : controller.updateItem(existing.withDetails(
              name: _name.text.trim(),
              category: _category,
              preferredColor: _clean(_color),
              preferredSize: _clean(_size),
              preferredBrand: _clean(_brand),
              preferredRetailerId: _retailerId,
              targetPriceMinor: price,
              priority: _priority,
              notes: _clean(_notes),
              updatedAt: existing.updatedAt,
            )),
      success: existing == null ? 'Listene eklendi.' : 'Kaydedildi.',
    );
    if (!mounted) return;
    if (saved != null) {
      Navigator.of(context).pop(saved);
    } else {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final retailers = [
      for (final r in retailerCatalog)
        if (r.isEnabled) r,
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(_item == null ? 'Ürün ekle' : 'Liste kaydını düzenle'),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            key: const ValueKey('shopping-item-form'),
            padding: const EdgeInsets.all(AppSpacing.md),
            children: [
              TextFormField(
                key: const ValueKey('shopping-item-name'),
                controller: _name,
                maxLength: ShoppingListItem.maxNameLength,
                decoration: const InputDecoration(labelText: 'Ürün adı'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Bir ad yaz.'
                    : null,
              ),
              DropdownButtonFormField<ClothingCategory?>(
                key: const ValueKey('shopping-item-category'),
                value: _category,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Kategori'),
                items: [
                  const DropdownMenuItem<ClothingCategory?>(
                      value: null, child: Text('Belirtilmedi')),
                  for (final c in ClothingCategory.values)
                    DropdownMenuItem<ClothingCategory?>(
                        value: c, child: Text(c.label)),
                ],
                onChanged: _item?.templateId != null
                    ? null // fixed by the Stil Kutusu template
                    : (value) => setState(() => _category = value),
              ),
              TextFormField(
                controller: _color,
                maxLength: ShoppingListItem.maxShortTextLength,
                decoration: const InputDecoration(labelText: 'Renk tercihi'),
              ),
              TextFormField(
                controller: _size,
                maxLength: ShoppingListItem.maxShortTextLength,
                decoration: const InputDecoration(labelText: 'Beden tercihi'),
              ),
              TextFormField(
                controller: _brand,
                maxLength: ShoppingListItem.maxShortTextLength,
                decoration: const InputDecoration(labelText: 'Marka tercihi'),
              ),
              DropdownButtonFormField<String?>(
                value: _retailerId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Mağaza tercihi'),
                items: [
                  const DropdownMenuItem<String?>(
                      value: null, child: Text('Fark etmez')),
                  for (final r in retailers)
                    DropdownMenuItem<String?>(
                        value: r.id, child: Text(r.displayName)),
                ],
                onChanged: (value) => setState(() => _retailerId = value),
              ),
              MoneyField(
                key: const ValueKey('shopping-item-price'),
                controller: _price,
                label: 'Hedef fiyat (isteğe bağlı)',
              ),
              const SizedBox(height: AppSpacing.sm),
              Text('Öncelik', style: Theme.of(context).textTheme.labelLarge),
              SegmentedButton<ShoppingPriority>(
                key: const ValueKey('shopping-item-priority'),
                segments: [
                  for (final p in ShoppingPriority.values)
                    ButtonSegment(value: p, label: Text(p.label)),
                ],
                selected: {_priority},
                onSelectionChanged: (value) =>
                    setState(() => _priority = value.first),
              ),
              TextFormField(
                controller: _notes,
                maxLength: ShoppingListItem.maxNotesLength,
                maxLines: 3,
                minLines: 1,
                decoration: const InputDecoration(labelText: 'Not'),
              ),
              const SizedBox(height: AppSpacing.md),
              FilledButton(
                key: const ValueKey('shopping-item-save'),
                onPressed: _saving ? null : _save,
                child: const Text('Kaydet'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
