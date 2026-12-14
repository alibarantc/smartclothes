import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/shopping/models/retailer.dart';
import 'package:smartclothes/features/shopping/models/shopping_budget.dart';
import 'package:smartclothes/features/shopping/models/shopping_list_item.dart';
import 'package:smartclothes/features/shopping/services/shopping_budget_service.dart';

String money(int minor, [String currency = defaultCurrency]) =>
    ShoppingBudgetService.format(minor, currencyCode: currency);

/// Generic icon per kind of shop (no logos are used).
IconData retailerIcon(Retailer retailer) => switch (retailer.kind) {
      RetailerKind.marketplace => Icons.storefront_outlined,
      RetailerKind.fashion => Icons.checkroom_outlined,
      RetailerKind.sports => Icons.directions_run,
    };

String formatDate(DateTime date) {
  final d = date.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.day)}.${two(d.month)}.${d.year}';
}

/// Budget, spending, remaining and a progress bar. Never blocks anything.
class BudgetSummaryCard extends StatelessWidget {
  const BudgetSummaryCard({super.key, required this.summary, this.onEdit});

  final BudgetSummary summary;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = summary;
    final limit = s.limitMinor;
    final remaining = s.remainingMinor;
    final over = s.overBudgetMinor;
    return Card(
      key: const ValueKey('shopping-budget-card'),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Bu ayın bütçesi',
                      style: theme.textTheme.titleMedium),
                ),
                if (onEdit != null)
                  TextButton(
                    key: const ValueKey('shopping-budget-edit'),
                    onPressed: onEdit,
                    child: Text(limit == null ? 'Bütçe belirle' : 'Düzenle'),
                  ),
              ],
            ),
            if (limit == null)
              const Text('Henüz bir aylık bütçe belirlemedin. İstersen '
                  'belirleyebilirsin; zorunlu değil.')
            else ...[
              Text('Bütçe: ${money(limit, s.currencyCode)}',
                  key: const ValueKey('shopping-budget-limit')),
              const SizedBox(height: AppSpacing.xs),
              LinearProgressIndicator(value: s.spentRatio),
              const SizedBox(height: AppSpacing.xs),
            ],
            Text('Bu ay harcanan: ${money(s.spentMinor, s.currencyCode)}',
                key: const ValueKey('shopping-budget-spent')),
            if (remaining != null)
              Text('Kalan: ${money(remaining, s.currencyCode)}',
                  key: const ValueKey('shopping-budget-remaining')),
            if (s.purchasesWithoutPrice > 0)
              Text('${s.purchasesWithoutPrice} satın almanın fiyatı '
                  'girilmedi; toplama eklenmedi.'),
            const SizedBox(height: AppSpacing.xs),
            Text(ShoppingBudgetService.plannedSentence(s),
                key: const ValueKey('shopping-planned')),
            if (s.otherCurrencyItems > 0)
              Text('${s.otherCurrencyItems} kayıt farklı para biriminde; '
                  'TL toplamına katılmadı.'),
            if (limit != null && over > 0)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  'Planladığın alışverişler bütçeni '
                  '${money(over, s.currencyCode)} aşıyor. Bu yalnızca bir '
                  'bilgilendirme.',
                  key: const ValueKey('shopping-over-budget'),
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Status and priority chips of an item.
class ShoppingItemBadges extends StatelessWidget {
  const ShoppingItemBadges({super.key, required this.item});

  final ShoppingListItem item;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xs,
        children: [
          Chip(
            label: Text(item.status.label),
            visualDensity: VisualDensity.compact,
          ),
          if (item.status.isActive)
            Chip(
              label: Text('Öncelik: ${item.priority.label}'),
              visualDensity: VisualDensity.compact,
            ),
        ],
      );
}

/// "Hedef fiyat" / "Satın alma fiyatı" — always labelled as the user's own
/// number, never as a store price.
String? priceLine(ShoppingListItem item) {
  final parts = <String>[
    if (item.targetPriceMinor != null)
      'Hedef fiyat: ${money(item.targetPriceMinor!, item.currencyCode)}',
    if (item.actualPriceMinor != null)
      'Satın alma fiyatı: ${money(item.actualPriceMinor!, item.currencyCode)}',
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

/// Turkish amount field: "1.250,50".
class MoneyField extends StatelessWidget {
  const MoneyField({
    super.key,
    required this.controller,
    required this.label,
    this.helper,
  });

  final TextEditingController controller;
  final String label;
  final String? helper;

  static String? validate(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    try {
      ShoppingBudgetService.parseMinor(value);
      return null;
    } on MoneyFormatException catch (error) {
      return error.message;
    }
  }

  static int? parse(String value) =>
      value.trim().isEmpty ? null : ShoppingBudgetService.parseMinor(value);

  static String initial(int? minor) {
    if (minor == null) return '';
    final text = ShoppingBudgetService.format(minor);
    return text.substring(0, text.length - 3);
  }

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: label,
          suffixText: 'TL',
          helperText: helper ?? 'Örnek: 1.250,50',
        ),
        validator: validate,
      );
}

/// Monthly budget dialog; returns the amount, `-1` to remove, or `null`.
Future<int?> showBudgetDialog(BuildContext context, {int? current}) =>
    showDialog<int>(
      context: context,
      builder: (_) => _BudgetDialog(current: current),
    );

class _BudgetDialog extends StatefulWidget {
  const _BudgetDialog({this.current});

  final int? current;

  @override
  State<_BudgetDialog> createState() => _BudgetDialogState();
}

class _BudgetDialogState extends State<_BudgetDialog> {
  late final TextEditingController _text =
      TextEditingController(text: MoneyField.initial(widget.current));
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Aylık bütçe'),
        content: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              MoneyField(
                key: const ValueKey('shopping-budget-field'),
                controller: _text,
                label: 'Bu ay için bütçe',
              ),
              const SizedBox(height: AppSpacing.sm),
              const Text('Bütçe yalnızca bilgilendirme içindir; hiçbir '
                  'kayıt engellenmez. Banka veya kart bilgisi istenmez.'),
            ],
          ),
        ),
        actions: [
          if (widget.current != null)
            TextButton(
              key: const ValueKey('shopping-budget-remove'),
              onPressed: () => Navigator.of(context).pop(-1),
              child: const Text('Kaldır'),
            ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            key: const ValueKey('shopping-budget-save'),
            onPressed: () {
              if (!_formKey.currentState!.validate()) return;
              final value = MoneyField.parse(_text.text);
              Navigator.of(context).pop(value ?? -1);
            },
            child: const Text('Kaydet'),
          ),
        ],
      );
}
