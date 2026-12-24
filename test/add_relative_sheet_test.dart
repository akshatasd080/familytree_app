import 'package:familytree_app/features/family/data/models/family_models.dart';
import 'package:familytree_app/features/family/presentation/widgets/add_relative_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const akshat = FamilyMember(id: 'm1', name: 'Akshat', gender: 'male');

  Future<void> openSheet(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 980);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () {
                showAddRelativeSheet(
                  context: context,
                  familyId: 'fam-1',
                  members: const [akshat],
                  relatedTo: akshat,
                  relationship: 'Brother',
                  gender: 'male',
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('calendar icon opens the date picker', (tester) async {
    await openSheet(tester);

    await tester.tap(find.byTooltip('Open calendar'));
    await tester.pumpAndSettle();

    expect(find.byType(DatePickerDialog), findsOneWidget);
  });

  testWidgets('give mobile login shows a mobile number input', (tester) async {
    await openSheet(tester);

    await tester.tap(find.byTooltip('Open calendar'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();

    final dateInput = find.descendant(
      of: find.byType(DatePickerDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(dateInput, '01/10/2018');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(find.text('Give mobile login'), findsOneWidget);
    expect(find.text('Mobile number'), findsOneWidget);
    expect(find.byType(TextField), findsWidgets);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('Mobile number'), findsNothing);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('Mobile number'), findsOneWidget);
    expect(find.text('+91'), findsOneWidget);
  });
}
