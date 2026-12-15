import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/notifications/controllers/notification_controller.dart';
import 'package:smartclothes/features/notifications/models/notification_settings.dart';
import 'package:smartclothes/features/notifications/models/reminder_kind.dart';
import 'package:smartclothes/features/notifications/services/notification_scheduler.dart';

String _two(int v) => v.toString().padLeft(2, '0');

String formatNext(DateTime when) =>
    '${_two(when.day)}.${_two(when.month)}.${when.year} '
    '${weekdayLabel(when.weekday)} ${_two(when.hour)}:${_two(when.minute)}';

/// "Bildirimler": each reminder on/off with its time; all start off.
class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key, this.controller});

  final NotificationController? controller;

  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends State<NotificationSettingsScreen> {
  late final NotificationController _controller =
      widget.controller ?? NotificationController.instance;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
    // Coming back from the system settings: read the permission again.
    _lifecycle = AppLifecycleListener(onResume: _controller.refresh);
    WidgetsBinding.instance.addPostFrameCallback((_) => _controller.refresh());
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _controller.removeListener(_changed);
    super.dispose();
  }

  Future<void> _save(NotificationSettings next) async {
    final permission = await _controller.update(next);
    if (!mounted) return;
    final enabledNow = next.anyEnabled;
    if (enabledNow && permission == NotificationPermission.denied) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(
            content: Text('Bildirim izni verilmedi. İstersen cihaz '
                'ayarlarından açabilirsin.')));
    }
  }

  Future<ReminderTime?> _pickTime(ReminderTime current) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current.hour, minute: current.minute),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    return picked == null ? null : ReminderTime(picked.hour, picked.minute);
  }

  Widget _permissionBanner() {
    final permission = _controller.permission;
    final s = _controller.settings;
    if (permission == NotificationPermission.granted) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    if (permission == NotificationPermission.denied && s.anyEnabled) {
      return Card(
        key: const ValueKey('notifications-permission-denied'),
        color: theme.colorScheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Bildirim izni kapalı', style: theme.textTheme.titleSmall),
              const SizedBox(height: AppSpacing.xs),
              const Text('Hatırlatmalar planlanmadı. İzni cihaz '
                  'ayarlarından açtığında uygulamaya dönünce otomatik '
                  'planlanır.'),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: const ValueKey('notifications-open-settings'),
                  onPressed: _controller.openSystemSettings,
                  icon: const Icon(Icons.settings_outlined),
                  label: const Text('Ayarları aç'),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return const Padding(
      padding: EdgeInsets.only(bottom: AppSpacing.sm),
      child: Text('Bir hatırlatmayı açtığında bildirim izni istenir.',
          key: ValueKey('notifications-permission-info')),
    );
  }

  String _statusText(ReminderKind kind) {
    final status = _controller.statusOf(kind);
    final next = status.nextAt;
    return switch (status.state) {
      ReminderState.off => 'Kapalı',
      ReminderState.scheduled => [
          if (next != null) 'Sonraki: ${formatNext(next)}',
          if (status.message != null) status.message!,
        ].join(' · '),
      _ => status.message ?? '',
    };
  }

  Widget _card({
    required ReminderKind kind,
    required String description,
    required bool enabled,
    required ValueChanged<bool> onToggle,
    required ReminderTime time,
    required ValueChanged<ReminderTime> onTime,
    int? weekday,
    ValueChanged<int>? onWeekday,
  }) {
    final theme = Theme.of(context);
    return Card(
      key: ValueKey('notifications-card-${kind.name}'),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              key: ValueKey('notifications-switch-${kind.name}'),
              title: Text(kind.label),
              subtitle: Text(description),
              value: enabled,
              onChanged: onToggle,
            ),
            if (enabled) ...[
              if (weekday != null && onWeekday != null)
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                  child: DropdownButtonFormField<int>(
                    key: ValueKey('notifications-day-${kind.name}'),
                    value: weekday,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Gün'),
                    items: [
                      for (var d = 1; d <= 7; d++)
                        DropdownMenuItem(
                            value: d, child: Text(weekdayLabel(d))),
                    ],
                    onChanged: (value) {
                      if (value != null) onWeekday(value);
                    },
                  ),
                ),
              ListTile(
                key: ValueKey('notifications-time-${kind.name}'),
                leading: const Icon(Icons.schedule),
                title: const Text('Saat'),
                trailing: Text(time.label, style: theme.textTheme.titleMedium),
                onTap: () async {
                  final picked = await _pickTime(time);
                  if (picked != null) onTime(picked);
                },
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
                child: Text(_statusText(kind),
                    key: ValueKey('notifications-status-${kind.name}'),
                    style: theme.textTheme.bodySmall),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _controller.settings;
    final signedIn = _controller.ownerId != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Bildirimler')),
      body: SafeArea(
        child: !signedIn
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(AppSpacing.lg),
                  child: Text(
                      'Hatırlatmalar için giriş yap veya demo modunu aç.',
                      key: ValueKey('notifications-signed-out'),
                      textAlign: TextAlign.center),
                ),
              )
            : ListView(
                key: const ValueKey('notifications-settings'),
                padding: const EdgeInsets.all(AppSpacing.md),
                children: [
                  _permissionBanner(),
                  _card(
                    kind: ReminderKind.dailyOutfit,
                    description: 'Her gün seçtiğin saatte. Dokununca '
                        'Kombinler açılır ve öneri o anki hava durumuyla '
                        'hazırlanır.',
                    enabled: s.dailyEnabled,
                    onToggle: (v) => _save(s.copyWith(dailyEnabled: v)),
                    time: s.dailyTime,
                    onTime: (t) => _save(s.copyWith(dailyTime: t)),
                  ),
                  _card(
                    kind: ReminderKind.laundry,
                    description: 'Seçtiğin gün ve saatte; yalnızca kirli '
                        'parça varsa. Dokununca dolabın kirli filtresi '
                        'açılır.',
                    enabled: s.laundryEnabled,
                    onToggle: (v) => _save(s.copyWith(laundryEnabled: v)),
                    time: s.laundryTime,
                    onTime: (t) => _save(s.copyWith(laundryTime: t)),
                    weekday: s.laundryWeekday,
                    onWeekday: (d) => _save(s.copyWith(laundryWeekday: d)),
                  ),
                  _card(
                    kind: ReminderKind.unusedGarments,
                    description: 'Haftada bir; 30 gündür giyilmeyen parça '
                        'varsa ve kullanım geçmişin yeterliyse.',
                    enabled: s.unusedEnabled,
                    onToggle: (v) => _save(s.copyWith(unusedEnabled: v)),
                    time: s.unusedTime,
                    onTime: (t) => _save(s.copyWith(unusedTime: t)),
                    weekday: s.unusedWeekday,
                    onWeekday: (d) => _save(s.copyWith(unusedWeekday: d)),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Hatırlatmalar cihazın yerel saatine göre planlanır'
                    '${_controller.timeZone == null ? '' : ' (${_controller.timeZone})'}. '
                    'Android pil tasarrufu nedeniyle birkaç dakika gecikebilir. '
                    'Çamaşır ve kullanım hatırlatmaları tek seferliktir; '
                    'uygulamayı açtığında verine göre yeniden planlanır. '
                    'Bildirimlerde kıyafet adı, konum veya hesap bilgisi '
                    'yer almaz.',
                    key: const ValueKey('notifications-info'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
      ),
    );
  }
}
