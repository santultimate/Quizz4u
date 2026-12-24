import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizz4u/category_selection_screen.dart';
import 'package:quizz4u/services/ad_service.dart';
import 'package:quizz4u/widgets/ad_banner_widget.dart';

void main() {
  test('les tentatives de pub sont espacées puis arrêtées', () {
    expect(AdService.retryDelay(1), const Duration(minutes: 1));
    expect(AdService.retryDelay(2), const Duration(minutes: 2));
    expect(AdService.retryDelay(3), const Duration(minutes: 4));
    expect(AdService.retryDelay(4), isNull);
  });

  testWidgets('la bannière disparaît quand les pubs sont indisponibles',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: AdBannerWidget(placement: 'test')),
    ));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('quitter l\'écran avant le chargement ne plante pas',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: AdBannerWidget(placement: 'test')),
    ));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('les cartes reprennent leur place après l\'animation d\'entrée',
      (tester) async {
    final controller = AnimationController(
      vsync: tester,
      duration: const Duration(milliseconds: 800),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: FadeSlideTransition(
          controller: controller,
          offset: const Offset(0, 30),
          child: const Text('carte'),
        ),
      ),
    ));
    expect(tester.getTopLeft(find.text('carte')).dy, 30);

    controller.forward();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('carte')).dy, 0);
  });
}
