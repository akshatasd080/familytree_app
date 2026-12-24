import 'package:familytree_app/features/family/presentation/widgets/media_photo_carousel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('carousel shows every photo and moves to the next one',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 320,
            child: MediaPhotoCarousel(
              urls: [
                'https://example.com/a.jpg',
                'https://example.com/b.jpg',
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('1 / 2'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.chevron_right_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('2 / 2'), findsOneWidget);
  });
}
