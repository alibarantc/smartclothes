import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/features/saved_outfits/controllers/saved_outfits_controller.dart';
import 'package:smartclothes/features/saved_outfits/presentation/widgets/outfit_widgets.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';
import 'package:smartclothes/features/wardrobe/widgets/garment_photo.dart';
import 'package:smartclothes/features/wear_history/controllers/wear_history_controller.dart';
import 'package:smartclothes/features/wear_history/models/wear_history_entry.dart';
import 'package:smartclothes/features/wear_history/presentation/wear_entry_detail_screen.dart';
import 'package:smartclothes/features/wear_history/presentation/widgets/wear_formatting.dart';
import 'package:smartclothes/features/wear_history/repositories/wear_history_repository.dart';

enum WearFilterKind { all, last7, last30, thisMonth, range, garment, outfit }

/// Which records the list shows.
class WearFilter {
  const WearFilter.all()
      : kind = WearFilterKind.all,
        from = null,
        to = null,
        id = null,
        label = null;

  const WearFilter._(this.kind, {this.from, this.to, this.id, this.label});

  factory WearFilter.lastDays(int days, DateTime now) {
    final today = dateOnly(now.toLocal());
    return WearFilter._(
      days == 7 ? WearFilterKind.last7 : WearFilterKind.last30,
      from: today.subtract(Duration(days: days - 1)),
      to: today,
    );
  }

  factory WearFilter.thisMonth(DateTime now) {
    final today = dateOnly(now.toLocal());
    return WearFilter._(WearFilterKind.thisMonth,
        from: DateTime(today.year, today.month), to: today);
  }

  factory WearFilter.range(DateTimeRange range) =>
      WearFilter._(WearFilterKind.range,
          from: dateOnly(range.start), to: dateOnly(range.end));

  factory WearFilter.garment(String id, String name) =>
      WearFilter._(WearFilterKind.garment, id: id, label: name);

  factory WearFilter.outfit(String id, String name) =>
      WearFilter._(WearFilterKind.outfit, id: id, label: name);

  final WearFilterKind kind;
  final DateTime? from;
  final DateTime? to;
  final String? id;
  final String? label;
}

/// "Kullanım Geçmişi": list (grouped by day, paged) and monthly calendar.
class WearHistoryScreen extends StatefulWidget {
  const WearHistoryScreen({
    super.key,
    this.controller,
    this.images,
    this.savedOutfitsController,
    this.initialCalendar = false,
  });

  final WearHistoryController? controller;
  final WardrobeImageStore? images;
  final SavedOutfitsController? savedOutfitsController;
  final bool initialCalendar;

  @override
  State<WearHistoryScreen> createState() => _WearHistoryScreenState();
}

class _WearHistoryScreenState extends State<WearHistoryScreen> {
  static const _pageSize = 20;
  late final WearHistoryController _wear =
      widget.controller ?? WearHistoryController.instance;
  late final WardrobeImageStore? _images = widget.images ?? currentImageStore();
  late bool _calendar = widget.initialCalendar;

  WearFilter _filter = const WearFilter.all();
  List<WearHistoryEntry> _entries = const [];
  WearPageCursor? _next;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  int _generation = 0;

  late DateTime _month;
  late DateTime _selectedDay;
  List<WearHistoryEntry> _monthEntries = const [];
  bool _monthLoading = false;
  String? _monthError;

  @override
  void initState() {
    super.initState();
    final today = dateOnly(_wear.now().toLocal());
    _month = DateTime(today.year, today.month);
    _selectedDay = today;
    _wear.addListener(_onChanged);
    _load();
    if (_calendar) _loadMonth();
  }

  @override
  void dispose() {
    _wear.removeListener(_onChanged);
    super.dispose();
  }

  int _seenTotal = -1;

  /// Another screen recorded, undid or deleted something: reload quietly.
  void _onChanged() {
    if (!mounted) return;
    if (_seenTotal != -1 && _seenTotal != _wear.totalEntries) {
      _load();
      if (_calendar) _loadMonth();
    }
    _seenTotal = _wear.totalEntries;
    setState(() {});
  }

  String? get _owner => _wear.ownerId;

  Future<void> _load() async {
    final generation = ++_generation;
    final owner = _owner;
    final repository = _wear.repository;
    _seenTotal = _wear.totalEntries;
    if (owner == null || repository == null) {
      setState(() {
        _loading = false;
        _entries = const [];
        _error = 'Kullanım geçmişi için giriş yap veya demo modunu aç.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final filter = _filter;
      List<WearHistoryEntry> entries;
      WearPageCursor? next;
      switch (filter.kind) {
        case WearFilterKind.all:
        case WearFilterKind.garment:
        case WearFilterKind.outfit:
          final page = await _page(repository, owner, filter, null);
          entries = page.entries;
          next = page.next;
        case WearFilterKind.last7:
        case WearFilterKind.last30:
        case WearFilterKind.thisMonth:
        case WearFilterKind.range:
          entries = await repository.getWearHistoryByDate(owner,
              fromLocalDate: localDateOf(filter.from!),
              toLocalDate: localDateOf(filter.to!));
      }
      if (!mounted || generation != _generation || owner != _owner) return;
      setState(() {
        _entries = [...entries]..sort(compareWearNewestFirst);
        _next = next;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _error = 'Kullanım geçmişi yüklenemedi.';
      });
    }
  }

  /// One page of the list, the garment filter or the outfit filter.
  Future<WearPage> _page(WearHistoryRepository repository, String owner,
          WearFilter filter, WearPageCursor? after) =>
      repository.listWearHistory(
        owner,
        limit: _pageSize,
        after: after,
        clothingItemId:
            filter.kind == WearFilterKind.garment ? filter.id : null,
        outfitId: filter.kind == WearFilterKind.outfit ? filter.id : null,
      );

  Future<void> _loadMore() async {
    final owner = _owner;
    final repository = _wear.repository;
    final next = _next;
    if (_loadingMore || owner == null || repository == null || next == null) {
      return;
    }
    final generation = _generation;
    setState(() => _loadingMore = true);
    try {
      final page = await _page(repository, owner, _filter, next);
      if (!mounted || generation != _generation) return;
      setState(() {
        final known = {for (final entry in _entries) entry.id};
        _entries = [
          ..._entries,
          ...page.entries.where((entry) => !known.contains(entry.id)),
        ];
        _next = page.next;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
            const SnackBar(content: Text('Daha fazla kayıt yüklenemedi.')));
    }
  }

  Future<void> _loadMonth() async {
    final month = _month;
    setState(() {
      _monthLoading = true;
      _monthError = null;
    });
    try {
      final entries = await _wear.entriesForMonth(month.year, month.month);
      if (!mounted || month != _month) return;
      setState(() {
        _monthEntries = entries;
        _monthLoading = false;
      });
    } catch (_) {
      if (!mounted || month != _month) return;
      setState(() {
        _monthLoading = false;
        _monthError = 'Takvim yüklenemedi.';
      });
    }
  }

  void _setFilter(WearFilter filter) {
    setState(() => _filter = filter);
    _load();
  }

  Future<void> _pickRange() async {
    final today = dateOnly(_wear.now().toLocal());
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(today.year - 3),
      lastDate: today,
      helpText: 'Tarih aralığı seç',
      cancelText: 'Vazgeç',
      confirmText: 'Uygula',
      saveText: 'Uygula',
    );
    if (range == null || !mounted) return;
    _setFilter(WearFilter.range(range));
  }

  Future<void> _pickGarment() async {
    final wardrobe = (_wear.wardrobeById?.values.toList() ?? <ClothingItem>[])
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (wardrobe.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
            const SnackBar(content: Text('Dolabında henüz parça yok.')));
      return;
    }
    final picked = await showModalBottomSheet<ClothingItem>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          const ListTile(title: Text('Parça seç')),
          for (final item in wardrobe)
            ListTile(
              key: ValueKey('wear-filter-garment-${item.id}'),
              leading: GarmentPhoto(item: item, images: _images, size: 40),
              title: Text(item.name),
              onTap: () => Navigator.of(context).pop(item),
            ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    _setFilter(WearFilter.garment(picked.id, picked.name));
  }

  Future<void> _pickOutfit() async {
    final saved =
        (widget.savedOutfitsController ?? SavedOutfitsController.instance)
            .outfits;
    if (saved.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Kayıtlı kombinin yok.')));
      return;
    }
    final picked = await showModalBottomSheet<(String, String)>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          const ListTile(title: Text('Kombin seç')),
          for (final outfit in saved)
            ListTile(
              key: ValueKey('wear-filter-outfit-${outfit.id}'),
              leading: const Icon(Icons.style_outlined),
              title: Text(outfit.name),
              onTap: () => Navigator.of(context).pop((outfit.id, outfit.name)),
            ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    _setFilter(WearFilter.outfit(picked.$1, picked.$2));
  }

  Future<void> _open(WearHistoryEntry entry) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => WearEntryDetailScreen(
        controller: _wear,
        entry: entry,
        images: _images,
      ),
    ));
    if (!mounted) return;
    // Notes may have changed or the record may be gone.
    _load();
    if (_calendar) _loadMonth();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Kullanım Geçmişi'),
        actions: [
          IconButton(
            key: const ValueKey('wear-history-refresh'),
            tooltip: 'Yenile',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              _wear.refresh();
              _load();
              if (_calendar) _loadMonth();
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
              child: SegmentedButton<bool>(
                key: const ValueKey('wear-history-mode'),
                segments: const [
                  ButtonSegment(
                    value: false,
                    icon: Icon(Icons.view_list_outlined),
                    label: Text('Liste'),
                  ),
                  ButtonSegment(
                    value: true,
                    icon: Icon(Icons.calendar_month_outlined),
                    label: Text('Takvim'),
                  ),
                ],
                selected: {_calendar},
                onSelectionChanged: (value) {
                  setState(() => _calendar = value.first);
                  if (_calendar) _loadMonth();
                },
              ),
            ),
            Expanded(child: _calendar ? _calendarView() : _listView()),
          ],
        ),
      ),
    );
  }

  Widget _filterChips() {
    final now = _wear.now();
    final kind = _filter.kind;
    Widget chip(String key, String label, bool selected, VoidCallback onTap) =>
        Padding(
          padding: const EdgeInsets.only(right: AppSpacing.xs),
          child: ChoiceChip(
            key: ValueKey('wear-filter-$key'),
            label: Text(label),
            selected: selected,
            onSelected: (_) => onTap(),
          ),
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md, vertical: AppSpacing.sm),
      child: Row(
        children: [
          chip('all', 'Tümü', kind == WearFilterKind.all,
              () => _setFilter(const WearFilter.all())),
          chip('7', 'Son 7 gün', kind == WearFilterKind.last7,
              () => _setFilter(WearFilter.lastDays(7, now))),
          chip('30', 'Son 30 gün', kind == WearFilterKind.last30,
              () => _setFilter(WearFilter.lastDays(30, now))),
          chip('month', 'Bu ay', kind == WearFilterKind.thisMonth,
              () => _setFilter(WearFilter.thisMonth(now))),
          chip(
              'range',
              kind == WearFilterKind.range
                  ? '${formatSavedDate(_filter.from!)} – '
                      '${formatSavedDate(_filter.to!)}'
                  : 'Tarih aralığı',
              kind == WearFilterKind.range,
              _pickRange),
          chip(
              'garment',
              kind == WearFilterKind.garment ? _filter.label! : 'Parça',
              kind == WearFilterKind.garment,
              _pickGarment),
          chip(
              'outfit',
              kind == WearFilterKind.outfit ? _filter.label! : 'Kombin',
              kind == WearFilterKind.outfit,
              _pickOutfit),
        ],
      ),
    );
  }

  Widget _listView() {
    final theme = Theme.of(context);
    final Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null) {
      body = _StateMessage(
        key: const ValueKey('wear-history-error'),
        icon: Icons.cloud_off_outlined,
        text: _error!,
        action: TextButton.icon(
          key: const ValueKey('wear-history-retry'),
          onPressed: _load,
          icon: const Icon(Icons.refresh),
          label: const Text('Tekrar dene'),
        ),
      );
    } else if (_entries.isEmpty) {
      body = _StateMessage(
        key: const ValueKey('wear-history-empty'),
        icon: Icons.history,
        text: _filter.kind == WearFilterKind.all
            ? 'Henüz kullanım kaydın yok. Bir kombini giydiğinde '
                '"Bugün Giydim" ile kaydedebilirsin.'
            : 'Bu filtreye uygun kayıt yok.',
      );
    } else {
      final now = _wear.now();
      final children = <Widget>[];
      String? day;
      for (final entry in _entries) {
        if (entry.localDate != day) {
          day = entry.localDate;
          children.add(Padding(
            padding: const EdgeInsets.only(
                top: AppSpacing.md, bottom: AppSpacing.xs),
            child: Text(
              formatDayLabel(entry.localDate, now),
              key: ValueKey('wear-day-${entry.localDate}'),
              style: theme.textTheme.titleSmall,
            ),
          ));
        }
        children.add(WearEntryTile(
          key: ValueKey('wear-entry-${entry.id}'),
          entry: entry,
          images: _images,
          onTap: () => _open(entry),
        ));
      }
      if (_next != null) {
        children.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          child: Center(
            child: _loadingMore
                ? const CircularProgressIndicator()
                : OutlinedButton(
                    key: const ValueKey('wear-history-more'),
                    onPressed: _loadMore,
                    child: const Text('Daha fazla göster'),
                  ),
          ),
        ));
      }
      body = ListView(
        key: const ValueKey('wear-history-list'),
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, 0, AppSpacing.md, AppSpacing.lg),
        children: children,
      );
    }
    return Column(
      children: [
        _filterChips(),
        Expanded(child: body),
      ],
    );
  }

  Widget _calendarView() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final today = dateOnly(_wear.now().toLocal());
    final byDay = <String, List<WearHistoryEntry>>{};
    for (final entry in _monthEntries) {
      byDay.putIfAbsent(entry.localDate, () => []).add(entry);
    }
    final selected = [...?byDay[localDateOf(_selectedDay)]]
      ..sort(compareWearNewestFirst);
    final first = _month;
    final daysInMonth = DateTime(first.year, first.month + 1, 0).day;
    final leading = first.weekday - 1; // Monday first
    final canGoNext = DateTime(first.year, first.month + 1)
        .isBefore(DateTime(today.year, today.month + 1));

    void changeMonth(int delta) {
      setState(() {
        _month = DateTime(_month.year, _month.month + delta);
        _monthEntries = const [];
      });
      _loadMonth();
    }

    return ListView(
      key: const ValueKey('wear-calendar'),
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Row(
          children: [
            IconButton(
              key: const ValueKey('wear-calendar-prev'),
              tooltip: 'Önceki ay',
              onPressed: () => changeMonth(-1),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Text(
                formatMonth(first),
                key: const ValueKey('wear-calendar-month'),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
            ),
            IconButton(
              key: const ValueKey('wear-calendar-next'),
              tooltip: 'Sonraki ay',
              onPressed: canGoNext ? () => changeMonth(1) : null,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        Row(
          children: [
            for (final name in turkishWeekdaysShort)
              Expanded(
                child: Text(name,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelSmall),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        if (_monthError != null)
          _StateMessage(
            icon: Icons.cloud_off_outlined,
            text: _monthError!,
            action: TextButton(
                onPressed: _loadMonth, child: const Text('Tekrar dene')),
          )
        else
          Stack(
            children: [
              GridView.count(
                crossAxisCount: 7,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                childAspectRatio: 1,
                children: [
                  for (var i = 0; i < leading; i++) const SizedBox.shrink(),
                  for (var day = 1; day <= daysInMonth; day++)
                    _CalendarDay(
                      date: DateTime(first.year, first.month, day),
                      today: today,
                      selected: _selectedDay,
                      count: byDay[localDateOf(
                                  DateTime(first.year, first.month, day))]
                              ?.length ??
                          0,
                      onTap: (date) => setState(() => _selectedDay = date),
                    ),
                ],
              ),
              if (_monthLoading)
                const Positioned.fill(
                  child: Center(child: CircularProgressIndicator()),
                ),
            ],
          ),
        const SizedBox(height: AppSpacing.md),
        Text(
          formatDayLabel(localDateOf(_selectedDay), _wear.now()),
          key: const ValueKey('wear-calendar-selected'),
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: AppSpacing.xs),
        if (!_monthLoading && selected.isEmpty)
          Text(
            'Bu gün için kayıt yok.',
            key: const ValueKey('wear-calendar-day-empty'),
            style: theme.textTheme.bodySmall
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
        for (final entry in selected)
          WearEntryTile(
            key: ValueKey('wear-calendar-entry-${entry.id}'),
            entry: entry,
            images: _images,
            onTap: () => _open(entry),
          ),
      ],
    );
  }
}

class _CalendarDay extends StatelessWidget {
  const _CalendarDay({
    required this.date,
    required this.today,
    required this.selected,
    required this.count,
    required this.onTap,
  });

  final DateTime date;
  final DateTime today;
  final DateTime selected;
  final int count;
  final ValueChanged<DateTime> onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isToday = date == today;
    final isSelected = date == selected;
    final future = date.isAfter(today);
    return Semantics(
      label: '${formatLongDate(date)}, '
          '${count == 0 ? 'kayıt yok' : '$count kayıt'}',
      button: true,
      selected: isSelected,
      child: InkWell(
        key: ValueKey('wear-calendar-day-${localDateOf(date)}'),
        customBorder: const CircleBorder(),
        onTap: future ? null : () => onTap(date),
        child: Container(
          margin: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isSelected ? colors.primaryContainer : null,
            border:
                isToday ? Border.all(color: colors.primary, width: 2) : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '${date.day}',
                style: TextStyle(
                  fontWeight: isToday ? FontWeight.bold : null,
                  color: future ? colors.outline : null,
                ),
              ),
              SizedBox(
                height: 6,
                child: count == 0
                    ? null
                    : Container(
                        key: ValueKey(
                            'wear-calendar-marker-${localDateOf(date)}'),
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: colors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One history record: collage, name, piece count, time, note.
class WearEntryTile extends StatelessWidget {
  const WearEntryTile({
    super.key,
    required this.entry,
    required this.onTap,
    this.images,
  });

  final WearHistoryEntry entry;
  final VoidCallback onTap;
  final WardrobeImageStore? images;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final local = entry.wornAt.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    final parts = [
      '${entry.garmentSnapshots.length} parça',
      if (entry.source == WearSource.singleItem) 'tek parça',
      '${two(local.hour)}:${two(local.minute)}',
    ];
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Row(
            children: [
              OutfitCollage(
                items: [
                  for (final snapshot in entry.garmentSnapshots)
                    snapshotAsItem(snapshot, entry.ownerId),
                ],
                images: images,
                size: 56,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.outfitName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    Text(parts.join(' · '), style: theme.textTheme.bodySmall),
                    if (entry.notes != null)
                      Text(
                        entry.notes!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(fontStyle: FontStyle.italic),
                      ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}

class _StateMessage extends StatelessWidget {
  const _StateMessage({
    super.key,
    required this.icon,
    required this.text,
    this.action,
  });

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: AppSpacing.sm),
            Text(text, textAlign: TextAlign.center),
            if (action != null) action!,
          ],
        ),
      ),
    );
  }
}
