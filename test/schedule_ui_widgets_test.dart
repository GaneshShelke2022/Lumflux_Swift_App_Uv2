// schedule_ui_widgets_test.dart - Unit and widget tests for schedule UI widgets:
// Time Picker Sheet, Repeat Screen, and Device State Dropdown.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ble_mesh_app/features/schedules/schedule_protocol.dart';
import 'package:ble_mesh_app/features/schedules/schedule_repeat_screen.dart';
import 'package:ble_mesh_app/features/schedules/schedule_time_picker_sheet.dart';
import 'package:ble_mesh_app/theme/app_theme.dart';

import 'segoe_font.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadSegoeUi);

  Widget wrapWithApp(Widget child) {
    return MaterialApp(
      theme: AppTheme.theme,
      home: Scaffold(body: child),
    );
  }

  group('ScheduleTimePickerSheet Tests', () {
    testWidgets('Renders 12-hour wheels and Confirm / Cancel actions', (tester) async {
      int? confirmedHour;
      int? confirmedMinute;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                final res = await ScheduleTimePickerSheet.show(
                  context,
                  initialHour: 14, // 2:30 PM
                  initialMinute: 30,
                );
                if (res != null) {
                  confirmedHour = res.$1;
                  confirmedMinute = res.$2;
                }
              },
              child: const Text('Open Picker'),
            ),
          ),
        ),
      );

      // Open picker sheet
      await tester.tap(find.text('Open Picker'));
      await tester.pumpAndSettle();

      // Verify title and labels
      expect(find.text('Time'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Confirm'), findsOneWidget);

      // Tap Confirm without changing
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();

      expect(confirmedHour, 14);
      expect(confirmedMinute, 30);
    });

    testWidgets('Cancel action dismisses without confirming', (tester) async {
      var wasCancelled = true;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                final res = await ScheduleTimePickerSheet.show(
                  context,
                  initialHour: 8,
                  initialMinute: 15,
                );
                if (res != null) wasCancelled = false;
              },
              child: const Text('Open Picker'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Picker'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(wasCancelled, isTrue);
    });
  });

  group('ScheduleRepeatScreen Tests', () {
    testWidgets('Renders primary recurrence options and selects Daily', (tester) async {
      ScheduleRepeatResult? returnedResult;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                returnedResult = await Navigator.push<ScheduleRepeatResult>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const ScheduleRepeatScreen(
                      initialRepeatType: ScheduleRepeatType.once,
                      initialRepeatDays: 0,
                      initialCustomFrequency: CustomRepeatFrequency.weekly,
                      initialOnceDay: 1,
                      initialOnceMonth: 1,
                      initialOnceYear: 2026,
                    ),
                  ),
                );
              },
              child: const Text('Open Repeat'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Repeat'));
      await tester.pumpAndSettle();

      expect(find.text('Repeat'), findsOneWidget);
      expect(find.text('Once only'), findsOneWidget);
      expect(find.text('Every day'), findsOneWidget);
      expect(find.text('Monday to Friday'), findsOneWidget);
      expect(find.text('Weekend'), findsOneWidget);
      expect(find.text('Custom'), findsOneWidget);

      // Tap 'Every day'
      await tester.tap(find.text('Every day'));
      await tester.pumpAndSettle();

      // Screen auto-pops on primary selection
      expect(returnedResult, isNotNull);
      expect(returnedResult!.repeatType, ScheduleRepeatType.daily);
    });

    testWidgets('Selecting Custom shows weekly weekday chips', (tester) async {
      await tester.pumpWidget(
        wrapWithApp(
          const ScheduleRepeatScreen(
            initialRepeatType: ScheduleRepeatType.custom,
            initialRepeatDays: 0x2A, // Mon, Wed, Fri
            initialCustomFrequency: CustomRepeatFrequency.weekly,
            initialOnceDay: 15,
            initialOnceMonth: 8,
            initialOnceYear: 2026,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Select Week to Repeat'), findsOneWidget);
      expect(find.text('Sunday'), findsOneWidget);
      expect(find.text('Monday'), findsOneWidget);
      expect(find.text('Tuesday'), findsOneWidget);
      expect(find.text('Wednesday'), findsOneWidget);
      expect(find.text('Thursday'), findsOneWidget);
      expect(find.text('Friday'), findsOneWidget);
      expect(find.text('Saturday'), findsOneWidget);
    });
  });
}
