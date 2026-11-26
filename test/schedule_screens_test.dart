// schedule_screens_test.dart - UI integration tests for SchedulesScreen and EditScheduleScreen.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:ble_mesh_app/controllers/mesh_controller.dart';
import 'package:ble_mesh_app/features/schedules/edit_schedule_screen.dart';
import 'package:ble_mesh_app/features/schedules/schedule_protocol.dart';
import 'package:ble_mesh_app/features/schedules/schedule_repository.dart';
import 'package:ble_mesh_app/mesh/kipl_contract.dart';
import 'package:ble_mesh_app/theme/app_theme.dart';
import 'package:ble_mesh_app/views/schedules/schedules_screen.dart';

import 'input_ui_smoke_test.dart' show QuietBlePlatform;
import 'lumflux_130_test.dart' show TestController, addBoards, openMemoryBoxes, kKitchenBoard, lampTile;
import 'review_lumflux_121_test.dart' show mockPluginChannels;
import 'segoe_font.dart';

class MockScheduleRepo extends ScheduleRepository {
  MockScheduleRepo({required super.controller}) {
    _mockSchedules = [];
    _mockHasMaster = true;
  }

  List<Schedule> _mockSchedules = [];
  bool _mockHasMaster = true;
  ScheduleTimeStatus? _mockTimeStatus;

  @override
  List<Schedule> get schedules => List.unmodifiable(_mockSchedules);

  @override
  bool get hasMaster => _mockHasMaster;

  @override
  ScheduleTimeStatus? get timeStatus => _mockTimeStatus;

  void setMockSchedules(List<Schedule> list) {
    _mockSchedules = List.of(list);
    notifyListeners();
  }

  void setMockHasMaster(bool val) {
    _mockHasMaster = val;
    notifyListeners();
  }

  void setMockTimeStatus(ScheduleTimeStatus? status) {
    _mockTimeStatus = status;
    notifyListeners();
  }

  @override
  Future<void> refresh() async {
    notifyListeners();
  }

  @override
  Future<void> saveSchedule(Schedule schedule) async {
    final idx = _mockSchedules.indexWhere((s) => s.id == schedule.id);
    if (idx >= 0) {
      _mockSchedules[idx] = schedule;
    } else {
      _mockSchedules.add(schedule.copyWith(id: _mockSchedules.length + 1));
    }
    notifyListeners();
  }

  @override
  Future<void> setScheduleEnabled(int id, bool enabled) async {
    final idx = _mockSchedules.indexWhere((s) => s.id == id);
    if (idx >= 0) {
      _mockSchedules[idx] = _mockSchedules[idx].copyWith(enabled: enabled);
      notifyListeners();
    }
  }

  @override
  Future<void> deleteSchedule(int id) async {
    _mockSchedules.removeWhere((s) => s.id == id);
    notifyListeners();
  }

  @override
  Future<void> runScheduleNow(int id) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadSegoeUi);
  ReactiveBlePlatform.instance = QuietBlePlatform();

  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  group('SchedulesScreen Widget Tests', () {
    late TestController c;
    late MockScheduleRepo mockRepo;

    setUp(() async {
      mockPluginChannels(messenger);
      messenger.setMockMethodCallHandler(
        const MethodChannel('fr.dooz.nordic_nrf_mesh/provisioned_mesh_node/00000000-0000-1000-8000-0000000000c2/methods'),
        (call) async => call.method == 'elements' ? [] : (call.method == 'unicastAddress' ? 0x0010 : null),
      );

      await openMemoryBoxes();
      c = TestController();
      await c.initHive();
      await addBoards(c, {kKitchenBoard: 'Kitchen Panel'});

      final lamp1 = lampTile(kKitchenBoard, 1, type: kDevSwitch, number: 1, on: true);
      c.setTiles([lamp1]);

      mockRepo = MockScheduleRepo(controller: c);
    });

    Widget wrapWithApp(Widget child, WidgetTester tester) {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      return MultiProvider(
        providers: [
          ChangeNotifierProvider<MeshController>.value(value: c),
          ChangeNotifierProvider<ScheduleRepository>.value(value: mockRepo),
        ],
        child: MaterialApp(
          theme: AppTheme.theme,
          home: child,
        ),
      );
    }

    testWidgets('Renders empty state when no schedules exist', (tester) async {
      mockRepo.setMockSchedules([]);
      mockRepo.setMockHasMaster(true);

      await tester.pumpWidget(wrapWithApp(SchedulesScreen(repository: mockRepo), tester));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Schedules'), findsOneWidget);
      expect(find.text('Automated timers & schedules'), findsOneWidget);
      expect(find.text('No schedules configured'), findsOneWidget);
      expect(find.text('Create Schedule'), findsOneWidget);
    });

    testWidgets('Renders schedule card when schedule exists and toggles active state', (tester) async {
      const schedule1 = Schedule(
        id: 1,
        name: 'Morning Lights',
        hour: 6,
        minute: 30,
        repeatType: ScheduleRepeatType.daily,
        enabled: true,
        actions: [
          ScheduleAction(target: 0x0011, value: true),
        ],
      );

      mockRepo.setMockSchedules([schedule1]);

      await tester.pumpWidget(wrapWithApp(SchedulesScreen(repository: mockRepo), tester));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Morning Lights'), findsOneWidget);
      expect(find.text('6:30 AM · Every day'), findsOneWidget);
      expect(find.text('1 Device'), findsOneWidget);

      // Verify toggle switch exists and is ON
      final switchFinder = find.byType(Switch);
      expect(switchFinder, findsOneWidget);
      final switchWidget = tester.widget<Switch>(switchFinder);
      expect(switchWidget.value, isTrue);

      // Tap toggle to pause schedule
      await tester.tap(switchFinder);
      await tester.pump();
      // Pump past AppToast timer (3.4 seconds)
      await tester.pump(const Duration(seconds: 4));

      expect(mockRepo.schedules.first.enabled, isFalse);
    });
  });

  group('EditScheduleScreen Widget Tests', () {
    late TestController c;
    late MockScheduleRepo mockRepo;

    setUp(() async {
      mockPluginChannels(messenger);
      messenger.setMockMethodCallHandler(
        const MethodChannel('fr.dooz.nordic_nrf_mesh/provisioned_mesh_node/00000000-0000-1000-8000-0000000000c2/methods'),
        (call) async => call.method == 'elements' ? [] : (call.method == 'unicastAddress' ? 0x0010 : null),
      );

      await openMemoryBoxes();
      c = TestController();
      await c.initHive();
      await addBoards(c, {kKitchenBoard: 'Kitchen Panel'});

      final lamp1 = lampTile(kKitchenBoard, 1, type: kDevSwitch, number: 1, on: true);
      final lamp2 = lampTile(kKitchenBoard, 2, type: kDevSwitch, number: 2, on: false);
      c.setTiles([lamp1, lamp2]);

      mockRepo = MockScheduleRepo(controller: c);
    });

    Widget wrapWithApp(Widget child, WidgetTester tester) {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      return MultiProvider(
        providers: [
          ChangeNotifierProvider<MeshController>.value(value: c),
          ChangeNotifierProvider<ScheduleRepository>.value(value: mockRepo),
        ],
        child: MaterialApp(
          theme: AppTheme.theme,
          home: child,
        ),
      );
    }

    testWidgets('Renders fields and populates time and repeat info', (tester) async {
      await tester.pumpWidget(
        wrapWithApp(
          EditScheduleScreen(repository: mockRepo),
          tester,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Create Schedule'), findsOneWidget);
      expect(find.text('Schedule Name'), findsOneWidget);
      expect(find.text('Execution Time'), findsOneWidget);
      expect(find.text('Repeat'), findsOneWidget);
      expect(find.text('Enable Schedule'), findsOneWidget);
      expect(find.text('Target Devices'), findsOneWidget);
      expect(find.text('Save Schedule'), findsOneWidget);
    });

    testWidgets('Entering schedule name enables save button if devices selected', (tester) async {
      await tester.pumpWidget(
        wrapWithApp(
          EditScheduleScreen(repository: mockRepo),
          tester,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Enter name
      await tester.enterText(find.byType(TextField), 'Evening Scene');
      await tester.pump();

      // Check device checkbox
      final checkboxFinder = find.byType(Checkbox).first;
      await tester.tap(checkboxFinder);
      await tester.pump();

      // Save button should be enabled
      final buttonFinder = find.widgetWithText(ElevatedButton, 'Save Schedule');
      expect(buttonFinder, findsOneWidget);
      final button = tester.widget<ElevatedButton>(buttonFinder);
      expect(button.onPressed, isNotNull);

      // Tap Save
      await tester.tap(buttonFinder);
      await tester.pump();
      // Pump past feedback modal auto-dismiss timer (2 seconds)
      await tester.pump(const Duration(seconds: 3));

      expect(mockRepo.schedules.length, 1);
      expect(mockRepo.schedules.first.name, 'Evening Scene');
      expect(mockRepo.schedules.first.id, inInclusiveRange(1, kScheduleMaxCount));
    });

    testWidgets('nextAvailableId finds lowest free slot', (tester) async {
      expect(mockRepo.nextAvailableId, 1);
      mockRepo.setMockSchedules([
        const Schedule(id: 1, hour: 8, minute: 0),
        const Schedule(id: 2, hour: 9, minute: 0),
      ]);
      expect(mockRepo.nextAvailableId, 3);

      // If slot 1 is removed, slot 1 should be reused first
      mockRepo.setMockSchedules([
        const Schedule(id: 2, hour: 9, minute: 0),
      ]);
      expect(mockRepo.nextAvailableId, 1);

      // If all 16 slots are full, returns 0
      final fullList = List.generate(
        16,
        (i) => Schedule(id: i + 1, hour: 10, minute: 0),
      );
      mockRepo.setMockSchedules(fullList);
      expect(mockRepo.nextAvailableId, 0);
    });
  });
}
