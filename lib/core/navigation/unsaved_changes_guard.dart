import 'package:flutter/material.dart';

/// The shared "Değişiklikler kaydedilmedi" confirmation. Returns `true`
/// when the user chooses to leave.
Future<bool> confirmDiscardChanges(BuildContext context,
    {required Key discardKey}) async {
  final discard = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Değişiklikler kaydedilmedi'),
      content: const Text('Çıkarsan yaptığın değişiklikler kaybolacak.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Düzenlemeye dön'),
        ),
        TextButton(
          key: discardKey,
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Çık'),
        ),
      ],
    ),
  );
  return discard ?? false;
}

/// An editor with unsaved input, registered with the route it lives on.
/// Code that wants to close routes on the user's behalf (e.g. opening a
/// notification) asks every editor above its own route first, using the
/// editor's own exit confirmation.
mixin UnsavedChangesGuard<T extends StatefulWidget> on State<T> {
  static final List<UnsavedChangesGuard> _active = [];

  ModalRoute<dynamic>? _guardRoute;

  /// Whether leaving now would drop input.
  bool get hasUnsavedChanges;

  /// The editor's exit confirmation (same as for the back button).
  Future<bool> confirmDiscard();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _guardRoute = ModalRoute.of(context);
    if (!_active.contains(this)) _active.add(this);
  }

  @override
  void dispose() {
    _active.remove(this);
    super.dispose();
  }

  /// Asks editors on routes above [base], newest first. `false` as soon as
  /// one user wants to keep editing; editors without changes never ask.
  static Future<bool> confirmLeavingAbove(ModalRoute<dynamic>? base) async {
    for (final guard in _active.reversed.toList()) {
      final route = guard._guardRoute;
      if (!guard.mounted || route == null || route == base || !route.isActive) {
        continue;
      }
      if (!guard.hasUnsavedChanges) continue;
      if (!await guard.confirmDiscard()) return false;
    }
    return true;
  }
}
