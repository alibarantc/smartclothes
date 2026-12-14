import 'package:flutter/material.dart';
import 'package:smartclothes/core/navigation/app_route_observer.dart';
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

class _MainNavigationScreenState extends State<MainNavigationScreen>
    with RouteAware {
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

  ModalRoute<void>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != _route) {
      if (_route != null) appRouteObserver.unsubscribe(this);
      _route = route;
      if (route != null) appRouteObserver.subscribe(this, route);
    }
  }

  /// Back on top (an editor or detail screen was closed): open a target
  /// that waited meanwhile.
  @override
  void didPopNext() => _onNotification();

  @override
  void dispose() {
    if (_route != null) appRouteObserver.unsubscribe(this);
    _router.removeListener(_onNotification);
    super.dispose();
  }

  bool _deferNoticeShown = false;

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
    // Another screen (possibly an editor with unsaved input) is open on
    // top: never close it. The target opens when the user comes back here.
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      if (!_deferNoticeShown) {
        _deferNoticeShown = true;
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
          key: ValueKey('notification-deferred'),
          content: Text('Bildirimdeki ekran, açık sayfadan çıktığında '
              'açılacak.'),
        ));
      }
      return;
    }
    _deferNoticeShown = false;
    final target = _router.takeFor(owner);
    if (target == null) return;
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
