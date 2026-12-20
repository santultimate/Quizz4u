import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
}
