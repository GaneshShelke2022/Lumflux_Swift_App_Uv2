// home_screen.dart - Lumflux Swift: the Home tab (header with +, start-up / permission banners, weather, Quick
// Actions, the room tabs and the board cards of the selected room).
//
// 1.3.0 (features taken from Keetronics' 17-Oct delivery, rebuilt on our architecture; our logic unchanged):
//   P1  PressableFeedback on +, the quick actions, the room tabs and the board cards (same onTap code)
//   P2  the cards enter once per screen open (EntranceScope / Entrance); later only new boards animate
//   P3  swipe left / right on the board section changes the room tab - no PageView: our single scroll view and
//       our banners stay; the selected tab is revealed in the tab strip and is always a room that exists
//   P4  long-press a board card: "Move to room" (move_board_sheet.dart); per-room empty text with "Add board here"
//   P5  the board picture (assets/icons/board_panel.png, cropped and shrunk in advance) instead of cartIcon.svg
//       (a copy of Party_mood.svg: every card showed a party popper); an Input Node shows an input icon
//   G2  after a board was added from the + radar, Home shows the tab of the room it went into
//   R3 / R4 (review_lumflux_130): the move sheet gets Home's context (its toast + Undo survive the card leaving
//       the tab); the picture's cacheWidth is at least 1
//
// 1.4.0 (V080_design.md C-80.7, several masters in one room):
//   - the Quick Actions act on the selected room (Favorites = every board, as before); Night Mode with an empty
//     Night scene says how to set it up instead of lighting "the first tile of the first board";
//   - "All devices of <room>" above the room's board cards opens the room page (every board of the room, its tiles
//     grouped by module, Room ON / OFF) - RoomDetailScreen could not be reached in 1.3.0;
//   - a card shows its board's size ("Living · 4M"); the long-press sheet has Identify;
//   - the selected tab is told to the controller (a re-added board in no room goes to it).
// 1.4.0 review fixes (review_apps_080): the room line counts only the boards that can be linked (L-1) and says
// "room link from an Android phone" on iOS (L-11); a card's size is the chain's own (L-5); All ON / OFF switch loads
// only - no scene, no service (L-4, MeshController.switchableLamps).
// 1.9.0 (30-Oct-2026, site fixes, GWE_V094_site_design.md L-1): the weather card's Future is made once (and again every
// 15 minutes) in the State - Home rebuilds at every mesh status and made a new one each time (a GPS + HTTP attempt per
// status, lumflux F1); while the location permission is missing, a tap on the card asks for it (never a build).
// 1.9.0 review fix (30-Oct-2026, review lumflux_190 L190-11): the 15-minute refresh fetches anew - the kept result is
// stamped when its fetch ENDS (up to 12 s after the timer's start), so at the 15-minute tick it was still "fresh" and
// the card refreshed only every 30 minutes.
//
// 1.10.0 (30-Oct-2026, Keetronics 1.7.0+9 copy merged with our 1.9.0+11): Keetronics' Home look stays - the compact
// board cards (picture + name, rows as tall as their longest name), no "All devices of <room>" row, the Quick Action
// toasts at 16 px - and so do their Quick Actions: All ON / All OFF / Night / Party act on the WHOLE network, whatever
// tab is selected (this replaces the 1.4.0 room scope above; Room ON / OFF stays on the room page). Restored inside
// their look:
//   - the room page (RoomDetailScreen: Room ON / OFF, the room Master + "held off", the services line, Identify per
//     module, the STATES GET) lost its only entry with their row: a tap on the room tab that is already selected,
//     or a long-press on any room tab, opens it (_openRoomPage; TalkBack hint "open the room page");
//   - a card's room, size, status and "needs attention" are read by TalkBack again (the card's semantics label);
//   - a card's name is drawn as it is (Keetronics' _softWrap put a U+200B between all letters of every word over 8
//     letters - "Chandelier" broke mid-word and the text was no longer the name); a word too wide for the card is
//     still broken by the text engine;
//   - the row heights are measured at the grid's real width (a 600-639 dp screen measured 640) with the style the
//     name is drawn with (bold text included), and kept per (name, width, text scale): Home rebuilds at every mesh
//     status and laid out every name each time (1.9.0 L-1);
//   - "No devices to switch" asks the same targets as the action (our switchableLamps: an orphan key-only tile
//     counts); the weather card's permission tap is a button for TalkBack.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:nordic_nrf_mesh/nordic_nrf_mesh.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../../controllers/mesh_controller.dart';
import '../../models/room_model.dart';
import '../../services/weather_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/home_styles.dart';
import '../../widgets/app_toast.dart';
import '../boards/add_board_screen.dart';
import '../boards/device_detail_screen.dart';
import '../components/move_board_sheet.dart';
import '../components/pressable_feedback.dart';
import '../components/staggered_entrance.dart';
import '../rooms/room_detail_screen.dart';
import '../rooms/room_management_screen.dart';
import '../scanning/ble_scan_provision_screen.dart';

/// The id of the Favorites room (a real room in our model).
const String kFavoritesRoomId = 'room_favorites';

/// The board picture of the Home cards (P5): Keetronics' SwitchCartIcon.png cropped to the rockers and shrunk
/// (Tests/build/session_20261018/make_board_panel.py); 2.0x / 3.0x variants beside it.
const String kBoardPanelAsset = 'assets/icons/board_panel.png';

/// A horizontal swipe on the board section changes the room when it is this long, or this fast (P3).
const double kRoomSwipeDistance = 48.0;
const double kRoomSwipeVelocity = 300.0;

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _selectedTab = 'favorites';

  /// P3: the tab strip, one key per room tab (to reveal the selected one), the running swipe.
  final ScrollController _tabScroll = ScrollController();
  final Map<String, GlobalKey> _tabKeys = {};
  String? _revealedTab;
  double _swipeDx = 0;

  /// 1.9.0 (L-1): the weather card's data - fetched once when Home opens and every 15 minutes after; a build only shows
  /// it (WeatherService keeps a failure for 15 minutes too).
  late Future<WeatherData> _weather;
  Timer? _weatherTimer;

  @override
  void initState() {
    super.initState();
    _weather = WeatherService.fetchCurrentWeather();
    _weatherTimer = Timer.periodic(WeatherService.cacheFor, (_) {
      if (!mounted) return;
      setState(() {
        // review fix L190-11: anew (force) - the result kept since the last fetch ended is a few seconds short of 15 min
        _weather = WeatherService.fetchCurrentWeather(force: true);
      });
    });
  }

  @override
  void dispose() {
    _weatherTimer?.cancel();
    _tabScroll.dispose();
    super.dispose();
  }

  /// 1.9.0 (L-1): a tap on the card while the location permission is missing - the one place that asks for it.
  void _askWeatherPermission() {
    setState(() {
      _weather = WeatherService.fetchCurrentWeather(askPermission: true, force: true);
    });
  }

  static const TextStyle _quickActionToastStyle = TextStyle(
    fontFamily: HomeTypography.fontFamily,
    fontFamilyFallback: HomeTypography.fontFamilyFallback,
    fontSize: 16,
    fontWeight: FontWeight.w400,
    color: HomeTypography.textColor,
    height: 1.3,
    letterSpacing: 0,
  );

  void _showToast(
    String message, {
    AppToastVariant variant = AppToastVariant.success,
    Duration duration = const Duration(seconds: 3),
    VoidCallback? onAction,
    String? actionLabel,
    TextStyle? messageStyle,
  }) {
    if (!mounted) return;
    AppToast.show(
      context,
      message: message,
      variant: variant,
      duration: duration,
      onAction: onAction,
      actionLabel: actionLabel,
      messageStyle: messageStyle ?? HomeTypography.secondaryStyle,
      actionStyle: HomeTypography.labelStyle,
      theme: HomeTypography.createScopedTheme(context),
    );
  }

  /// Favorites first, then the rooms in their order; a tab for Favorites even before the rooms loaded.
  List<_TabItem> _tabsOf(MeshController c) {
    final List<RoomModel> orderedRooms = List.from(c.rooms);
    final favIdx = orderedRooms.indexWhere((r) => r.id == kFavoritesRoomId || r.name.toLowerCase() == 'favorites');
    if (favIdx > 0) {
      final fav = orderedRooms.removeAt(favIdx);
      orderedRooms.insert(0, fav);
    }
    return orderedRooms.isNotEmpty
        ? orderedRooms.map((r) => _TabItem(id: r.id, label: r.name)).toList()
        : [const _TabItem(id: kFavoritesRoomId, label: 'Favorites')];
  }

  /// P3: the selected tab is always one that exists (a deleted room falls back to Favorites, where G1 put its
  /// boards); the board section reads the same value, so tab and boards never disagree (Keetronics' H11).
  void _keepSelectionValid(List<_TabItem> tabs) {
    if (_selectedTab == 'favorites' || !tabs.any((t) => t.id == _selectedTab)) {
      _selectedTab = tabs.first.id;
    }
    if (_revealedTab != _selectedTab) {
      _revealedTab = _selectedTab;
      WidgetsBinding.instance.addPostFrameCallback((_) => _revealSelectedTab());
    }
  }

  void _selectTab(String id) {
    if (_selectedTab == id) return;
    setState(() => _selectedTab = id);
  }

  /// 1.10.0: the room page's one entry (Keetronics 1.7.0+9 removed the "All devices of `room`" row above the cards,
  /// and RoomDetailScreen had no other way in): the page of room [roomId] - Favorites gets its own (every board in
  /// it, no master). Called by a tap on the selected room tab and a long-press on any room tab; swap the entry here.
  void _openRoomPage(String roomId) {
    final c = context.read<MeshController>();
    final room = c.rooms.firstWhere((r) => r.id == roomId,
        orElse: () => RoomModel(id: kFavoritesRoomId, name: 'Favorites', createdAt: DateTime(2026)));
    Navigator.push(context, MaterialPageRoute(builder: (_) => RoomDetailScreen(room: room)));
  }

  /// P3: what Scrollable.ensureVisible does with a keep-visible policy, for the tab strip only - ensureVisible
  /// would also scroll our one page scroll view (the boards would jump while the user swipes on them).
  void _revealSelectedTab() {
    if (!mounted || !_tabScroll.hasClients) return;
    final box = _tabKeys[_selectedTab]?.currentContext?.findRenderObject();
    if (box == null || !box.attached) return;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return;
    final position = _tabScroll.position;
    final atStart = viewport.getOffsetToReveal(box, 0.0).offset;
    final atEnd = viewport.getOffsetToReveal(box, 1.0).offset;
    double? target;
    if (position.pixels > atStart) {
      target = atStart;
    } else if (position.pixels < atEnd) {
      target = atEnd;
    }
    if (target == null) return;
    target = target.clamp(position.minScrollExtent, position.maxScrollExtent);
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _tabScroll.jumpTo(target);
    } else {
      _tabScroll.animateTo(target, duration: const Duration(milliseconds: 250), curve: Curves.easeInOut);
    }
  }

  /// P3: left = the next room, right = the previous one; nothing past the first or the last tab.
  void _onSwipeEnd(List<_TabItem> tabs, double velocity) {
    final dx = _swipeDx;
    _swipeDx = 0;
    if (dx.abs() < kRoomSwipeDistance && velocity.abs() < kRoomSwipeVelocity) return;
    final direction = (dx.abs() >= kRoomSwipeDistance ? dx : velocity) < 0 ? 1 : -1;
    final index = tabs.indexWhere((t) => t.id == _selectedTab);
    final next = index + direction;
    if (index < 0 || next < 0 || next >= tabs.length) return;
    HapticFeedback.selectionClick();
    _selectTab(tabs[next].id);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<MeshController>();
    final tabs = _tabsOf(c);
    _keepSelectionValid(tabs);
    // 1.4.0: the room the user looks at (a re-added board in no room goes there; 1.10.0: no longer the Quick Actions'
    // scope - Keetronics made them global)
    c.selectedRoomId = _selectedTab;

    final media = MediaQuery.of(context);

    return MediaQuery(
      data: media.copyWith(
        textScaler: media.textScaler.clamp(maxScaleFactor: HomeDimens.maxTextScaleFactor),
      ),
      child: Theme(
        data: HomeTypography.createScopedTheme(context),
        child: Scaffold(
          backgroundColor: HomeColors.background,
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final contentWidth = constraints.maxWidth >= 600 ? HomeDimens.maxContentWidth : 720.0;
                return Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: contentWidth),
                    // P2: every card of the page (quick actions, every board of every room) - a board that is new
                    // to the screen enters; another room's boards appear without a replay
                    child: EntranceScope(
                      ids: [
                        for (var i = 0; i < 4; i++) 'quick_action_$i',
                        for (final n in c.provisionedNodes) n.uuid,
                      ],
                      child: SingleChildScrollView(
                        physics: const ClampingScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(
                          HomeDimens.pagePadding,
                          HomeDimens.gapS,
                          HomeDimens.pagePadding,
                          HomeDimens.gapL,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // 1. App Top Header (Top-Left Brand Logo + Top-Right Scan + Button)
                            _buildHeader(context),
                            const SizedBox(height: HomeDimens.gapS),

                            // 1.2.1 (review_lumflux A2, A9): the storage or the mesh network did not load at
                            // start-up - nothing worked and nothing said why
                            if (c.startupProblem != null) _buildStartupBanner(c),

                            // V0.6.0: a missing Bluetooth permission stops every scan; say so here
                            if (c.permissionProblem != null) _buildPermissionBanner(c),

                            // 2. Weather & Environment Card (Live Weather)
                            _buildWeatherCard(),
                            const SizedBox(height: HomeDimens.gapSectionTop),

                            // 3. Quick Actions Header & Row
                            const Text(
                              'Quick Actions',
                              style: HomeTypography.subtitleStyle,
                            ),
                            const SizedBox(height: HomeDimens.gapS),
                            _buildQuickActionsRow(context, c, constraints.maxWidth),
                            const SizedBox(height: HomeDimens.gapFavoritesTop),

                            // 4. Favorites & Provisioned Devices Section
                            _buildFavoritesHeader(context, c, tabs),
                            const SizedBox(height: HomeDimens.gapS),
                            // P3: a swipe on the boards changes the room (the vertical page scroll is unchanged)
                            GestureDetector(
                              key: const ValueKey('home-boards'),
                              behavior: HitTestBehavior.translucent,
                              onHorizontalDragStart: (_) => _swipeDx = 0,
                              onHorizontalDragUpdate: (details) => _swipeDx += details.primaryDelta ?? 0,
                              onHorizontalDragEnd: (details) => _onSwipeEnd(tabs, details.primaryVelocity ?? 0),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minHeight: 160),
                                child: _buildDevicesSection(context, c, constraints.maxWidth),
                              ),
                            ),
                            const SizedBox(height: HomeDimens.gapL),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  // Header Layout - Cleanly aligned Touchmatik logo + Scan '+' button
  Widget _buildHeader(BuildContext context) {
    return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Image.asset(
            'assets/icons/brandlogo.png',
            height: 43,
            fit: BoxFit.contain,
            alignment: Alignment.centerLeft,
            errorBuilder: (context, error, stackTrace) => const Text(
              'Touchmatik',
              style: HomeTypography.titleStyle,
            ),
          ),
          PressableFeedback(
            key: const ValueKey('home-add-board'),
            semanticLabel: 'Add a board',
            pressedScale: 0.92,
            onTap: () async {
              final c = context.read<MeshController>();
              final targetRoomId = c.rooms.any((r) => r.id == _selectedTab)
                  ? _selectedTab
                  : (c.rooms.isNotEmpty ? c.rooms.first.id : 'room_favorites');
              final result = await Navigator.push<bool>(
                context,
                MaterialPageRoute(
                  builder: (_) => BleScanProvisionScreen(roomId: targetRoomId),
                ),
              );
              if (result == true) {
                if (!mounted) return;
                setState(() {
                  // G2: the room the board went into (provision() put it into targetRoomId, or into
                  // Favorites when that room is gone) - Favorites was shown always
                  _selectedTab = c.rooms.any((r) => r.id == targetRoomId) ? targetRoomId : kFavoritesRoomId;
                });
                c.refreshProvisionedNodes();
              }
            },
            borderRadius: BorderRadius.circular(HomeDimens.iconPlus / 2 + 8),
            child: SizedBox(
              width: 48,
              height: 48,
              child: Center(
                child: Icon(
                  Icons.add_rounded,
                  size: HomeDimens.iconPlus,
                  color: HomeColors.primary,
                ),
              ),
            ),
          ),
        ],
      );
  }

  // 1.2.1 (review_lumflux A9): why the app started without its storage or its mesh network; Retry reloads
  // the network (the storage needs an app restart)
  Widget _buildStartupBanner(MeshController c) {
    final networkOnly = c.storageError == null;
    return Container(
      key: const ValueKey('startup_problem'),
      margin: const EdgeInsets.only(bottom: HomeDimens.gapS),
      padding: const EdgeInsets.symmetric(horizontal: HomeDimens.pagePadding, vertical: 10),
      decoration: BoxDecoration(
        color: HomeColors.warningBg,
        borderRadius: BorderRadius.circular(HomeDimens.radiusCard),
        border: Border.all(color: HomeColors.warningBorder, width: HomeDimens.cardBorder),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded, color: HomeColors.primary, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              c.startupProblem ?? '',
              style: HomeTypography.secondaryStyle,
            ),
          ),
          if (networkOnly)
            TextButton(
              onPressed: c.retryNetworkLoad,
              child: Text(
                'Retry',
                style: HomeTypography.labelStyle.copyWith(color: HomeColors.primary),
              ),
            ),
        ],
      ),
    );
  }

  // V0.6.0 (design 4.9): 'blocked' opens the app settings, 'location_off' explains Android 10/11
  Widget _buildPermissionBanner(MeshController c) {
    final problem = c.permissionProblem!;
    return Container(
      margin: const EdgeInsets.only(bottom: HomeDimens.gapS),
      padding: const EdgeInsets.symmetric(horizontal: HomeDimens.pagePadding, vertical: 10),
      decoration: BoxDecoration(
        color: HomeColors.warningBg,
        borderRadius: BorderRadius.circular(HomeDimens.radiusCard),
        border: Border.all(color: HomeColors.warningBorder, width: HomeDimens.cardBorder),
      ),
      child: Row(
        children: [
          const Icon(Icons.bluetooth_disabled_rounded, color: HomeColors.primary, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              blePermissionMessage(problem),
              style: HomeTypography.secondaryStyle,
            ),
          ),
          TextButton(
            onPressed: () {
              if (problem == kPermissionBlocked) {
                openAppSettings();
              } else {
                c.autoConnectProxy(userAction: true);
              }
            },
            child: Text(
              problem == kPermissionBlocked ? 'Settings' : 'Retry',
              style: HomeTypography.labelStyle.copyWith(color: HomeColors.primary),
            ),
          ),
        ],
      ),
    );
  }

  // Feature 1: Real Location-Based Weather Card with improved icon sizing
  Widget _buildWeatherCard() {
    return FutureBuilder<WeatherData>(
      // 1.9.0 (L-1): the State's Future - a rebuild starts no fetch
      future: _weather,
      builder: (context, snapshot) {
        final weather = snapshot.data;
        final isLoading = snapshot.connectionState == ConnectionState.waiting && weather == null;

        final tempDisplay = isLoading ? '--°C' : '${weather!.tempC.round()}°C';
        final conditionDisplay = isLoading ? 'Loading weather...' : weather!.condition;
        final humidityDisplay = isLoading ? '--%' : '${weather!.humidity}%';
        final windDisplay = isLoading ? '-- km/h' : '${weather!.windSpeedKmH.round()} km/h';
        final weatherIcon = weather?.icon ?? Icons.wb_sunny_outlined;

        final card = Container(
          decoration: HomeDecorations.cardDecoration,
          padding: const EdgeInsets.all(HomeDimens.deviceCardPadding),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Text(
                            tempDisplay,
                            style: HomeTypography.titleStyle.copyWith(fontSize: 30),
                          ),
                          const SizedBox(width: HomeDimens.gapS),
                          Icon(weatherIcon, size: HomeDimens.iconWeather, color: HomeColors.primary),
                        ],
                      ),
                    ),
                    const SizedBox(height: HomeDimens.gapXs),
                    Text(
                      conditionDisplay,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: HomeTypography.secondaryStyle.copyWith(
                        color: HomeTypography.secondaryColor,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: HomeDimens.gapS),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.water_drop_outlined, size: HomeDimens.iconStatus, color: HomeColors.secondaryText),
                      const SizedBox(width: HomeDimens.gapXs),
                      Text(
                        'Humidity: $humidityDisplay',
                        style: HomeTypography.secondaryStyle.copyWith(
                          color: HomeTypography.secondaryColor,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: HomeDimens.gapXs + 2.0),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.air_outlined, size: HomeDimens.iconStatus, color: HomeColors.secondaryText),
                      const SizedBox(width: HomeDimens.gapXs),
                      Text(
                        'Wind: $windDisplay',
                        style: HomeTypography.secondaryStyle.copyWith(
                          color: HomeTypography.secondaryColor,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        );
        // 1.9.0 (L-1): while the location permission is missing, a tap asks for it. 1.10.0 (OF-13): then the card is a
        // button for TalkBack ("double tap to ask for the location permission"); otherwise it stays plain text
        final askPermission = weather?.isPermissionDenied ?? false;
        return Semantics(
          container: askPermission,
          button: askPermission ? true : null,
          onTapHint: askPermission ? 'ask for the location permission' : null,
          child: GestureDetector(
            key: const ValueKey('home-weather-card'),
            onTap: askPermission ? _askWeatherPermission : null,
            child: card,
          ),
        );
      },
    );
  }

  /// The Quick Actions (Keetronics 1.7.0+9: custom icons from assets/icons/, responsive sizing, 8 px gaps, 16 px
  /// toasts). 1.10.0: they are GLOBAL, as Keetronics made them (their tests pin it) - whatever room tab is selected:
  ///   - All ON / All OFF: every switchable load of every board (MeshController.setAllLamps: our switchableLamps -
  ///     a key-only tile whose owner is known is switched at its owner) and every curtain (ON opens, OFF closes);
  ///   - Night / Party: the user's Night / Party scene on every board; an empty Party scene switches the lights on
  ///     (lights only). Room ON / OFF (room-scoped) is on the room page ([_openRoomPage]).
  Widget _buildQuickActionsRow(BuildContext context, MeshController c, double availableWidth) {
    void onError(String msg) => _showToast(msg, variant: AppToastVariant.error, messageStyle: _quickActionToastStyle);
    bool linked() {
      if (c.proxyState == ProxyConnectionState.connected) return true;
      _showToast('Connect proxy node first', variant: AppToastVariant.warning, messageStyle: _quickActionToastStyle);
      return false;
    }

    // 1.10.0: the same targets as setAllLamps (MeshController.quickActionTargets: our switchableLamps - Keetronics'
    // resolver alone dropped an orphan key-only tile, "No devices to switch" for a board whose relay owner is not
    // in this phone - and their curtains)
    bool somethingToSwitch() {
      if (c.quickActionTargets.isNotEmpty) return true;
      _showToast('No devices to switch', variant: AppToastVariant.info, messageStyle: _quickActionToastStyle);
      return false;
    }

    final actions = [
      {
        'label': 'All ON',
        'icon': 'assets/icons/All_on_icon.svg',
        'action': () {
          if (!linked() || !somethingToSwitch()) return;
          _showToast(
            'Turning ON all lights',
            variant: AppToastVariant.success,
            messageStyle: _quickActionToastStyle,
          );
          c.setAllLamps(true, onErrorToast: onError);
        }
      },
      {
        'label': 'All OFF',
        'icon': 'assets/icons/All_off_icon.svg',
        'action': () {
          if (!linked() || !somethingToSwitch()) return;
          _showToast(
            'Turning OFF all lights',
            variant: AppToastVariant.success,
            messageStyle: _quickActionToastStyle,
          );
          c.setAllLamps(false, onErrorToast: onError);
        }
      },
      {
        'label': 'NIGHT',
        'icon': 'assets/icons/Night_mood.svg',
        'action': () {
          if (!linked()) return;
          // 1.10.0: global (no room), so "none in this room" is gone. Only an empty Night scene gets the "choose them"
          // toast; one whose devices are all on boards that are gone runs and switches nothing (as 1.9.0, review R-4)
          if (c.nightModeReadiness() != NightModeOutcome.ran) {
            _showToast(
              'Night Mode has no devices yet. Choose them in Scenes > Night Mode (Edit).',
              variant: AppToastVariant.warning,
              messageStyle: _quickActionToastStyle,
            );
            return;
          }
          _showToast(
            'Night mode activated',
            variant: AppToastVariant.success,
            messageStyle: _quickActionToastStyle,
          );
          c.setNightMode(onErrorToast: onError);
        }
      },
      {
        'label': 'PARTY',
        'icon': 'assets/icons/Party_mood.svg',
        'action': () {
          if (!linked()) return;
          _showToast(
            'Party mode activated',
            variant: AppToastVariant.success,
            messageStyle: _quickActionToastStyle,
          );
          c.setPartyMode(onErrorToast: onError);
        }
      },
    ];

    final iconSize = homeScale(availableWidth, HomeDimens.iconAction);

    return Row(
      children: [
        for (int i = 0; i < actions.length; i++) ...[
          if (i > 0) const SizedBox(width: HomeDimens.gapS),
          Expanded(
            child: AspectRatio(
              aspectRatio: 1.0 / HomeDimens.actionCardAspect,
              child: Entrance(
                id: 'quick_action_$i',
                child: PressableFeedback(
                  key: ValueKey('home-quick-action-$i'),
                  onTap: actions[i]['action'] as VoidCallback,
                  borderRadius: BorderRadius.circular(HomeDimens.radiusCard),
                  child: Container(
                    decoration: HomeDecorations.cardDecoration,
                    padding: const EdgeInsets.symmetric(
                      vertical: 4.0,
                      horizontal: 2.0,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Flexible(
                          child: _SvgAssetIcon(
                            assetPath: actions[i]['icon'] as String,
                            size: iconSize,
                            color: HomeColors.primary,
                          ),
                        ),
                        const SizedBox(height: HomeDimens.actionIconLabelGap),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              actions[i]['label'] as String,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: HomeTypography.secondaryStyle,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }


  // 4. Favorites & Rooms Tab-Style Header (the tabs come from _tabsOf; the selection is kept valid in build)
  Widget _buildFavoritesHeader(BuildContext context, MeshController c, List<_TabItem> tabs) {
    // a key per room tab, so the selected tab can be revealed (rooms that are gone drop their key)
    _tabKeys.removeWhere((id, _) => !tabs.any((t) => t.id == id));

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: SingleChildScrollView(
            controller: _tabScroll,
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: tabs.map((tab) {
                final isSelected = _selectedTab == tab.id;
                final primary = Theme.of(context).colorScheme.primary;

                return Padding(
                  key: _tabKeys.putIfAbsent(tab.id, () => GlobalKey(debugLabel: 'tab ${tab.id}')),
                  padding: const EdgeInsets.only(right: HomeDimens.gapL),
                  child: _HitTestPadding(
                    padding: const EdgeInsets.symmetric(vertical: 10.0, horizontal: 2.0),
                    child: PressableFeedback(
                      key: ValueKey('home-tab-${tab.id}'),
                      selected: isSelected,
                      // 1.10.0 (D1): the selected tab opens its room page; another tab is selected first
                      onTap: () {
                        if (isSelected) {
                          _openRoomPage(tab.id);
                        } else {
                          setState(() {
                            _selectedTab = tab.id;
                          });
                        }
                      },
                      onLongPress: () {
                        HapticFeedback.selectionClick();
                        _openRoomPage(tab.id);
                      },
                      borderRadius: BorderRadius.circular(8),
                      // merged into the tab's own node: TalkBack says "double tap to open the room page" (selected
                      // tab) and "double tap and hold to open the room page" (every tab)
                      child: Semantics(
                        onTapHint: isSelected ? 'open the room page' : null,
                        onLongPressHint: 'open the room page',
                        child: IntrinsicWidth(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                tab.label,
                                style: HomeTypography.bodyStyle,
                              ),
                              const SizedBox(height: 3.0),
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 250),
                                curve: Curves.easeInOut,
                                height: HomeDimens.tabUnderline,
                                decoration: BoxDecoration(
                                  color: isSelected ? primary : Colors.transparent,
                                  borderRadius: BorderRadius.circular(HomeDimens.tabUnderline / 2),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
        Theme(
          data: HomeTypography.createScopedTheme(context),
          child: _HitTestPadding(
            padding: const EdgeInsets.symmetric(vertical: 10.0, horizontal: 10.0),
            child: SizedBox(
              width: HomeDimens.iconArrow,
              height: HomeDimens.iconArrow,
              child: PopupMenuButton<String>(
                tooltip: 'Room Management',
                icon: const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: HomeColors.secondaryText,
                  size: HomeDimens.iconArrow,
                ),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 190),
                position: PopupMenuPosition.under,
                offset: const Offset(0, 8),
                color: HomeColors.cardSurface,
                elevation: 4,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: HomeColors.cardBorder, width: HomeDimens.cardBorder),
                ),
                onSelected: (value) async {
                  if (value == 'room_management') {
                    final selectedRoomId = await Navigator.push<String?>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const RoomManagementScreen(),
                      ),
                    );
                    if (selectedRoomId != null && mounted) {
                      setState(() {
                        _selectedTab = selectedRoomId;
                      });
                    }
                  }
                },
                itemBuilder: (ctx) => [
                  const PopupMenuItem<String>(
                    value: 'room_management',
                    height: 48,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.meeting_room_outlined, color: HomeColors.primary, size: 20),
                        SizedBox(width: 12),
                        Text(
                          'Room Management',
                          style: HomeTypography.labelStyle,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// 1.10.0 (OF-9 / B8): the height of a card name as drawn, per (name, text width, text scale, bold text). Home
  /// rebuilds at every mesh status (1.9.0 L-1) and Keetronics' grid laid out every name each time; now a name is laid
  /// out again only when one of these changes.
  final Map<(String, double, double, bool), double> _nameHeights = {};

  // Devices Grid / Empty State
  Widget _buildDevicesSection(BuildContext context, MeshController c, double availableWidth) {
    final devices = c.getBoardsForRoom(_selectedTab);

    if (devices.isEmpty) {
      return _buildEmptyDevicesState(context, _selectedTab);
    }

    final columnCount = availableWidth >= 900 ? 4 : (availableWidth >= 600 ? 3 : 2);

    // 1.10.0 (K-m5): the grid's real width - Keetronics assumed 640 from 600 dp on, while the page is narrower up to
    // 639 dp: the names were measured on wider cards, the rows came out too low and the cards overflowed
    return LayoutBuilder(builder: (context, constraints) {
      final gridWidth = constraints.maxWidth;
      final cardWidth = (gridWidth - (columnCount - 1) * HomeDimens.gapS) / columnCount;

      final textScaler = MediaQuery.textScalerOf(context);
      final textDirection = Directionality.maybeOf(context) ?? TextDirection.ltr;
      final textWidth = cardWidth - 2 * HomeDimens.deviceCardPadding;
      // 1.10.0 (B7): measured with the style the name is drawn with - the inherited text style and its height
      // behaviour, and bold when the phone's bold-text setting is on (Text adds it; a bold name needs more lines)
      final inherited = DefaultTextStyle.of(context);
      final bold = MediaQuery.boldTextOf(context);
      var nameStyle = inherited.style.merge(HomeTypography.bodyStyle);
      if (bold) nameStyle = nameStyle.merge(const TextStyle(fontWeight: FontWeight.bold));
      if (_nameHeights.length > 512) _nameHeights.clear();

      double nameHeight(String name) => _nameHeights.putIfAbsent((name, textWidth, textScaler.scale(16), bold), () {
            final painter = TextPainter(
              text: TextSpan(text: name, style: nameStyle),
              textDirection: textDirection,
              maxLines: 3,
              ellipsis: '…',
              textScaler: textScaler,
              textHeightBehavior: inherited.textHeightBehavior,
            )..layout(maxWidth: textWidth);
            final height = painter.height;
            painter.dispose();
            return height;
          });

      final iconWidth = (cardWidth * HomeDimens.deviceCardIconFactor)
          .clamp(HomeDimens.deviceCardIconMin, HomeDimens.deviceCardIconMax);
      final iconHeight = iconWidth / _BoardPicture.aspect;

      final rowCount = (devices.length + columnCount - 1) ~/ columnCount;
      final rowHeights = List<double>.generate(rowCount, (rowIndex) {
        final startIndex = rowIndex * columnCount;
        final endIndex = math.min(startIndex + columnCount, devices.length);
        double maxTextHeight = 0.0;
        for (int i = startIndex; i < endIndex; i++) {
          maxTextHeight = math.max(maxTextHeight, nameHeight(c.getNodeDisplayName(devices[i].uuid)));
        }

        // Card height = top padding + icon + gap + text + bottom padding + safety margin
        return (HomeDimens.deviceCardPadding +
                iconHeight +
                HomeDimens.deviceIconNameGap +
                maxTextHeight +
                HomeDimens.deviceCardPadding +
                2.0)
            .ceilToDouble();
      });

      return GridView.builder(
        padding: EdgeInsets.zero,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: _VariableRowGridDelegate(
          crossAxisCount: columnCount,
          crossAxisSpacing: HomeDimens.gapS,
          mainAxisSpacing: HomeDimens.gapS,
          rowHeights: rowHeights,
        ),
        itemCount: devices.length,
        itemBuilder: (context, i) {
          final node = devices[i];
          // P2: keyed by the board, so a card keeps its state (and its entrance) when the list changes
          return Entrance(
            key: ValueKey('entrance-${node.uuid}'),
            id: node.uuid,
            child: _buildDeviceCard(context, c, node, cardWidth),
          );
        },
      );
    });
  }

  /// P4 (inventory H12): Favorites keeps "No devices yet / Tap + to add one"; another room says how to fill it
  /// (long-press a board card to move it here) and adds the board right here (AddBoardScreen, as the room page).
  Widget _buildEmptyDevicesState(BuildContext context, String roomId) {
    final favorites = roomId == kFavoritesRoomId;
    return Container(
      key: ValueKey('home-empty-$roomId'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
      alignment: Alignment.center,
      decoration: HomeDecorations.cardDecoration,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          MergeSemantics(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: AppColors.softShield.withValues(alpha: 0.3),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.devices_outlined,
                      size: 26,
                      color: HomeColors.primary,
                    ),
                  ),
                ),
                const SizedBox(height: HomeDimens.gapM),
                Text(
                  favorites ? 'No devices yet' : 'No boards in this room',
                  textAlign: TextAlign.center,
                  style: HomeTypography.bodyStyle,
                ),
                const SizedBox(height: HomeDimens.gapXs),
                Text(
                  favorites ? 'Tap + to add one' : 'Long-press a board card to move it here',
                  textAlign: TextAlign.center,
                  style: HomeTypography.secondaryStyle.copyWith(
                    color: HomeTypography.secondaryColor,
                  ),
                ),
              ],
            ),
          ),
          if (!favorites) ...[
            const SizedBox(height: HomeDimens.gapM),
            OutlinedButton.icon(
              key: const ValueKey('home-add-board-here'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => AddBoardScreen(roomId: roomId)),
              ),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text(
                'Add board here',
                style: HomeTypography.labelStyle.copyWith(color: HomeColors.primary),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: HomeColors.primary,
                side: const BorderSide(color: HomeColors.primary),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDeviceCard(BuildContext context, MeshController c, ProvisionedMeshNode node, double cardWidth) {
    final displayName = c.getNodeDisplayName(node.uuid);
    // 1.10.0 (D4, K-m15): Keetronics' compact card shows the picture and the name only; TalkBack still reads what our
    // second line said (1.4.0 design 4.8): "<name>, <room> · <size>, <Online / Offline / what the board needs>" and
    // "needs attention" while its banner warns
    final roomName = c.getRoomForBoard(node.uuid)?.name ?? 'Favorites';
    final size = c.boardSizeOf(node.uuid);
    final spoken = [
      displayName,
      size == null ? roomName : '$roomName · $size',
      c.nodeStatusOf(node.uuid),
      if (c.bannerOf(node.uuid)?.warning ?? false) 'needs attention',
    ].join(', ');

    return PressableFeedback(
      key: ValueKey('home-board-${node.uuid}'),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => DeviceDetailScreen(node: node),
          ),
        );
      },
      // P4: a long-press moves the board to another room (haptic tick first, as Android's long-press). R3: Home's
      // own context - the card's grid item is gone when Home redraws during the move, and so was the toast + Undo
      onLongPress: () {
        HapticFeedback.selectionClick();
        showMoveBoardSheet(
          this.context,
          c,
          node.uuid,
          theme: HomeTypography.createScopedTheme(this.context),
          styles: const MoveBoardSheetStyles(
            titleStyle: HomeTypography.titleStyle,
            subtitleStyle: HomeTypography.subtitleStyle,
            secondaryStyle: HomeTypography.secondaryStyle,
            captionStyle: HomeTypography.captionStyle,
            bodyStyle: HomeTypography.bodyStyle,
            labelStyle: HomeTypography.labelStyle,
          ),
        );
      },
      borderRadius: BorderRadius.circular(HomeDimens.radiusCard),
      child: Container(
        decoration: HomeDecorations.cardDecoration,
        alignment: Alignment.topLeft,
        padding: const EdgeInsets.all(HomeDimens.deviceCardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _BoardPicture(
              label: spoken,
              isInputNode: c.isInputNode(node.uuid),
              cardWidth: cardWidth,
            ),
            const SizedBox(height: HomeDimens.deviceIconNameGap),
            // the picture carries the card's words for TalkBack (P5, 1.10.0 D4); the card reads "name, room \u00B7 size,
            // status, button". 1.10.0 (K-m4): the name as it is - words wrap at their spaces, and only a word wider
            // than the card (a long id) is broken by the text engine (Keetronics' U+200B between all letters of every
            // word over 8 letters broke "Chandelier" mid-word and made the text no longer the name)
            ExcludeSemantics(
              child: Text(
                displayName,
                maxLines: 3,
                softWrap: true,
                overflow: TextOverflow.ellipsis,
                style: HomeTypography.bodyStyle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Custom SliverGridDelegate that supports per-row dynamic heights, ensuring all cards
/// in the same row share the exact height of the tallest card in that row.
class _VariableRowGridDelegate extends SliverGridDelegate {
  final int crossAxisCount;
  final double mainAxisSpacing;
  final double crossAxisSpacing;
  final List<double> rowHeights;

  const _VariableRowGridDelegate({
    required this.crossAxisCount,
    required this.mainAxisSpacing,
    required this.crossAxisSpacing,
    required this.rowHeights,
  });

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final double crossAxisExtent =
        (constraints.crossAxisExtent - (crossAxisCount - 1) * crossAxisSpacing) / crossAxisCount;
    return _VariableRowGridLayout(
      crossAxisCount: crossAxisCount,
      mainAxisSpacing: mainAxisSpacing,
      crossAxisSpacing: crossAxisSpacing,
      rowHeights: rowHeights,
      crossAxisExtent: crossAxisExtent,
    );
  }

  @override
  bool shouldRelayout(covariant _VariableRowGridDelegate oldDelegate) {
    return oldDelegate.crossAxisCount != crossAxisCount ||
        oldDelegate.mainAxisSpacing != mainAxisSpacing ||
        oldDelegate.crossAxisSpacing != crossAxisSpacing ||
        !_listEquals(oldDelegate.rowHeights, rowHeights);
  }

  static bool _listEquals(List<double> a, List<double> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class _VariableRowGridLayout extends SliverGridLayout {
  final int crossAxisCount;
  final double mainAxisSpacing;
  final double crossAxisSpacing;
  final List<double> rowHeights;
  final double crossAxisExtent;
  final List<double> _rowOffsets;

  _VariableRowGridLayout({
    required this.crossAxisCount,
    required this.mainAxisSpacing,
    required this.crossAxisSpacing,
    required this.rowHeights,
    required this.crossAxisExtent,
  }) : _rowOffsets = _computeOffsets(rowHeights, mainAxisSpacing);

  static List<double> _computeOffsets(List<double> heights, double spacing) {
    final offsets = List<double>.filled(heights.length, 0.0);
    double current = 0.0;
    for (int i = 0; i < heights.length; i++) {
      offsets[i] = current;
      current += heights[i] + spacing;
    }
    return offsets;
  }

  @override
  double computeMaxScrollOffset(int childCount) {
    if (childCount == 0 || rowHeights.isEmpty) return 0.0;
    final int rowCount = (childCount + crossAxisCount - 1) ~/ crossAxisCount;
    final int lastRowIndex = (rowCount - 1).clamp(0, rowHeights.length - 1);
    return _rowOffsets[lastRowIndex] + rowHeights[lastRowIndex];
  }

  @override
  SliverGridGeometry getGeometryForChildIndex(int index) {
    final int rowIndex = (index ~/ crossAxisCount).clamp(0, rowHeights.length - 1);
    final int colIndex = index % crossAxisCount;
    final double scrollOffset = _rowOffsets[rowIndex];
    final double crossAxisOffset = colIndex * (crossAxisExtent + crossAxisSpacing);
    final double mainAxisExtent = rowHeights[rowIndex];

    return SliverGridGeometry(
      scrollOffset: scrollOffset,
      crossAxisOffset: crossAxisOffset,
      mainAxisExtent: mainAxisExtent,
      crossAxisExtent: crossAxisExtent,
    );
  }

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset) {
    if (rowHeights.isEmpty || scrollOffset <= 0.0) return 0;
    for (int i = 0; i < rowHeights.length; i++) {
      if (_rowOffsets[i] + rowHeights[i] >= scrollOffset) {
        return i * crossAxisCount;
      }
    }
    return (rowHeights.length - 1) * crossAxisCount;
  }

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset) {
    if (rowHeights.isEmpty) return 0;
    for (int i = rowHeights.length - 1; i >= 0; i--) {
      if (_rowOffsets[i] <= scrollOffset) {
        return math.min(rowHeights.length * crossAxisCount - 1, (i + 1) * crossAxisCount - 1);
      }
    }
    return crossAxisCount - 1;
  }
}

/// P5 (inventory H13 + I1): the panel photo of a board card, pre-cropped to its four rockers (aspect 1.9),
/// about a third of the card wide (48..80 px) and smaller when the text lines need the height. A TRF-02 Input
/// Node is not a switch panel: it gets an input icon. TalkBack reads the card here: [label] (1.10.0: the name, the
/// room · size, the status).
class _BoardPicture extends StatelessWidget {
  const _BoardPicture({required this.label, required this.isInputNode, required this.cardWidth});

  final String label;
  final bool isInputNode;
  final double cardWidth;

  static const double aspect = 1.9;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      var width = (cardWidth * HomeDimens.deviceCardIconFactor)
          .clamp(HomeDimens.deviceCardIconMin, HomeDimens.deviceCardIconMax);
      if (constraints.hasBoundedHeight && width / aspect > constraints.maxHeight) {
        width = constraints.maxHeight * aspect;
      }
      if (width > constraints.maxWidth) width = constraints.maxWidth;
      final height = width / aspect;
      final Widget picture = isInputNode
          ? Container(
              key: const ValueKey('board-picture-input'),
              width: width,
              height: height,
              decoration: BoxDecoration(
                color: AppColors.softShield.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Icon(Icons.sensors, size: height * 0.7, color: HomeColors.primary),
            )
          : ClipRRect(
              key: const ValueKey('board-picture-panel'),
              borderRadius: BorderRadius.circular(4),
              child: Image.asset(
                kBoardPanelAsset,
                width: width,
                height: height,
                // decoded at the size it is drawn (the 3.0x file is 1144 px wide); R4: at least 1 - a huge text
                // size can leave the picture 0 px, and Image asserts cacheWidth > 0
                cacheWidth: math.max(1, (width * MediaQuery.devicePixelRatioOf(context)).round()),
                fit: BoxFit.cover,
                filterQuality: FilterQuality.high,
                excludeFromSemantics: true,
                errorBuilder: (context, error, stackTrace) =>
                    Icon(Icons.developer_board, size: height, color: AppColors.mediumGray),
              ),
            );
      return Semantics(label: label, child: ExcludeSemantics(child: picture));
    });
  }
}

class _TabItem {
  final String id;
  final String label;
  const _TabItem({required this.id, required this.label});
}

/// Zero-dependency custom SVG vector renderer for icons in assets/icons/
class _SvgAssetIcon extends StatefulWidget {
  final String assetPath;
  final double size;
  final Color color;

  const _SvgAssetIcon({
    required this.assetPath,
    required this.size,
    required this.color,
  });

  @override
  State<_SvgAssetIcon> createState() => _SvgAssetIconState();
}

class _SvgAssetIconState extends State<_SvgAssetIcon> {
  static final Map<String, Path> _pathCache = {};

  static const Map<String, String> _builtInPaths = {
    'assets/icons/All_on_icon.svg':
        'm480-336 160.31-232.46H507.08L574-800H375.38v320H480v144Zm-40 129.85V-440H335.38v-400h291.54L560-608.46h156.15L440-206.15ZM480-480H375.38 480Z',
    'assets/icons/All_off_icon.svg':
        'M335.38-840h291.54L560-608.46h156.15l-102.38 149L585.23-488l55.08-80.46H520.92l-10.84-10.85L574-800H375.38v102.15l-40-40V-840ZM440-206.15V-440H335.38v-127.54L109.62-793.31l28.53-28.54 683.7 683.7-28.54 28.53-248.69-248.69L440-206.15Zm39.92-387.16Z',
    'assets/icons/Night_mood.svg':
        'M504-465.77ZM524-120H420l8.49-6.21q8.49-6.21 18.47-13.91 9.98-7.69 18.47-13.9l8.49-6.21h55.39q86.38-1.39 159.88-45.15Q762.69-249.15 805-325q-86-8.04-163-43.74-77-35.69-138-97.03-60.23-61-96.62-138Q371-680.77 364-766q-77 43-120.5 118.5T200-484q0 12 1.15 25.62 1.16 13.61 3.47 24.84l-5.85 2.04q-5.85 2.04-13.42 4.58-7.58 2.54-13.43 4.96l-5.84 2.42q-2.77-15.61-4.43-31.84Q160-467.62 160-484q0-116.77 67.23-210.58 67.23-93.81 177.39-130.8-4.16 93.61 28.69 180.03 32.84 86.43 99.23 152.81 66.38 66.39 152.81 99.23 86.42 32.85 180.03 28.69-36.76 110.16-130.69 177.39Q640.77-120 524-120Zm-284-40h180q25 0 42.5-17.5T480-220q0-25-17-42.5T422-280h-52l-20-48q-14-33-44-52.5T240-400q-50 0-85 34.5T120-280q0 50 35 85t85 35Zm0 40q-66.85-1.54-113.42-47.73Q80-213.92 80-280.23q0-66.3 46.58-113.04Q173.15-440 240.08-440q48.38 0 87.98 26.25 39.59 26.25 58.79 70.67l10 23.08h24.61q40.85.46 69.69 29.68Q520-261.11 520-219.99q0 41.84-29.08 70.91Q461.85-120 420-120H240Z',
    'assets/icons/Party_mood.svg':
        'm143.85-146.15 150.77-421.54 270.77 270.77-421.54 150.77ZM209.69-212l282-100-182-182-100 282Zm326.93-233.69-25.08-25.08 214.77-214.77q28.15-28.15 68.54-28.15 40.38 0 68.53 28.15l14.77 14.77-23.53 25.08-14.77-14.77q-18.62-18.62-44.23-18.62-25.62 0-44.24 18.62L536.62-445.69ZM404.31-578l-25.08-25.08 24-24q21.69-21.69 21.69-52.46T403.23-732l-24.46-24.46 25.08-25.08 24.46 24.46q32 32 32 77.54 0 45.54-32 77.54l-24 24Zm66.15 66.15-25.08-25.07 134.77-134.77q18.62-18.62 18.62-44.23 0-25.62-18.62-44.23l-54.77-54.77L550.46-840l54.77 54.77q28.92 28.92 28.92 69.31 0 40.38-28.92 69.3L470.46-511.85Zm132.31 132.31-25.08-25.08 31.7-31.69q32.76-32.77 79.3-32.77T768-436.31l31.69 31.69-25.07 25.08-31.7-31.69q-22.46-22.46-54.23-22.46-31.77 0-54.23 22.46l-31.69 31.69ZM209.69-212Z',
  };

  Path? _path;

  @override
  void initState() {
    super.initState();
    _loadPath();
  }

  @override
  void didUpdateWidget(covariant _SvgAssetIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.assetPath != widget.assetPath) {
      _loadPath();
    }
  }

  void _loadPath() {
    if (_pathCache.containsKey(widget.assetPath)) {
      _path = _pathCache[widget.assetPath];
      return;
    }

    if (_builtInPaths.containsKey(widget.assetPath)) {
      _path = _parseSvgPathToFlutterPath(_builtInPaths[widget.assetPath]!);
      _pathCache[widget.assetPath] = _path!;
    }

    // Load from rootBundle to guarantee fresh asset loading from assets/icons/
    rootBundle.loadString(widget.assetPath).then((svgString) {
      final dMatch = RegExp(r'd="([^"]+)"').firstMatch(svgString);
      if (dMatch != null) {
        final d = dMatch.group(1)!;
        final parsed = _parseSvgPathToFlutterPath(d);
        _pathCache[widget.assetPath] = parsed;
        if (mounted) {
          setState(() {
            _path = parsed;
          });
        }
      }
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final path = _path ??
        (_builtInPaths.containsKey(widget.assetPath)
            ? _parseSvgPathToFlutterPath(_builtInPaths[widget.assetPath]!)
            : null);

    if (path == null) {
      return SizedBox(width: widget.size, height: widget.size);
    }

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: CustomPaint(
        painter: _SvgVectorPainter(path: path, color: widget.color),
      ),
    );
  }

  static Path _parseSvgPathToFlutterPath(String d) {
    final tokens = <String>[];
    final regex = RegExp(r'([a-df-zA-DF-Z]|[-+]?(?:\d*\.\d+|\d+)(?:[eE][-+]?\d+)?)');
    for (final match in regex.allMatches(d)) {
      tokens.add(match.group(0)!);
    }

    final path = Path();
    int i = 0;
    String currentCmd = '';
    double curX = 0, curY = 0;
    double startX = 0, startY = 0;
    double lastCtrlX = 0, lastCtrlY = 0;
    String lastCmd = '';

    bool isCmd(String s) => RegExp(r'^[a-zA-Z]$').hasMatch(s);

    while (i < tokens.length) {
      final token = tokens[i];
      if (isCmd(token)) {
        currentCmd = token;
        i++;
      }

      switch (currentCmd) {
        case 'M':
          curX = double.parse(tokens[i++]);
          curY = double.parse(tokens[i++]);
          startX = curX;
          startY = curY;
          path.moveTo(curX, curY);
          while (i < tokens.length && !isCmd(tokens[i])) {
            curX = double.parse(tokens[i++]);
            curY = double.parse(tokens[i++]);
            path.lineTo(curX, curY);
          }
          break;
        case 'm':
          curX += double.parse(tokens[i++]);
          curY += double.parse(tokens[i++]);
          startX = curX;
          startY = curY;
          path.moveTo(curX, curY);
          while (i < tokens.length && !isCmd(tokens[i])) {
            curX += double.parse(tokens[i++]);
            curY += double.parse(tokens[i++]);
            path.lineTo(curX, curY);
          }
          break;
        case 'L':
          curX = double.parse(tokens[i++]);
          curY = double.parse(tokens[i++]);
          path.lineTo(curX, curY);
          break;
        case 'l':
          curX += double.parse(tokens[i++]);
          curY += double.parse(tokens[i++]);
          path.lineTo(curX, curY);
          break;
        case 'H':
          curX = double.parse(tokens[i++]);
          path.lineTo(curX, curY);
          break;
        case 'h':
          curX += double.parse(tokens[i++]);
          path.lineTo(curX, curY);
          break;
        case 'V':
          curY = double.parse(tokens[i++]);
          path.lineTo(curX, curY);
          break;
        case 'v':
          curY += double.parse(tokens[i++]);
          path.lineTo(curX, curY);
          break;
        case 'Q':
          final x1 = double.parse(tokens[i++]);
          final y1 = double.parse(tokens[i++]);
          final x = double.parse(tokens[i++]);
          final y = double.parse(tokens[i++]);
          path.quadraticBezierTo(x1, y1, x, y);
          lastCtrlX = x1;
          lastCtrlY = y1;
          curX = x;
          curY = y;
          break;
        case 'q':
          final dx1 = double.parse(tokens[i++]);
          final dy1 = double.parse(tokens[i++]);
          final dx = double.parse(tokens[i++]);
          final dy = double.parse(tokens[i++]);
          final x1 = curX + dx1;
          final y1 = curY + dy1;
          final x = curX + dx;
          final y = curY + dy;
          path.quadraticBezierTo(x1, y1, x, y);
          lastCtrlX = x1;
          lastCtrlY = y1;
          curX = x;
          curY = y;
          break;
        case 'T':
        case 't':
          double ctrlX = curX;
          double ctrlY = curY;
          if (lastCmd == 'Q' || lastCmd == 'q' || lastCmd == 'T' || lastCmd == 't') {
            ctrlX = 2 * curX - lastCtrlX;
            ctrlY = 2 * curY - lastCtrlY;
          }
          final isRel = currentCmd == 't';
          final x = isRel ? curX + double.parse(tokens[i++]) : double.parse(tokens[i++]);
          final y = isRel ? curY + double.parse(tokens[i++]) : double.parse(tokens[i++]);
          path.quadraticBezierTo(ctrlX, ctrlY, x, y);
          lastCtrlX = ctrlX;
          lastCtrlY = ctrlY;
          curX = x;
          curY = y;
          break;
        case 'Z':
        case 'z':
          path.close();
          curX = startX;
          curY = startY;
          break;
      }
      lastCmd = currentCmd;
    }
    return path;
  }
}

class _SvgVectorPainter extends CustomPainter {
  final Path path;
  final Color color;

  const _SvgVectorPainter({required this.path, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    // Material symbol SVG viewBox: 0 -960 960 960
    final scale = size.width / 960.0;
    canvas.scale(scale, scale);
    canvas.translate(0, 960.0);

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SvgVectorPainter oldDelegate) {
    return oldDelegate.path != path || oldDelegate.color != color;
  }
}

/// Expands the hit test area beyond the widget's visual/layout bounds by [padding],
/// without consuming any layout space or shifting adjacent widgets.
class _HitTestPadding extends SingleChildRenderObjectWidget {
  const _HitTestPadding({
    required this.padding,
    required super.child,
  });

  final EdgeInsets padding;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderHitTestPadding(padding);

  @override
  void updateRenderObject(BuildContext context, covariant _RenderHitTestPadding renderObject) {
    renderObject.padding = padding;
  }
}

class _RenderHitTestPadding extends RenderProxyBox {
  _RenderHitTestPadding(this.padding);

  EdgeInsets padding;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final Rect targetRect = Rect.fromLTRB(
      -padding.left,
      -padding.top,
      size.width + padding.right,
      size.height + padding.bottom,
    );
    if (targetRect.contains(position)) {
      final clampedX = position.dx.clamp(0.0, size.width);
      final clampedY = position.dy.clamp(0.0, size.height);
      final childPosition = Offset(clampedX, clampedY);
      if (child != null && child!.hitTest(result, position: childPosition)) {
        result.add(BoxHitTestEntry(this, position));
        return true;
      }
      result.add(BoxHitTestEntry(this, position));
      return true;
    }
    return false;
  }
}

