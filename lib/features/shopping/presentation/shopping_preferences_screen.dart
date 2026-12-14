import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/shopping/controllers/shopping_controller.dart';
import 'package:smartclothes/features/shopping/data/retailer_catalog.dart';
import 'package:smartclothes/features/shopping/models/shopping_preferences.dart';
import 'package:smartclothes/features/shopping/presentation/shopping_actions.dart';
import 'package:smartclothes/features/shopping/presentation/widgets/shopping_widgets.dart';

/// "Alışveriş Tercihlerim": every field is optional.
class ShoppingPreferencesScreen extends StatefulWidget {
  const ShoppingPreferencesScreen({super.key, required this.controller});

  final ShoppingController controller;

  @override
  State<ShoppingPreferencesScreen> createState() =>
      _ShoppingPreferencesScreenState();
}

class _ShoppingPreferencesScreenState extends State<ShoppingPreferencesScreen> {
  final _formKey = GlobalKey<FormState>();
  late ShoppingPreferences _prefs = widget.controller.preferences;
  late final _preferredBrands =
      TextEditingController(text: _prefs.preferredBrands.join(', '));
  late final _avoidedBrands =
      TextEditingController(text: _prefs.avoidedBrands.join(', '));
  late final _preferredColors =
      TextEditingController(text: _prefs.preferredColors.join(', '));
  late final _avoidedColors =
      TextEditingController(text: _prefs.avoidedColors.join(', '));
  late final _bottomSize = TextEditingController(text: _prefs.bottomSize ?? '');
  late final _shoeSize = TextEditingController(text: _prefs.shoeSize ?? '');
  late final _customTop = TextEditingController(
      text: ShoppingPreferences.letterSizes.contains(_prefs.topSize)
          ? ''
          : _prefs.topSize ?? '');
  late final _budget = TextEditingController(
      text: MoneyField.initial(_prefs.monthlyBudgetMinor));
  late final _maxItem =
      TextEditingController(text: MoneyField.initial(_prefs.maxItemPriceMinor));
  late String? _topLetter =
      ShoppingPreferences.letterSizes.contains(_prefs.topSize)
          ? _prefs.topSize
          : null;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [
      _preferredBrands,
      _avoidedBrands,
      _preferredColors,
      _avoidedColors,
      _bottomSize,
      _shoeSize,
      _customTop,
      _budget,
      _maxItem,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  static List<String> _split(String text) => [
        for (final part in text.split(','))
          if (part.trim().isNotEmpty) part.trim(),
      ];

  static String? _clean(String text) =>
      text.trim().isEmpty ? null : text.trim();

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final value = ShoppingPreferences(
      preferredRetailerIds: _prefs.preferredRetailerIds,
      preferredBrands: _split(_preferredBrands.text),
      avoidedBrands: _split(_avoidedBrands.text),
      department: _prefs.department,
      topSize: _topLetter ?? _clean(_customTop.text),
      bottomSize: _clean(_bottomSize.text),
      shoeSize: _clean(_shoeSize.text),
      preferredColors: _split(_preferredColors.text),
      avoidedColors: _split(_avoidedColors.text),
      fit: _prefs.fit,
      monthlyBudgetMinor: MoneyField.parse(_budget.text),
      maxItemPriceMinor: MoneyField.parse(_maxItem.text),
    );
    final saved = await runShoppingAction(
        context, () => widget.controller.savePreferences(value),
        success: 'Alışveriş tercihlerin kaydedildi.');
    if (!mounted) return;
    if (saved != null) {
      Navigator.of(context).pop();
    } else {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final retailers = [
      for (final r in retailerCatalog)
        if (r.isEnabled) r,
    ];
    Widget heading(String text) => Padding(
          padding:
              const EdgeInsets.only(top: AppSpacing.md, bottom: AppSpacing.xs),
          child: Text(text, style: theme.textTheme.titleSmall),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Alışveriş Tercihlerim')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            key: const ValueKey('shopping-preferences'),
            padding: const EdgeInsets.all(AppSpacing.md),
            children: [
              const Text('Tüm alanlar isteğe bağlıdır. Beden bilgisi '
                  'yalnızca arama metnine eklenir; uyum garantisi değildir.'),
              heading('Tercih ettiğin mağazalar'),
              Wrap(
                spacing: AppSpacing.xs,
                children: [
                  for (final r in retailers)
                    FilterChip(
                      key: ValueKey('prefs-retailer-${r.id}'),
                      label: Text(r.displayName),
                      selected: _prefs.preferredRetailerIds.contains(r.id),
                      onSelected: (on) => setState(() {
                        final ids = [..._prefs.preferredRetailerIds]
                          ..remove(r.id);
                        if (on) ids.add(r.id);
                        _prefs = _prefs.copyWith(preferredRetailerIds: ids);
                      }),
                    ),
                ],
              ),
              heading('Reyon'),
              Wrap(
                spacing: AppSpacing.xs,
                children: [
                  for (final d in ShoppingDepartment.values)
                    ChoiceChip(
                      key: ValueKey('prefs-department-${d.name}'),
                      label: Text(d.label),
                      selected: _prefs.department == d,
                      onSelected: (_) => setState(
                          () => _prefs = _prefs.copyWith(department: d)),
                    ),
                ],
              ),
              heading('Kalıp'),
              Wrap(
                spacing: AppSpacing.xs,
                children: [
                  ChoiceChip(
                    label: const Text('Belirtme'),
                    selected: _prefs.fit == null,
                    onSelected: (_) => setState(
                        () => _prefs = _prefs.copyWith(clearFit: true)),
                  ),
                  for (final f in FitPreference.values)
                    ChoiceChip(
                      label: Text(f.label),
                      selected: _prefs.fit == f,
                      onSelected: (_) =>
                          setState(() => _prefs = _prefs.copyWith(fit: f)),
                    ),
                ],
              ),
              heading('Bedenler'),
              DropdownButtonFormField<String?>(
                key: const ValueKey('prefs-top-size'),
                value: _topLetter,
                decoration: const InputDecoration(labelText: 'Üst beden'),
                items: [
                  const DropdownMenuItem<String?>(
                      value: null, child: Text('Belirtme / özel')),
                  for (final s in ShoppingPreferences.letterSizes)
                    DropdownMenuItem<String?>(value: s, child: Text(s)),
                ],
                onChanged: (value) => setState(() => _topLetter = value),
              ),
              if (_topLetter == null)
                TextFormField(
                  controller: _customTop,
                  maxLength: ShoppingPreferences.maxSizeLength,
                  decoration: const InputDecoration(
                      labelText: 'Özel üst beden (ör. 38)'),
                ),
              TextFormField(
                controller: _bottomSize,
                maxLength: ShoppingPreferences.maxSizeLength,
                decoration: const InputDecoration(
                    labelText: 'Alt beden (ör. 32/32, M, 40)'),
              ),
              TextFormField(
                key: const ValueKey('prefs-shoe-size'),
                controller: _shoeSize,
                maxLength: ShoppingPreferences.maxSizeLength,
                decoration:
                    const InputDecoration(labelText: 'Ayakkabı numarası'),
              ),
              heading('Markalar ve renkler (virgülle ayır)'),
              TextFormField(
                controller: _preferredBrands,
                decoration:
                    const InputDecoration(labelText: 'Tercih ettiğin markalar'),
              ),
              TextFormField(
                controller: _avoidedBrands,
                decoration:
                    const InputDecoration(labelText: 'Kaçındığın markalar'),
              ),
              TextFormField(
                controller: _preferredColors,
                decoration:
                    const InputDecoration(labelText: 'Tercih ettiğin renkler'),
              ),
              TextFormField(
                controller: _avoidedColors,
                decoration:
                    const InputDecoration(labelText: 'Kaçındığın renkler'),
              ),
              heading('Bütçe'),
              MoneyField(
                key: const ValueKey('prefs-monthly-budget'),
                controller: _budget,
                label: 'Aylık alışveriş bütçesi',
              ),
              MoneyField(
                key: const ValueKey('prefs-max-item'),
                controller: _maxItem,
                label: 'Ürün başına en fazla',
              ),
              const SizedBox(height: AppSpacing.md),
              FilledButton(
                key: const ValueKey('prefs-save'),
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
