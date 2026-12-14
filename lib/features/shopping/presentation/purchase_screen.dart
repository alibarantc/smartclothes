import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/shopping/data/retailer_catalog.dart';
import 'package:smartclothes/features/shopping/models/shopping_list_item.dart';
import 'package:smartclothes/features/shopping/presentation/widgets/shopping_widgets.dart';
import 'package:smartclothes/features/shopping/repositories/shopping_repository.dart';

class PurchaseResult {
  const PurchaseResult({required this.details, required this.addToWardrobe});

  final PurchaseDetails details;
  final bool addToWardrobe;
}

/// "Satın aldım": the user enters what they actually bought. All optional
/// except the date; no payment data is asked for.
class PurchaseScreen extends StatefulWidget {
  const PurchaseScreen({super.key, required this.item, this.clock});

  final ShoppingListItem item;
  final DateTime Function()? clock;

  @override
  State<PurchaseScreen> createState() => _PurchaseScreenState();
}

class _PurchaseScreenState extends State<PurchaseScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _price = TextEditingController(
      text: MoneyField.initial(widget.item.targetPriceMinor));
  late final TextEditingController _brand =
      TextEditingController(text: widget.item.preferredBrand ?? '');
  late final TextEditingController _size =
      TextEditingController(text: widget.item.preferredSize ?? '');
  late final TextEditingController _notes =
      TextEditingController(text: widget.item.notes ?? '');
  late DateTime _date = (widget.clock ?? DateTime.now)();
  late String? _retailerId = widget.item.preferredRetailerId;
  bool _addToWardrobe = true;
  bool _submitted = false;

  @override
  void dispose() {
    _price.dispose();
    _brand.dispose();
    _size.dispose();
    _notes.dispose();
    super.dispose();
  }

  String? _clean(TextEditingController c) {
    final text = c.text.trim();
    return text.isEmpty ? null : text;
  }

  Future<void> _pickDate() async {
    final now = (widget.clock ?? DateTime.now)();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(now.year - 5),
      lastDate: now,
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  void _submit() {
    if (_submitted || !_formKey.currentState!.validate()) return;
    _submitted = true; // a double tap submits once
    final now = (widget.clock ?? DateTime.now)();
    final sameDay = _date.year == now.year &&
        _date.month == now.month &&
        _date.day == now.day;
    Navigator.of(context).pop(PurchaseResult(
      details: PurchaseDetails(
        purchasedAt:
            sameDay ? now : DateTime(_date.year, _date.month, _date.day, 12),
        actualPriceMinor: MoneyField.parse(_price.text),
        retailerId: _retailerId,
        brand: _clean(_brand),
        size: _clean(_size),
        notes: _clean(_notes),
      ),
      addToWardrobe: _addToWardrobe && widget.item.linkedClothingItemId == null,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final retailers = [
      for (final r in retailerCatalog)
        if (r.isEnabled) r,
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Satın aldım')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            key: const ValueKey('purchase-form'),
            padding: const EdgeInsets.all(AppSpacing.md),
            children: [
              Text(widget.item.name,
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: AppSpacing.md),
              MoneyField(
                key: const ValueKey('purchase-price'),
                controller: _price,
                label: 'Satın alma fiyatı (isteğe bağlı)',
                helper: 'Boş bırakırsan fiyat "belirtilmedi" sayılır.',
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Satın alma tarihi'),
                subtitle: Text(formatDate(_date)),
                trailing: const Icon(Icons.calendar_today_outlined),
                onTap: _pickDate,
              ),
              DropdownButtonFormField<String?>(
                key: const ValueKey('purchase-retailer'),
                value: _retailerId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Mağaza'),
                items: [
                  const DropdownMenuItem<String?>(
                      value: null, child: Text('Belirtmek istemiyorum')),
                  for (final r in retailers)
                    DropdownMenuItem<String?>(
                        value: r.id, child: Text(r.displayName)),
                ],
                onChanged: (value) => setState(() => _retailerId = value),
              ),
              TextFormField(
                controller: _brand,
                maxLength: ShoppingListItem.maxShortTextLength,
                decoration: const InputDecoration(labelText: 'Marka'),
              ),
              TextFormField(
                controller: _size,
                maxLength: ShoppingListItem.maxShortTextLength,
                decoration: const InputDecoration(labelText: 'Beden'),
              ),
              TextFormField(
                controller: _notes,
                maxLength: ShoppingListItem.maxNotesLength,
                maxLines: 3,
                minLines: 1,
                decoration: const InputDecoration(labelText: 'Not'),
              ),
              if (widget.item.linkedClothingItemId == null)
                SwitchListTile(
                  key: const ValueKey('purchase-add-to-wardrobe'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Gardırobuma ekle'),
                  subtitle: const Text('Kıyafet düzenleme ekranı açılır; '
                      'kaydetmeden dolaba eklenmez.'),
                  value: _addToWardrobe,
                  onChanged: (value) => setState(() => _addToWardrobe = value),
                ),
              const SizedBox(height: AppSpacing.md),
              FilledButton(
                key: const ValueKey('purchase-save'),
                onPressed: _submit,
                child: const Text('Satın almayı kaydet'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
