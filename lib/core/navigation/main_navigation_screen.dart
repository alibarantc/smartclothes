import 'package:flutter/material.dart';
import 'package:smartclothes/core/navigation/unsaved_changes_guard.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/notifications/models/reminder_kind.dart';
import 'package:smartclothes/features/notifications/services/notification_router.dart';
import 'package:smartclothes/features/wardrobe/models/clothing_item.dart';
import 'package:smartclothes/features/home/presentation/home_screen.dart';
import 'package:smartclothes/features/outfits/presentation/outfits_screen.dart';
import 'package:smartclothes/features/profile/presentation/profile_screen.dart';
import 'package:smartclothes/features/wardrobe/presentation/wardrobe_screen.dart';

/// Main navigation shell managing the four primary destinations
/// of the application using Material 3 NavigationBar and stateful IndexedStack.
class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({
    super.key,
    this.initialIndex = 0,
    this.router,
    this.ownerId,
  });

  /// Tapped notifications; defaults to [NotificationRouter.instance].
  final NotificationRouter? router;

  /// Account shown here; defaults to the current session.
  final String? ownerId;

  /// The tab index to display initially (0: Home, 1: Wardrobe, 2: Outfits, 3: Profile).
  final int initialIndex;

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  late int _currentIndex;
  late final List<Widget> _screens;
  late final NotificationRouter _router =
      widget.router ?? NotificationRouter.instance;
  int _filterSerial = 0;

  /// Currently active destination index.
  int get currentIndex => _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _screens = [
      HomeScreen(
        onNavigateToTab: _onDestinationSelected,
      ),
      const WardrobeScreen(),
      OutfitsScreen(isActive: _currentIndex == 2),
      const ProfileScreen(),
    ];
    _router.addListener(_onNotification);
    // A tap that arrived before the session was ready (cold start).
    WidgetsBinding.instance.addPostFrameCallback((_) => _onNotification());
  }

  @override
  void dispose() {
    _router.removeListener(_onNotification);
    super.dispose();
  }

  String? get _owner {
    if (widget.ownerId != null) return widget.ownerId;
    final auth = AuthService.instance;
    return auth.isDemoMode.value ? 'demo' : auth.currentUser?.uid;
  }

  /// Opens the screen of a tapped notification of this account; a tap
  /// from an earlier session is dropped.
  void _onNotification() {
    if (!mounted) return;
    final owner = _owner;
    if (owner == null || _router.pending == null) return;
    if (_openingNotification) return; // one confirmation at a time
    // Foreign or stale taps are dropped before anything is asked.
    final target = _router.takeFor(owner);
    if (target == null) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      _leaveScreensFor(target, route);
      return;
    }
    _open(target);
  }

  bool _openingNotification = false;

  /// Screens are open above the tabs: editors with unsaved input ask with
  /// their own exit confirmation. Keeping the edit drops the target;
  /// leaving closes the screens and opens it. Taps arriving meanwhile only
  /// update the target (no second dialog).
  Future<void> _leaveScreensFor(
      NotificationTarget first, ModalRoute<dynamic> route) async {
    _openingNotification = true;
    try {
      final leave = await UnsavedChangesGuard.confirmLeavingAbove(route);
      if (!mounted) return;
      final owner = _owner;
      final latest = owner == null ? null : _router.takeFor(owner);
      if (!leave) return; // keep editing; the notification is dropped
      Navigator.of(context).popUntil((r) => r == route);
      _open(latest ?? first);
    } finally {
      _openingNotification = false;
    }
  }

  void _open(NotificationTarget target) {
    switch (target) {
      case NotificationTarget.outfits:
        _onDestinationSelected(2);
      case NotificationTarget.dirtyLaundry:
        setState(() {
          _screens[1] = WardrobeScreen(
            laundryFilterRequest: LaundryFilterRequest(
                serial: ++_filterSerial, status: LaundryStatus.dirty),
          );
        });
        _onDestinationSelected(1);
      case NotificationTarget.wardrobe:
        _onDestinationSelected(1);
    }
  }

  void _onDestinationSelected(int index) {
    if (_currentIndex != index) {
      setState(() {
        _currentIndex = index;
        // IndexedStack retains tab states; notify the outfit tab on entry so
        // recently added or newly washed garments are read from storage.
        _screens[2] = OutfitsScreen(isActive: index == 2);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _currentIndex == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _currentIndex != 0) {
          _onDestinationSelected(0);
        }
      },
      child: Scaffold(
        body: IndexedStack(
          index: _currentIndex,
          children: _screens,
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _currentIndex,
          onDestinationSelected: _onDestinationSelected,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'Ana Sayfa',
            ),
            NavigationDestination(
              icon: Icon(Icons.checkroom_outlined),
              selectedIcon: Icon(Icons.checkroom_rounded),
              label: 'Dolabım',
            ),
            NavigationDestination(
              icon: Icon(Icons.auto_awesome_outlined),
              selectedIcon: Icon(Icons.auto_awesome_rounded),
              label: 'Kombinler',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline_rounded),
              selectedIcon: Icon(Icons.person_rounded),
              label: 'Profil',
            ),
          ],
        ),
      ),
    );
  }
}
