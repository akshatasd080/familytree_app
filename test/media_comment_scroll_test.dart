import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('comment list stays scrollable when the keyboard is open',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: _CommentSheetHarness(),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Comment 1'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, -240));
    await tester.pumpAndSettle();

    expect(find.text('Comment 12'), findsOneWidget);
  });
}

class _CommentSheetHarness extends StatelessWidget {
  const _CommentSheetHarness();

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final screenH = MediaQuery.sizeOf(context).height;
    final available = (screenH - keyboard).clamp(180.0, screenH);
    final preferred = screenH * 0.85;
    final sheetHeight = preferred < available ? preferred : available;

    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: SizedBox(
          height: sheetHeight,
          child: Column(
            children: [
              const SizedBox(height: 88, width: double.infinity),
              const Text('Comments (12)'),
              Expanded(
                child: ListView(
                  primary: false,
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    for (var i = 1; i <= 12; i++)
                      SizedBox(
                        height: 48,
                        child: Text('Comment $i'),
                      ),
                  ],
                ),
              ),
              const TextField(
                decoration: InputDecoration(hintText: 'Write a comment…'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
