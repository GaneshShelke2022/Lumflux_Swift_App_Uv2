// test/kth_corridor_node_views_test.dart
// Verification test suite for KTH and Corridor node detail UI.
// 1.7.0 (Agragamee): STEP 6 tested V2's guesses from names and lamps - they are gone (DeviceDetailScreen decides from
// the board's DPs; lumflux_170_test.dart has the page tests); it now tests the status tiles from the DPs. The slider
// row sends its value once, when it is let go.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/mesh/kipl_hotel.dart';
import 'package:ble_mesh_app/views/components/hotel_status.dart';
import 'package:ble_mesh_app/theme/node_detail_styles.dart';
import 'package:ble_mesh_app/views/boards/node_detail_widgets.dart';
import 'segoe_font.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // 1.7.0: the app's Segoe UI instead of the test font (its glyphs are one em wide - false overflows)
  setUpAll(loadSegoeUi);

  group('STEP 1: NodeDetailStyles Typography and Tokens', () {
    test('fontFamily and fallback stack', () {
      expect(NodeDetailStyles.fontFamily, 'Segoe UI');
      expect(NodeDetailStyles.fontFamilyFallback, ['Selawik', 'Roboto', 'sans-serif']);
      expect(NodeDetailStyles.defaultWeight, FontWeight.w400);
      expect(NodeDetailStyles.emphasisWeight, FontWeight.w600);
    });

    test('colors and opaque secondary blend (~70%)', () {
      expect(NodeDetailStyles.textColor, const Color(0xFF434242));
      expect(NodeDetailStyles.secondaryColor, const Color(0xFF7B7B7B));
      expect(NodeDetailStyles.secondaryColor.a, 1.0); // Opaque tone, no Opacity widget
      expect(NodeDetailStyles.primaryOrange, const Color(0xFFF56A00));
      expect(NodeDetailStyles.successGreen, const Color(0xFF2E7D32));
      expect(NodeDetailStyles.warningAmber, const Color(0xFFE65100));
      expect(NodeDetailStyles.pageBackground, const Color(0xFFFBF8F2));
      expect(NodeDetailStyles.cardBackground, const Color(0xFFFFFFFF));
    });

    test('named text styles sizes and weights', () {
      expect(NodeDetailStyles.titleStyle.fontSize, 20);
      expect(NodeDetailStyles.titleStyle.fontWeight, FontWeight.w400);
      expect(NodeDetailStyles.titleStyle.color, const Color(0xFF434242));

      expect(NodeDetailStyles.subtitleStyle.fontSize, 18);
      expect(NodeDetailStyles.subtitleStyle.fontWeight, FontWeight.w400);
      expect(NodeDetailStyles.subtitleStyle.color, const Color(0xFF434242));

      expect(NodeDetailStyles.bodyStyle.fontSize, 16);
      expect(NodeDetailStyles.bodyStyle.fontWeight, FontWeight.w400);
      expect(NodeDetailStyles.bodyStyle.color, const Color(0xFF434242));

      expect(NodeDetailStyles.secondaryStyle.fontSize, 14);
      expect(NodeDetailStyles.secondaryStyle.fontWeight, FontWeight.w400);
      expect(NodeDetailStyles.secondaryStyle.color, const Color(0xFF7B7B7B));

      expect(NodeDetailStyles.captionStyle.fontSize, 12);
      expect(NodeDetailStyles.captionStyle.fontWeight, FontWeight.w400);
      expect(NodeDetailStyles.captionStyle.color, const Color(0xFF7B7B7B));

      expect(NodeDetailStyles.sectionLabelStyle.fontSize, 12);
      expect(NodeDetailStyles.sectionLabelStyle.letterSpacing, 0.8);
    });

    test('layout dimension constants', () {
      expect(NodeDetailStyles.kContentMaxWidth, 600.0);
      expect(NodeDetailStyles.kSideMargin, 14.0);
      expect(NodeDetailStyles.kBlockGap, 12.0);
      expect(NodeDetailStyles.kSectionLabelGap, 8.0);
      expect(NodeDetailStyles.kCardRadius, 20.0);
      expect(NodeDetailStyles.kHeaderIconTileSize, 52.0);
      expect(NodeDetailStyles.kRowIconTileSize, 44.0);
      expect(NodeDetailStyles.kStatusTilePadding, 14.0);
      expect(NodeDetailStyles.kMinTapTarget, 48.0);
      expect(NodeDetailStyles.kStatusTileStackBreakpoint, 340.0);
    });
  });

  group('STEP 2: Header Card Component', () {
    testWidgets('renders key icon, title, address line, online pill and chips', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NodeDetailHeaderCard(
              icon: Icons.vpn_key_outlined,
              title: 'Room Lr',
              addressText: 'Address 0x5b · Group 0xC000',
              isOnline: true,
              roomName: 'Living Room',
              roomLinkText: 'Room link: on (group 0xC000)',
              roomScenesText: 'Room scenes: on',
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.vpn_key_outlined), findsOneWidget);
      expect(find.text('Room Lr'), findsOneWidget);
      expect(find.text('Address 0x5b · Group 0xC000'), findsOneWidget);
      expect(find.text('Online'), findsOneWidget);
      expect(find.text('Room: Living Room'), findsOneWidget);
      expect(find.text('Room link: on (group 0xC000)'), findsOneWidget);
      expect(find.text('Room scenes: on'), findsOneWidget);
    });

    testWidgets('renders offline pill when offline', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NodeDetailHeaderCard(
              icon: Icons.meeting_room_outlined,
              title: 'Corridor, Floor 2',
              addressText: 'Address 0x21 · Group 0xC100',
              isOnline: false,
            ),
          ),
        ),
      );

      expect(find.text('Offline'), findsOneWidget);
      expect(find.byIcon(Icons.meeting_room_outlined), findsOneWidget);
    });
  });

  group('STEP 3: Status Tiles & Stacking', () {
    testWidgets('renders active, inactive, and warning status tiles', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              child: NodeStatusTilesGroup(
                tile1: NodeStatusTileItem(
                  icon: Icons.credit_card_outlined,
                  label: 'Key card',
                  value: 'Card in',
                  caption: 'Reported by KTH',
                  isActive: true,
                ),
                tile2: NodeStatusTileItem(
                  icon: Icons.power_settings_new_outlined,
                  label: 'Main power',
                  value: 'needs panel firmware V0.8.0',
                  caption: 'Room occupied',
                  isActive: false,
                  isWarning: true,
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Key card'), findsOneWidget);
      expect(find.text('Card in'), findsOneWidget);
      expect(find.text('Reported by KTH'), findsOneWidget);

      expect(find.text('Main power'), findsOneWidget);
      expect(find.text('needs panel firmware V0.8.0'), findsOneWidget);
      expect(find.text('Room occupied'), findsOneWidget);

      // Verify side by side (same top Y) at 400px
      final pos1 = tester.getTopLeft(find.text('Key card'));
      final pos2 = tester.getTopLeft(find.text('Main power'));
      expect(pos1.dy, closeTo(pos2.dy, 1.0));
    });

    testWidgets('stacks status tiles vertically below 340px width', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320, // below 340px breakpoint
              child: NodeStatusTilesGroup(
                tile1: NodeStatusTileItem(
                  icon: Icons.credit_card_outlined,
                  label: 'Key card',
                  value: 'Card in',
                  caption: 'Reported by KTH',
                  isActive: true,
                ),
                tile2: NodeStatusTileItem(
                  icon: Icons.power_settings_new_outlined,
                  label: 'Main power',
                  value: 'On',
                  caption: 'Room occupied',
                  isActive: true,
                ),
              ),
            ),
          ),
        ),
      );

      // Verify vertically stacked (pos2.dy > pos1.dy)
      final pos1 = tester.getTopLeft(find.text('Key card'));
      final pos2 = tester.getTopLeft(find.text('Main power'));
      expect(pos2.dy, greaterThan(pos1.dy + 30));
    });
  });

  group('STEP 4: Control Rows, Switch & Slider', () {
    testWidgets('NodeControlRow renders icon, name, state and switch', (tester) async {
      bool toggledValue = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NodeControlCard(
              children: [
                NodeControlRow(
                  icon: Icons.do_not_disturb_on,
                  name: 'Do not disturb',
                  isOn: false,
                  onToggle: (v) => toggledValue = v,
                ),
                NodeControlRow(
                  icon: Icons.cleaning_services,
                  name: 'Make my room',
                  isOn: true,
                  onToggle: (v) => toggledValue = v,
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Do not disturb'), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);
      expect(find.text('Make my room'), findsOneWidget);
      expect(find.text('On'), findsOneWidget);

      // Tap the switch on "Do not disturb"
      await tester.tap(find.text('Do not disturb'));
      await tester.pump();
      expect(toggledValue, true);
    });

    testWidgets('NodeDetailSliderRow renders label, percentage, and sends once when let go (1.7.0)', (tester) async {
      final sent = <double>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NodeDetailSliderRow(
              label: 'Brightness',
              value: 7.0,
              min: 0.0,
              max: 10.0,
              onChangeEnd: sent.add,
            ),
          ),
        ),
      );

      expect(find.text('Brightness'), findsOneWidget);
      expect(find.text('70%'), findsOneWidget);

      // a drag: the page follows the finger, one value goes out at the end (V2 sent one per step)
      final slider = find.byType(Slider);
      final box = tester.getRect(slider);
      final gesture = await tester.startGesture(Offset(box.left + box.width * 0.70, box.center.dy));
      for (var i = 1; i <= 5; i++) {
        await gesture.moveBy(Offset(-box.width * 0.04, 0));
        await tester.pump();
      }
      expect(sent, isEmpty, reason: 'nothing is sent while dragging');
      await gesture.up();
      await tester.pump();
      expect(sent, hasLength(1));
      expect(sent.single, lessThan(7.0));
    });

    testWidgets('NodeDetailSliderRow: a fan speed / set point shows the raw value (1.7.0)', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NodeDetailSliderRow(label: 'Speed', value: 3.0, min: 0.0, max: 4.0, percent: false, onChangeEnd: (_) {}),
          ),
        ),
      );
      expect(find.text('Speed'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('NodeDetailSwitch touch target is at least 48x48', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NodeDetailSwitch(
              value: true,
              onChanged: (_) {},
            ),
          ),
        ),
      );

      final switchSize = tester.getSize(find.byType(NodeDetailSwitch));
      expect(switchSize.width, greaterThanOrEqualTo(48.0));
      expect(switchSize.height, greaterThanOrEqualTo(48.0));
    });
  });

  group('STEP 5: Responsive & Accessibility verification', () {
    final viewports = [
      ('320px narrow phone', const Size(320, 600)),
      ('360px normal phone', const Size(360, 640)),
      ('411px large phone', const Size(411, 731)),
      ('768px tablet', const Size(768, 1024)),
      ('Landscape', const Size(800, 450)),
    ];

    for (final (label, size) in viewports) {
      testWidgets('renders cleanly on $label (${size.width}x${size.height})', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              backgroundColor: NodeDetailStyles.pageBackground,
              body: Builder(
                builder: (context) => NodeDetailStyles.wrapWithClampedMediaQuery(
                  context,
                  SingleChildScrollView(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: NodeDetailStyles.kContentMaxWidth),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: NodeDetailStyles.kSideMargin),
                        child: Column(
                          children: [
                            NodeDetailHeaderCard(
                              icon: Icons.vpn_key_outlined,
                              title: 'Room Lr',
                              addressText: 'Address 0x5b · Group 0xC000',
                              isOnline: true,
                            ),
                            const SizedBox(height: NodeDetailStyles.kBlockGap),
                            const NodeDetailSectionLabel(label: 'KEY TAG HOLDER'),
                            const SizedBox(height: NodeDetailStyles.kSectionLabelGap),
                            NodeStatusTilesGroup(
                              tile1: NodeStatusTileItem(
                                icon: Icons.credit_card_outlined,
                                label: 'Key card',
                                value: 'Card in',
                                caption: 'Reported by KTH',
                                isActive: true,
                              ),
                              tile2: NodeStatusTileItem(
                                icon: Icons.power_settings_new_outlined,
                                label: 'Main power',
                                value: 'On',
                                caption: 'Room occupied',
                                isActive: true,
                              ),
                            ),
                            const SizedBox(height: NodeDetailStyles.kBlockGap),
                            const NodeDetailSectionLabel(label: 'SCENES'),
                            const SizedBox(height: NodeDetailStyles.kSectionLabelGap),
                            NodeControlCard(
                              children: [
                                NodeControlRow(
                                  icon: Icons.do_not_disturb_on,
                                  name: 'Do not disturb',
                                  isOn: false,
                                  onToggle: (_) {},
                                ),
                                NodeControlRow(
                                  icon: Icons.cleaning_services,
                                  name: 'Make my room',
                                  isOn: true,
                                  onToggle: (_) {},
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull, reason: 'No layout overflow or exceptions on $label');
      });
    }

    testWidgets('respects reduced motion (disableAnimations = true)', (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            home: Scaffold(
              body: NodeDetailStaggeredEntrance(
                index: 0,
                child: NodeDetailPressable(
                  onTap: () {},
                  child: const Text('Press me'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('Press me'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('textScaler is clamped to 1.2 maximum', (tester) async {
      late BuildContext capturedContext;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2.0)), // Extreme text scale
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  return NodeDetailStyles.wrapWithClampedMediaQuery(
                    context,
                    Builder(
                      builder: (innerContext) {
                        capturedContext = innerContext;
                        return const Text('Test Scale');
                      },
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );

      final media = MediaQuery.of(capturedContext);
      expect(media.textScaler.scale(10.0), closeTo(12.0, 0.01)); // Clamped to max 1.2 * 10 = 12
    });
  });

  group("STEP 6 (1.7.0): the status tiles come from the board's DPs, never from names or lamps", () {
    HotelDp dp(int value) => HotelDp(exposed: true, value: value, epoch: 0);
    const kth = KiplBoardKind.kth;

    test('Key card = DP 0xA401: 1 in / 0 no card / 2 refused; offline = the last report', () {
      expect(hotelKeyCardTile(HotelBoardView(kind: kth, keyCard: dp(kKeyCardIn)), online: true).value, 'Card in');
      expect(hotelKeyCardTile(HotelBoardView(kind: kth, keyCard: dp(kKeyCardIn)), online: true).active, isTrue);
      expect(hotelKeyCardTile(HotelBoardView(kind: kth, keyCard: dp(kKeyCardNone)), online: true).value, 'No card');
      final refused = hotelKeyCardTile(HotelBoardView(kind: kth, keyCard: dp(kKeyCardRefused)), online: true);
      expect(refused.value, 'Refused');
      expect(refused.warning, isTrue);
      final offline = hotelKeyCardTile(HotelBoardView(kind: kth, keyCard: dp(kKeyCardIn)), online: false);
      expect(offline.value, 'Card in');
      expect(offline.caption, contains('offline'));
      expect(offline.active, isFalse);
    });

    test('nothing heard is never "No card" (V2 showed "No card - Reported by KTH" always)', () {
      expect(hotelKeyCardTile(const HotelBoardView(kind: kth), online: true).value, 'Not read yet');
      expect(hotelKeyCardTile(const HotelBoardView(kind: kth, reading: true), online: true).value, 'Reading...');
      expect(hotelKeyCardTile(const HotelBoardView(kind: kth, keyCard: HotelDp(noAnswer: true)), online: true).value,
          'No answer');
      expect(hotelKeyCardTile(const HotelBoardView(kind: kth), online: false).value, 'Unknown');
      expect(hotelKeyCardTile(const HotelBoardView(kind: kth, needsFirmware: true), online: true).value,
          'needs panel firmware V0.9.0');
      expect(hotelKeyCardTile(const HotelBoardView(kind: kth, keyCard: HotelDp(exposed: false)), online: true).value,
          'Not reported');
    });

    test("Main power = the occupancy DP 0x0301, not the room's lights", () {
      final on = hotelMainPowerTile(HotelBoardView(kind: kth, mainPower: dp(1)), online: true);
      expect(on.value, 'On');
      expect(on.caption, 'Room occupied');
      expect(on.active, isTrue);
      final off = hotelMainPowerTile(HotelBoardView(kind: kth, mainPower: dp(0)), online: true);
      expect(off.value, 'Off');
      expect(off.caption, 'Room unoccupied');
      expect(hotelMainPowerTile(const HotelBoardView(kind: kth), online: true).value, 'Not read yet');
    });

    test("Corridor lock = DP 0xA501: 1 locked to the room's KTH / 0 free", () {
      const corridor = KiplBoardKind.corridor;
      expect(hotelLockTile(HotelBoardView(kind: corridor, lock: dp(kCorridorLocked)), online: true).value, 'Locked');
      expect(hotelLockTile(HotelBoardView(kind: corridor, lock: dp(kCorridorFree)), online: true).value, 'Free');
      expect(HotelBoardView(kind: corridor, lock: dp(kCorridorLocked)).locked, isTrue);
      expect(HotelBoardView(kind: corridor, lock: dp(kCorridorFree)).locked, isFalse);
    });

    test('the kind: a KTH by its DP (or its name KIPL-KTH- until the DP answered), a corridor panel by 0xA501 only', () {
      expect(hotelKindOf(keyCard: dp(1), lock: HotelDp.unknown), KiplBoardKind.kth);
      expect(hotelKindOf(keyCard: HotelDp.unknown, lock: HotelDp.unknown, kthName: true), KiplBoardKind.kth);
      expect(hotelKindOf(keyCard: const HotelDp(exposed: false), lock: HotelDp.unknown, kthName: true),
          KiplBoardKind.panel, reason: 'the DP wins over the name');
      expect(hotelKindOf(keyCard: const HotelDp(exposed: false), lock: dp(1)), KiplBoardKind.corridor);
      // V2 took every KIPL-2M-XXYYZZ for a corridor panel: a board with nothing heard is a panel
      expect(hotelKindOf(keyCard: HotelDp.unknown, lock: HotelDp.unknown), KiplBoardKind.panel);
    });
  });

  group('STEP 7: Top Alignment and Status Rules Verification', () {
    test('NodeDetailStyles noteStyle uses Segoe UI Semilight w300', () {
      expect(NodeDetailStyles.noteStyle.fontSize, 12);
      expect(NodeDetailStyles.noteStyle.fontWeight, FontWeight.w300);
      expect(NodeDetailStyles.noteStyle.color, NodeDetailStyles.secondaryColor);
    });

    testWidgets('top alignment anchors content to the top below app bar without vertical centering gap', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(title: const Text('KIPL-KTH-4616FA')),
            body: SafeArea(
              top: false,
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: NodeDetailStyles.kContentMaxWidth),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: NodeDetailStyles.kSideMargin,
                      vertical: 12,
                    ),
                    child: Column(
                      children: [
                        NodeDetailHeaderCard(
                          icon: Icons.vpn_key_outlined,
                          title: 'Living Room',
                          addressText: 'Address 0x2c · Group 0xC000',
                          isOnline: true,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      // Verify that the header card is positioned near the top of the body (just below AppBar ~56px + padding 12px)
      final cardPos = tester.getTopLeft(find.byType(NodeDetailHeaderCard));
      expect(cardPos.dy, lessThan(120.0), reason: 'Card must start near top, not centered ~250px down');
    });

    testWidgets('corridor view layout contains STATUS and SCENES but NO key card or main power', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: NodeDetailStyles.pageBackground,
            body: SafeArea(
              top: false,
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: NodeDetailStyles.kContentMaxWidth),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Column(
                      children: [
                        NodeDetailHeaderCard(
                          icon: Icons.meeting_room_outlined,
                          title: 'Living Room',
                          addressText: 'Address 0x25 · Group 0xC000',
                          isOnline: false,
                        ),
                        const SizedBox(height: 12),
                        const NodeDetailSectionLabel(label: 'STATUS'),
                        const SizedBox(height: 8),
                        NodeStatusTilesGroup(
                          tile1: NodeStatusTileItem(
                            icon: Icons.link,
                            label: 'Mesh link',
                            value: 'Unlinked',
                            caption: 'Group 0xC000',
                            isActive: false,
                          ),
                        ),
                        const SizedBox(height: 12),
                        const NodeDetailSectionLabel(label: 'SCENES'),
                        const SizedBox(height: 8),
                        NodeControlCard(
                          children: [
                            NodeControlRow(
                              icon: Icons.do_not_disturb_on,
                              name: 'Do not disturb',
                              isOn: false,
                              onToggle: (_) {},
                            ),
                            NodeControlRow(
                              icon: Icons.cleaning_services,
                              name: 'Make my room',
                              isOn: false,
                              onToggle: (_) {},
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      // Verify Corridor elements
      expect(find.text('STATUS'), findsOneWidget);
      expect(find.text('Mesh link'), findsOneWidget);
      expect(find.text('SCENES'), findsOneWidget);
      expect(find.text('Do not disturb'), findsOneWidget);
      expect(find.text('Make my room'), findsOneWidget);

      // Verify that KEY TAG HOLDER, Key card, Main power, and occupancy note are NOT in Corridor
      expect(find.text('KEY TAG HOLDER'), findsNothing);
      expect(find.text('Key card'), findsNothing);
      expect(find.text('Main power'), findsNothing);
      expect(find.textContaining('card-out delay'), findsNothing);
    });
  });

  group('STEP 8: Updated KTH UI Requirements Verification', () {
    testWidgets('KTH header card renders KTH title, key icon, address, no status badge, no room chips, no icon background', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NodeDetailHeaderCard(
              icon: Icons.vpn_key_outlined,
              title: 'KTH',
              titleFontWeight: FontWeight.w400,
              addressText: 'Address 0x1d · Group -',
              isOnline: true,
              showStatusBadge: false,
              showIconBackground: false,
            ),
          ),
        ),
      );

      // Verify title "KTH" with FontWeight.w400
      final titleFinder = find.text('KTH');
      expect(titleFinder, findsOneWidget);
      final Text titleText = tester.widget(titleFinder);
      expect(titleText.style?.fontWeight, FontWeight.w400);

      // Verify key icon and address
      expect(find.byIcon(Icons.vpn_key_outlined), findsOneWidget);
      expect(find.text('Address 0x1d · Group -'), findsOneWidget);

      // Verify no Online/Offline badge and no chips
      expect(find.text('Online'), findsNothing);
      expect(find.text('Offline'), findsNothing);
      expect(find.textContaining('Room:'), findsNothing);
      expect(find.textContaining('Room link:'), findsNothing);
    });

    testWidgets('KTH section label renders with fontSize 16 and FontWeight.w400', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: NodeDetailSectionLabel(
              label: 'KEY TAG HOLDER',
              fontSize: 16,
            ),
          ),
        ),
      );

      final labelFinder = find.text('KEY TAG HOLDER');
      expect(labelFinder, findsOneWidget);
      final Text labelText = tester.widget(labelFinder);
      expect(labelText.style?.fontSize, 16);
      expect(labelText.style?.fontWeight, FontWeight.w400);
    });

    testWidgets('KTH status cards render enlarged fonts, FontWeight.w400, and primary orange icons', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              child: NodeStatusTilesGroup(
                tile1: NodeStatusTileItem(
                  icon: Icons.credit_card_outlined,
                  iconColor: NodeDetailStyles.primaryOrange,
                  label: 'Key card',
                  labelFontSize: 17,
                  value: 'Reading...',
                  valueFontSize: 22,
                  valueFontWeight: FontWeight.w400,
                  caption: 'Asking the board',
                  captionFontSize: 14,
                  isActive: false,
                ),
                tile2: NodeStatusTileItem(
                  icon: Icons.power_settings_new_outlined,
                  iconColor: NodeDetailStyles.primaryOrange,
                  label: 'Main power',
                  labelFontSize: 17,
                  value: 'On',
                  valueFontSize: 22,
                  valueFontWeight: FontWeight.w400,
                  caption: 'Room occupied',
                  captionFontSize: 14,
                  isActive: true,
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Key card'), findsOneWidget);
      final Text labelText = tester.widget(find.text('Key card'));
      expect(labelText.style?.fontSize, 17);
      expect(labelText.style?.fontWeight, FontWeight.w400);

      expect(find.text('Reading...'), findsOneWidget);
      final Text valueText = tester.widget(find.text('Reading...'));
      expect(valueText.style?.fontSize, 22);
      expect(valueText.style?.fontWeight, FontWeight.w400);

      expect(find.text('Asking the board'), findsOneWidget);
      final Text captionText = tester.widget(find.text('Asking the board'));
      expect(captionText.style?.fontSize, 14);
      expect(captionText.style?.fontWeight, FontWeight.w400);

      // Verify icon color is theme primary orange
      final Icon cardIcon = tester.widget(find.byIcon(Icons.credit_card_outlined));
      expect(cardIcon.color, NodeDetailStyles.primaryOrange);
      final Icon powerIcon = tester.widget(find.byIcon(Icons.power_settings_new_outlined));
      expect(powerIcon.color, NodeDetailStyles.primaryOrange);
    });

    testWidgets('KTH scenes rows render enlarged icons and names without icon background and without ON/OFF label', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NodeControlCard(
              children: [
                NodeControlRow(
                  icon: Icons.do_not_disturb_on,
                  name: 'Do not disturb',
                  isOn: false,
                  onToggle: (_) {},
                  onRename: () {},
                  iconSize: 28,
                  tileBoxSize: 56,
                  nameFontSize: 19,
                  alwaysPrimaryIcon: true,
                  showIconBackground: false,
                  showStateLabel: false,
                ),
                NodeControlRow(
                  icon: Icons.cleaning_services,
                  name: 'Make my room',
                  isOn: true,
                  onToggle: (_) {},
                  onRename: () {},
                  iconSize: 28,
                  tileBoxSize: 56,
                  nameFontSize: 19,
                  alwaysPrimaryIcon: true,
                  showIconBackground: false,
                  showStateLabel: false,
                ),
              ],
            ),
          ),
        ),
      );

      // Verify name font size 19 and weight w400
      final Text dndName = tester.widget(find.text('Do not disturb'));
      expect(dndName.style?.fontSize, 19);
      expect(dndName.style?.fontWeight, FontWeight.w400);

      final Text mmrName = tester.widget(find.text('Make my room'));
      expect(mmrName.style?.fontSize, 19);
      expect(mmrName.style?.fontWeight, FontWeight.w400);

      // Verify ON/OFF status labels are NOT rendered below the names
      expect(find.text('Off'), findsNothing);
      expect(find.text('On'), findsNothing);

      // Verify icon size 28 and primary orange color
      final Icon dndIcon = tester.widget(find.byIcon(Icons.do_not_disturb_on));
      expect(dndIcon.size, 28);
      expect(dndIcon.color, NodeDetailStyles.primaryOrange);

      // Verify edit pencil and switch are rendered
      expect(find.byIcon(Icons.edit_outlined), findsNWidgets(2));
      expect(find.byType(NodeDetailSwitch), findsNWidgets(2));
      // Divider is rendered between rows
      expect(find.byType(Divider), findsOneWidget);
    });

    testWidgets('KTH layout renders cleanly on 320px width with textScaler 1.2 without overflow', (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.2)),
          child: MaterialApp(
            home: Scaffold(
              backgroundColor: NodeDetailStyles.pageBackground,
              body: Builder(
                builder: (context) => NodeDetailStyles.wrapWithClampedMediaQuery(
                  context,
                  SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: NodeDetailStyles.kContentMaxWidth),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: NodeDetailStyles.kSideMargin),
                        child: Column(
                          children: [
                            NodeDetailHeaderCard(
                              icon: Icons.vpn_key_outlined,
                              title: 'KTH',
                              titleFontWeight: FontWeight.w400,
                              addressText: 'Address 0x1d · Group -',
                              isOnline: true,
                              showStatusBadge: false,
                              showIconBackground: false,
                            ),
                            const SizedBox(height: NodeDetailStyles.kBlockGap),
                            const NodeDetailSectionLabel(
                              label: 'KEY TAG HOLDER',
                              fontSize: 16,
                            ),
                            const SizedBox(height: NodeDetailStyles.kSectionLabelGap),
                            NodeStatusTilesGroup(
                              tile1: NodeStatusTileItem(
                                icon: Icons.credit_card_outlined,
                                iconColor: NodeDetailStyles.primaryOrange,
                                label: 'Key card',
                                labelFontSize: 17,
                                value: 'Reading...',
                                valueFontSize: 22,
                                valueFontWeight: FontWeight.w400,
                                caption: 'Asking the board',
                                captionFontSize: 14,
                                isActive: false,
                              ),
                              tile2: NodeStatusTileItem(
                                icon: Icons.power_settings_new_outlined,
                                iconColor: NodeDetailStyles.primaryOrange,
                                label: 'Main power',
                                labelFontSize: 17,
                                value: 'On',
                                valueFontSize: 22,
                                valueFontWeight: FontWeight.w400,
                                caption: 'Room occupied',
                                captionFontSize: 14,
                                isActive: true,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: Text(
                                'Report only. Main power follows room occupancy. When the card leaves, the KTH keeps power on for the card-out delay.',
                                style: NodeDetailStyles.noteStyle.copyWith(
                                  fontSize: 14,
                                  height: 1.4,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                            ),
                            const SizedBox(height: NodeDetailStyles.kBlockGap),
                            const NodeDetailSectionLabel(label: 'SCENES'),
                            const SizedBox(height: NodeDetailStyles.kSectionLabelGap),
                            NodeControlCard(
                              children: [
                                NodeControlRow(
                                  icon: Icons.do_not_disturb_on,
                                  name: 'Do not disturb',
                                  isOn: false,
                                  onToggle: (_) {},
                                  onRename: () {},
                                  iconSize: 28,
                                  tileBoxSize: 56,
                                  nameFontSize: 19,
                                  alwaysPrimaryIcon: true,
                                  showIconBackground: false,
                                  showStateLabel: false,
                                ),
                                NodeControlRow(
                                  icon: Icons.cleaning_services,
                                  name: 'Make my room',
                                  isOn: true,
                                  onToggle: (_) {},
                                  onRename: () {},
                                  iconSize: 28,
                                  tileBoxSize: 56,
                                  nameFontSize: 19,
                                  alwaysPrimaryIcon: true,
                                  showIconBackground: false,
                                  showStateLabel: false,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull, reason: 'No layout overflow or exception on 320px with textScaler 1.2');
    });
  });
}

