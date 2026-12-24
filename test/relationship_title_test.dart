import 'package:familytree_app/core/widgets/ft_branded_page.dart';
import 'package:familytree_app/features/settings/presentation/providers/theme_settings_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('Relationship Finder title is fully visible on a phone width',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => ThemeSettingsProvider(),
        child: MaterialApp(
          home: Scaffold(
            drawer: const Drawer(),
            body: FtBrandedPage(
              title: 'Relationship Finder',
              subtitle:
                  'See how any two people in your family are related, in English and Hindi.',
              titleSize: 20,
              actions: [
                IconButton(
                  onPressed: () {},
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
              body: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final title = tester.widget<Text>(find.text('Relationship Finder'));
    expect(title.maxLines, 2);
    expect(title.overflow, isNot(TextOverflow.ellipsis));

    final titleBox = tester.renderObject<RenderBox>(
      find.text('Relationship Finder'),
    );
    expect(titleBox.size.width, greaterThan(0));
    expect(find.text('Relationship Finder'), findsOneWidget);
  });
}
