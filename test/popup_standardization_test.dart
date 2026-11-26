import 'package:ble_mesh_app/theme/app_theme.dart';
import 'package:ble_mesh_app/theme/popup_styles.dart';
import 'package:ble_mesh_app/widgets/confirmation_dialog.dart';
import 'package:ble_mesh_app/widgets/feedback_modal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'segoe_font.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadSegoeUi);

  group('STEP 1: PopupStyles typography and layout tokens', () {
    test('fontFamily and fallback', () {
      expect(PopupStyles.fontFamily, 'Segoe UI');
      expect(PopupStyles.fontFamilyFallback, ['Selawik', 'Roboto']);
      expect(PopupStyles.defaultWeight, FontWeight.w400);
    });

    test('colors preservation', () {
      expect(PopupStyles.textColor, AppColors.deepCharcoal);
      expect(PopupStyles.secondaryColor, AppColors.mediumGray);
      expect(PopupStyles.dangerColor, AppColors.dangerRed);
      expect(PopupStyles.actionColor, AppColors.actionOrange);
      expect(PopupStyles.surfaceColor, AppColors.pureWhite);
    });

    test('named popup text styles specifications', () {
      final styles = [
        PopupStyles.popupTitleStyle,
        PopupStyles.popupSubtitleStyle,
        PopupStyles.popupButtonStyle,
      ];

      for (final s in styles) {
        expect(s.fontFamily, 'Segoe UI');
        expect(s.fontFamilyFallback, ['Selawik', 'Roboto']);
        expect(s.fontWeight, FontWeight.w400);
        expect(s.letterSpacing, 0);
      }

      // popupTitleStyle: size 20, w400, height 1.3
      expect(PopupStyles.popupTitleStyle.fontSize, 20);
      expect(PopupStyles.popupTitleStyle.height, 1.3);

      // popupSubtitleStyle: size 18, w400, height 1.4
      expect(PopupStyles.popupSubtitleStyle.fontSize, 18);
      expect(PopupStyles.popupSubtitleStyle.height, 1.4);

      // popupButtonStyle: size 20, w400, height 1.3
      expect(PopupStyles.popupButtonStyle.fontSize, 20);
      expect(PopupStyles.popupButtonStyle.height, 1.3);
    });

    test('layout and sizing dimensions', () {
      expect(PopupStyles.maxDialogWidth, 420.0);
      expect(PopupStyles.cornerRadius, 24.0);
      expect(PopupStyles.horizontalInsetPadding, 24.0);
      expect(PopupStyles.verticalInsetPadding, 24.0);
      expect(PopupStyles.innerPadding, const EdgeInsets.fromLTRB(24, 24, 24, 20));
      expect(PopupStyles.titleToContentGap, 16.0);
      expect(PopupStyles.contentToButtonsGap, 24.0);
      expect(PopupStyles.buttonMinHeight, 48.0);
      expect(PopupStyles.buttonMinWidth, 96.0);
      expect(PopupStyles.buttonHorizontalPadding, 20.0);
      expect(PopupStyles.maxTextScale, 1.2);
      expect(PopupStyles.maxHeightFactor, 0.85);
    });
  });

  group('STEP 2: Reference Popups at Default Size', () {
    testWidgets('Reference 1: Success Feedback Dialog typography and layout', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FeedbackModalCard(
              variant: FeedbackVariant.success,
              heading: 'Great!',
              message: 'Scene updated successfully!',
              primaryButtonText: 'Ok',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Heading: size 20, w400, Segoe UI
      final headingFinder = find.text('Great!');
      expect(headingFinder, findsOneWidget);
      final headingText = tester.widget<Text>(headingFinder);
      expect(headingText.style?.fontSize, 20);
      expect(headingText.style?.fontWeight, FontWeight.w400);
      expect(headingText.style?.fontFamily, 'Segoe UI');
      expect(headingText.style?.fontFamilyFallback, ['Selawik', 'Roboto']);

      // Message: size 18, w400, Segoe UI
      final messageFinder = find.text('Scene updated successfully!');
      expect(messageFinder, findsOneWidget);
      final messageText = tester.widget<Text>(messageFinder);
      expect(messageText.style?.fontSize, 18);
      expect(messageText.style?.fontWeight, FontWeight.w400);
      expect(messageText.style?.fontFamily, 'Segoe UI');
      expect(messageText.style?.fontFamilyFallback, ['Selawik', 'Roboto']);

      // Button: size 20, w400, Segoe UI
      final buttonFinder = find.text('Ok');
      expect(buttonFinder, findsOneWidget);
      final buttonText = tester.widget<Text>(buttonFinder);
      expect(buttonText.style?.fontSize, 20);
      expect(buttonText.style?.fontWeight, FontWeight.w400);
      expect(buttonText.style?.fontFamily, 'Segoe UI');
      expect(buttonText.style?.fontFamilyFallback, ['Selawik', 'Roboto']);

      // Button target dimensions >= 96x48
      final buttonRenderBox = tester.renderObject<RenderBox>(find.byType(ElevatedButton));
      expect(buttonRenderBox.size.height, greaterThanOrEqualTo(48.0));
      expect(buttonRenderBox.size.width, greaterThanOrEqualTo(96.0));
    });

    testWidgets('Reference 2: Reset Node Confirmation Dialog typography and layout', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppConfirmationDialog(
              title: 'Reset Node',
              message: 'Reset this board? It forgets the network keys and all configuration.',
              confirmLabel: 'Reset Node',
              cancelLabel: 'Cancel',
              isDangerous: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Title: size 20, w400, Segoe UI
      final titleFinder = find.text('Reset Node').first;
      final titleText = tester.widget<Text>(titleFinder);
      expect(titleText.style?.fontSize, 20);
      expect(titleText.style?.fontWeight, FontWeight.w400);
      expect(titleText.style?.fontFamily, 'Segoe UI');
      expect(titleText.style?.fontFamilyFallback, ['Selawik', 'Roboto']);

      // Message: size 18, w400, Segoe UI
      final messageFinder = find.text('Reset this board? It forgets the network keys and all configuration.');
      expect(messageFinder, findsOneWidget);
      final messageText = tester.widget<Text>(messageFinder);
      expect(messageText.style?.fontSize, 18);
      expect(messageText.style?.fontWeight, FontWeight.w400);
      expect(messageText.style?.fontFamily, 'Segoe UI');
      expect(messageText.style?.fontFamilyFallback, ['Selawik', 'Roboto']);

      // Cancel button: size 20, w400
      final cancelFinder = find.text('Cancel');
      expect(cancelFinder, findsOneWidget);
      final cancelText = tester.widget<Text>(cancelFinder);
      expect(cancelText.style?.fontSize, 20);
      expect(cancelText.style?.fontWeight, FontWeight.w400);
      expect(cancelText.style?.fontFamily, 'Segoe UI');

      // Confirm button: size 20, w400
      final confirmFinder = find.text('Reset Node').last;
      final confirmText = tester.widget<Text>(confirmFinder);
      expect(confirmText.style?.fontSize, 20);
      expect(confirmText.style?.fontWeight, FontWeight.w400);
      expect(confirmText.style?.fontFamily, 'Segoe UI');

      // Flexible title wrapping (title row has Flexible)
      final flexibleFinder = find.ancestor(of: titleFinder, matching: find.byType(Flexible));
      expect(flexibleFinder, findsOneWidget);
    });

    testWidgets('Reference 3: Rename Board / Node TextInputDialog typography and layout', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppTextInputDialog(
              title: 'Rename Board / Node',
              labelText: 'Display name',
              initialText: 'Living Room Board',
              confirmLabel: 'Save',
              cancelLabel: 'Cancel',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Title: size 20, w400, Segoe UI
      final titleFinder = find.text('Rename Board / Node');
      expect(titleFinder, findsOneWidget);
      final titleText = tester.widget<Text>(titleFinder);
      expect(titleText.style?.fontSize, 20);
      expect(titleText.style?.fontWeight, FontWeight.w400);
      expect(titleText.style?.fontFamily, 'Segoe UI');

      // TextField: input text style 18, w400
      final textFieldFinder = find.byType(TextField);
      expect(textFieldFinder, findsOneWidget);
      final textField = tester.widget<TextField>(textFieldFinder);
      expect(textField.style?.fontSize, 18);
      expect(textField.style?.fontWeight, FontWeight.w400);
      expect(textField.style?.fontFamily, 'Segoe UI');

      // Label: size 21, w400
      expect(textField.decoration?.labelStyle?.fontSize, 21);
      expect(textField.decoration?.labelStyle?.fontWeight, FontWeight.w400);
      expect(textField.decoration?.labelStyle?.fontFamily, 'Segoe UI');
      expect(textField.decoration?.floatingLabelStyle?.fontSize, 21);

      // Cancel button: size 20, w400
      final cancelFinder = find.text('Cancel');
      final cancelText = tester.widget<Text>(cancelFinder);
      expect(cancelText.style?.fontSize, 20);
      expect(cancelText.style?.fontWeight, FontWeight.w400);

      // Save button: size 20, w400
      final saveFinder = find.text('Save');
      final saveText = tester.widget<Text>(saveFinder);
      expect(saveText.style?.fontSize, 20);
      expect(saveText.style?.fontWeight, FontWeight.w400);

      // Verify compact top/bottom padding and natural content height
      final cardRect = tester.getRect(find.descendant(of: find.byType(Dialog), matching: find.byType(Material)).first);
      final titleRect = tester.getRect(titleFinder);
      final saveRect = tester.getRect(find.widgetWithText(ElevatedButton, 'Save'));

      final spaceAboveTitle = titleRect.top - cardRect.top;
      final spaceBelowButtons = cardRect.bottom - saveRect.bottom;

      // Space above title is compact (20px), no excessive empty space
      expect(spaceAboveTitle, closeTo(20.0, 1.0));
      // Space below buttons is compact (18px), no excessive empty space
      expect(spaceBelowButtons, closeTo(18.0, 1.0));
      // Total dialog card height fits its content naturally (< 220px)
      expect(cardRect.height, lessThan(220.0));
    });

    testWidgets('Rename Board / Node on modern device with notch/insets preserves compact card interior', (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
            padding: EdgeInsets.only(top: 48, bottom: 34),
          ),
          child: MaterialApp(
            home: Scaffold(
              body: AppTextInputDialog(
                title: 'Rename Board / Node',
                labelText: 'Display name',
                initialText: 'Living Room Board',
                confirmLabel: 'Save',
                cancelLabel: 'Cancel',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final cardRect = tester.getRect(find.descendant(of: find.byType(Dialog), matching: find.byType(Material)).first);
      final titleRect = tester.getRect(find.text('Rename Board / Node'));
      final saveRect = tester.getRect(find.widgetWithText(ElevatedButton, 'Save'));

      final spaceAboveTitle = titleRect.top - cardRect.top;
      final spaceBelowButtons = cardRect.bottom - saveRect.bottom;

      // Card interior does not inject 48px notch or 34px nav bar padding
      expect(spaceAboveTitle, closeTo(20.0, 1.0));
      expect(spaceBelowButtons, closeTo(18.0, 1.0));
      expect(cardRect.height, lessThan(220.0));
    });
  });

  group('STEP 3: Responsiveness at Narrow Screen (320px) and Landscape', () {
    testWidgets('Narrow screen 320x640: Confirmation Dialog buttons stack vertically with primary on top', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppConfirmationDialog(
              title: 'Reset Node',
              message: 'Reset this board? It forgets the network keys and all configuration.',
              confirmLabel: 'Reset Node',
              cancelLabel: 'Cancel',
              isDangerous: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // No RenderFlex overflow
      expect(tester.takeException(), isNull);

      // On narrow screen (320px width), the buttons stack in a Column with Reset Node (primary) on top
      final confirmBox = tester.getRect(find.widgetWithText(ElevatedButton, 'Reset Node'));
      final cancelBox = tester.getRect(find.widgetWithText(TextButton, 'Cancel'));

      // Confirm button is vertically ABOVE cancel button (top of confirm < top of cancel)
      expect(confirmBox.top, lessThan(cancelBox.top));
    });

    testWidgets('Narrow screen 320x640: FeedbackModalCard buttons stack vertically with primary on top', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FeedbackModalCard(
              variant: FeedbackVariant.warning,
              heading: 'Warning',
              message: 'This operation cannot be undone. Do you wish to continue?',
              primaryButtonText: 'Continue',
              secondaryButtonText: 'Cancel',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      final primaryBox = tester.getRect(find.widgetWithText(ElevatedButton, 'Continue'));
      final secondaryBox = tester.getRect(find.widgetWithText(OutlinedButton, 'Cancel'));

      // Primary button is on top
      expect(primaryBox.top, lessThan(secondaryBox.top));
    });

    testWidgets('Landscape orientation 800x360: dialog is scrollable without overflow', (tester) async {
      tester.view.physicalSize = const Size(800, 360);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppConfirmationDialog(
              title: 'Reset Node',
              message: 'Reset this board? It forgets the network keys and all configuration. All mesh subscriptions and elements will be unlinked.',
              confirmLabel: 'Reset Node',
              cancelLabel: 'Cancel',
              isDangerous: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(SingleChildScrollView), findsOneWidget);
    });
  });

  group('STEP 4: Text Scaler Clamping to 1.2', () {
    testWidgets('Large text scale (1.5x) is capped at 1.2 within popups', (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: MaterialApp(
            home: Scaffold(
              body: AppConfirmationDialog(
                title: 'Reset Node',
                message: 'Reset this board? It forgets the network keys.',
                confirmLabel: 'Reset Node',
                cancelLabel: 'Cancel',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // No overflow
      expect(tester.takeException(), isNull);

      // Verify that inner MediaQuery textScaler is clamped to 1.2
      final dialogFinder = find.byType(Dialog);
      final innerMediaQuery = tester.widget<MediaQuery>(
        find.ancestor(of: dialogFinder, matching: find.byType(MediaQuery)).first,
      );
      expect(innerMediaQuery.data.textScaler.scale(10.0), closeTo(12.0, 0.001));
    });
  });

  group('STEP 5: Rename popup with keyboard viewInsets', () {
    testWidgets('AppTextInputDialog shifts above keyboard and buttons remain accessible', (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 640),
            viewInsets: EdgeInsets.only(bottom: 250),
          ),
          child: MaterialApp(
            home: Scaffold(
              body: AppTextInputDialog(
                title: 'Rename Board / Node',
                labelText: 'Display name',
                initialText: 'Living Room Board',
                confirmLabel: 'Save',
                cancelLabel: 'Cancel',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      // Verify save and cancel buttons are visible and tap-able
      final saveFinder = find.widgetWithText(ElevatedButton, 'Save');
      expect(saveFinder, findsOneWidget);
      final cancelFinder = find.widgetWithText(TextButton, 'Cancel');
      expect(cancelFinder, findsOneWidget);
    });
  });

  group('STEP 6: Dismissal and Callback Handlers', () {
    testWidgets('FeedbackModalCard primary button dismisses and triggers onDismiss', (tester) async {
      bool dismissed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () {
                FeedbackModalCard.show(
                  ctx,
                  variant: FeedbackVariant.success,
                  heading: 'Great!',
                  message: 'Scene updated successfully!',
                  onDismiss: () {
                    dismissed = true;
                  },
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Great!'), findsOneWidget);

      await tester.tap(find.text('Ok'));
      await tester.pumpAndSettle();

      expect(find.text('Great!'), findsNothing);
      expect(dismissed, isTrue);
    });

    testWidgets('AppConfirmationDialog returns true on Confirm and false on Cancel', (tester) async {
      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                result = await AppConfirmationDialog.show(
                  ctx,
                  title: 'Reset Node',
                  message: 'Are you sure?',
                  confirmLabel: 'Reset Node',
                  cancelLabel: 'Cancel',
                  isDangerous: true,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );

      // Open and cancel
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(result, isFalse);

      // Open and confirm
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Reset Node'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });

    testWidgets('AppTextInputDialog returns entered text on Save and null on Cancel', (tester) async {
      String? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                result = await AppTextInputDialog.show(
                  ctx,
                  title: 'Rename Board / Node',
                  labelText: 'Display name',
                  initialText: 'Old Name',
                  confirmLabel: 'Save',
                  cancelLabel: 'Cancel',
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );

      // Open and cancel
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(result, isNull);

      // Open, edit text and save
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'New Board Name');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();
      expect(result, 'New Board Name');
    });
  });
}
