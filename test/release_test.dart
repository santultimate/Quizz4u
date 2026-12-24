import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:quizz4u/config/app_version.dart';
import 'package:quizz4u/services/consent_service.dart';
import 'package:quizz4u/services/question_service_optimized.dart';
import 'package:quizz4u/services/review_prompt_service.dart';

List<Map<String, dynamic>> _questions(String path) {
  final found = <Map<String, dynamic>>[];
  void walk(dynamic node) {
    if (node is List) {
      for (final e in node) {
        walk(e);
      }
    } else if (node is Map<String, dynamic>) {
      node.containsKey('question') ? found.add(node) : node.values.forEach(walk);
    }
  }

  walk(json.decode(File(path).readAsStringSync()));
  return found;
}

/// Position de la bonne réponse, après contrôle des quatre choix.
int _checkedAnswer(Map<String, dynamic> q, String where) {
  expect((q['question'] as String).trim(), isNotEmpty, reason: where);
  expect((q['explanation'] as String).trim(), isNotEmpty, reason: where);
  final answers = q['answers'] as Map<String, dynamic>?;
  final options =
      answers?.keys.toList() ?? List<String>.from(q['options'] as List);
  expect(options.toSet(), hasLength(4), reason: '$where: 4 choix distincts');
  if (answers == null) {
    expect(options, contains(q['correctAnswer']), reason: where);
    return options.indexOf(q['correctAnswer'] as String);
  }
  expect(answers.values.where((v) => v == true), hasLength(1), reason: where);
  return options.indexWhere((o) => answers[o] == true);
}

void main() {
  for (final entry in QuestionServiceOptimized.categoryFiles.entries) {
    test('questions valides dans les 6 langues : ${entry.key}', () {
      final fr = _questions(entry.value);
      final positions = [
        for (final q in fr) _checkedAnswer(q, '${q['id']} (fr)')
      ];
      expect(fr, isNotEmpty);
      expect(fr.map((q) => q['id']).toSet(), hasLength(fr.length));

      for (final lang in ['en', 'es', 'ar', 'hi', 'zh']) {
        final tr =
            _questions(entry.value.replaceFirst('.json', '_$lang.json'));
        expect(tr.map((q) => q['id']), fr.map((q) => q['id']), reason: lang);
        for (var i = 0; i < tr.length; i++) {
          final where = '${tr[i]['id']} ($lang)';
          expect(_checkedAnswer(tr[i], where), positions[i], reason: where);
        }
      }
    });
  }

  test('la version affichée suit pubspec.yaml', () {
    expect(File('pubspec.yaml').readAsStringSync(),
        contains('version: $appVersion+'));
  });

  test('seul un consentement requis et refusé bloque les pubs', () {
    bool allowed(bool can, ConsentStatus s) =>
        ConsentService.adsAllowed(canRequestAds: can, status: s);
    expect(allowed(false, ConsentStatus.required), isFalse);
    expect(allowed(false, ConsentStatus.unknown), isTrue);
    expect(allowed(true, ConsentStatus.obtained), isTrue);
    expect(allowed(true, ConsentStatus.notRequired), isTrue);
  });

  test("l'invitation à noter reste rare", () {
    final now = DateTime(2026, 12, 20);
    bool ask(int quizzes, DateTime? last) => ReviewPromptService.shouldAsk(
        goodQuizzes: quizzes, lastPrompt: last, now: now);
    expect(ask(2, null), isFalse);
    expect(ask(3, null), isTrue);
    expect(ask(9, now.subtract(const Duration(days: 30))), isFalse);
    expect(ask(9, now.subtract(const Duration(days: 90))), isTrue);
  });
}
