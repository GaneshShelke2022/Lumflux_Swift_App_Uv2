// root_shell.dart - Lumflux Swift 1.1.0 (V0.6.0): the bottom-tab shell. Start-up order: Hive boxes,
// mesh network, then the proxy link. Coming back to the foreground is handled by the controller
// (STATES for every node, or a reconnect; design 4.7). 1.2.0: Input Node alerts (rule firings, door /
// motion edges) are shown as a SnackBar with "Open" while the app runs. 1.2.1: the start-up is
// MeshController.startUp() - a storage that does not open no longer stops the network (review_lumflux A9).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/mesh_controller.dart';
import '../mesh/input_node_service.dart' show InputAlert;
import '../theme/navigation_styles.dart';
import 'home/home_screen.dart';
import 'input/input_node_screen.dart';
import 'scenes/scenes_screen.dart';
import 'schedules/schedules_screen.dart';
import 'settings/settings_screen.dart';

class RootShell extends StatefulWidget {
  const RootShell({super.key});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  int _tab = 0;
  StreamSubscription<InputAlert>? _alerts;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final controller = context.read<MeshController>();
      // 1.2.0: Input Node alerts (a rule fired, a door / motion sensor changed) while connected
      _alerts = controller.inputNodes.alerts.listen(_showAlert);
      // 1.2.1 (review_lumflux A9): initHive().then(...) had no error handler - a Hive box that did not open
      // meant no mesh network, with no word. startUp() loads the network all the same and keeps the reason
      // (Home shows it); anything it still throws is logged here instead of going nowhere.
      unawaited(controller.startUp().catchError((Object e, StackTrace s) {
        debugPrint('[ERROR] start-up: $e\n$s');
      }));
    });
  }

  @override
  void dispose() {
    unawaited(_alerts?.cancel());
    super.dispose();
  }

  void _showAlert(InputAlert alert) {
    if (!mounted) return;
    final controller = context.read<MeshController>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.showSnackBar(SnackBar(
      content: Text('${controller.getNodeDisplayName(alert.uuid)}: ${alert.text}'),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 6),
      action: SnackBarAction(
        label: 'Open',
        onPressed: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => InputNodeScreen(nodeUuid: alert.uuid))),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      const HomeScreen(),
      const ScenesScreen(),
      const SchedulesScreen(),
      const SettingsScreen(),
    ];

    final currentTab = _tab < pages.length ? _tab : 0;

    return Scaffold(
      body: pages[currentTab],
      bottomNavigationBar: AppBottomNavBar(
        currentIndex: currentTab,
        onTap: (i) => setState(() => _tab = i),
      ),
    );
  }
}

/// Navigation item definition model.
class NavItemData {
  const NavItemData({
    required this.label,
    required this.icon,
    required this.activeIcon,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
}

/// Polished, responsive bottom navigation bar with smooth animated transitions,
/// consistent Segoe UI typography, and comfortable touch targets.
class AppBottomNavBar extends StatelessWidget {
  const AppBottomNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  final int currentIndex;
  final ValueChanged<int> onTap;

  static const List<NavItemData> items = [
    NavItemData(
      label: 'Home',
      icon: Icons.home_outlined,
      activeIcon: Icons.home,
    ),
    NavItemData(
      label: 'Scenes',
      icon: Icons.palette_outlined,
      activeIcon: Icons.palette,
    ),
    NavItemData(
      label: 'Schedules',
      icon: Icons.schedule_outlined,
      activeIcon: Icons.schedule,
    ),
    NavItemData(
      label: 'Settings',
      icon: Icons.settings_outlined,
      activeIcon: Icons.settings,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final clampedScaler = mediaQuery.textScaler.clamp(maxScaleFactor: 1.2);
    final disableAnimations = mediaQuery.disableAnimations;
    final duration = disableAnimations ? Duration.zero : NavigationTokens.transitionDuration;

    return MediaQuery(
      data: mediaQuery.copyWith(textScaler: clampedScaler),
      child: Container(
        decoration: const BoxDecoration(
          color: NavigationTokens.backgroundColor,
          border: Border(top: BorderSide(color: NavigationTokens.borderColor, width: 1.0)),
          boxShadow: [
            BoxShadow(
              color: Color(0x0A000000),
              blurRadius: 8,
              offset: Offset(0, -2),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: NavigationTokens.barHeight,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: NavigationTokens.maxContentWidth),
                child: Row(
                  children: List.generate(items.length, (index) {
                    final item = items[index];
                    final isSelected = index == currentIndex;

                    return Expanded(
                      child: Semantics(
                        button: true,
                        selected: isSelected,
                        container: true,
                        child: Material(
                          color: Colors.transparent,
                          child: InkResponse(
                            key: Key('bottom_nav_${item.label.toLowerCase()}'),
                            onTap: () => onTap(index),
                            splashColor: NavigationTypography.activeColor.withValues(alpha: 0.12),
                            highlightColor: NavigationTypography.activeColor.withValues(alpha: 0.06),
                            radius: 36,
                            child: SizedBox(
                              height: NavigationTokens.barHeight,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  AnimatedScale(
                                    scale: isSelected ? NavigationTokens.activeScale : 1.0,
                                    duration: duration,
                                    curve: NavigationTokens.transitionCurve,
                                    child: AnimatedSwitcher(
                                      duration: duration,
                                      switchInCurve: Curves.easeOut,
                                      switchOutCurve: Curves.easeIn,
                                      transitionBuilder: (child, animation) =>
                                          FadeTransition(opacity: animation, child: child),
                                      child: Icon(
                                        isSelected ? item.activeIcon : item.icon,
                                        key: ValueKey<bool>(isSelected),
                                        size: NavigationTokens.iconSize,
                                        color: isSelected
                                            ? NavigationTypography.activeColor
                                            : NavigationTypography.inactiveColor,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  AnimatedDefaultTextStyle(
                                    duration: duration,
                                    curve: NavigationTokens.transitionCurve,
                                    style: isSelected
                                        ? NavigationTypography.activeLabelStyle
                                        : NavigationTypography.inactiveLabelStyle,
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        item.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
