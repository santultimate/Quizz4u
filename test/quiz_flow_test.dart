import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizz4u/models/question_model.dart';
import 'package:quizz4u/models/quiz_session.dart';
import 'package:quizz4u/models/user_progress.dart';
import 'package:quizz4u/screens/quiz_results_screen.dart';
import 'package:quizz4u/services/ad_service.dart';
import 'package:quizz4u/services/badge_service.dart';
import 'package:quizz4u/services/daily_challenge_service.dart';
import 'package:quizz4u/services/multilingual_tts_service.dart';
import 'package:quizz4u/services/question_service_optimized.dart';
import 'package:quizz4u/widgets/quiz_answer_tile.dart';
import 'package:shared_preferences/shared_preferences.dart';

QuestionModel question() => QuestionModel(
      question: 'Capitale du Mali ?',
      answers: {
        'Bamako': true,
        'Dakar': false,
        'Niamey': false,
        'Accra': false
      },
      correctAnswer: 'Bamako',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('QuizSession', () {
    test('bonus de série à 3 puis 5, perdu après une erreur', () {
      final s = QuizSession();
      final gains = [
        for (int i = 0; i < 5; i++)
          s.answer(question(), 'Bamako', secondsLeft: 0)
      ];
      expect(gains, [10, 10, 15, 15, 20]);
      expect(s.answer(question(), 'Dakar', secondsLeft: 9), 0);
      expect(s.answer(question(), 'Bamako', secondsLeft: 9), 13);
      expect((s.correct, s.answered, s.bestStreak, s.streak), (6, 7, 5, 1));
    });

    test('temps écoulé : compté comme une erreur', () {
      final s = QuizSession()..answer(question(), null, secondsLeft: 0);
      expect(s.answered, 1);
      expect(s.mistakes.single.given, isNull);
    });

    test('50/50 : deux mauvaises réponses, une seule fois', () {
      final s = QuizSession();
      final out = s.useFiftyFifty(question(), Random(1));
      expect(out, hasLength(2));
      expect(out, isNot(contains('Bamako')));
      expect(s.useFiftyFifty(question(), Random(1)), isEmpty);
    });
  });

  test('série quotidienne en jours du calendrier', () {
    int next(DateTime? last, DateTime now) =>
        DailyChallengeService.nextStreak(current: 4, last: last, now: now);
    final monday = DateTime(2026, 3, 2, 20);
    expect(next(monday, DateTime(2026, 3, 3, 8)), 5);
    expect(next(monday, DateTime(2026, 3, 2, 23)), 4);
    expect(next(monday, DateTime(2026, 3, 4, 21)), 1);
    expect(next(null, monday), 1);
  });

  group('défi quotidien', () {
    Future<void> saved({required DateTime started}) async {
      SharedPreferences.setMockInitialValues({
        'daily_challenge_completed': true,
        'daily_challenge_start_time': started.toIso8601String(),
      });
    }

    test('terminé hier : de nouveau jouable aujourd’hui', () async {
      await saved(started: DateTime.now().subtract(const Duration(days: 1)));
      expect(await DailyChallengeService.isChallengeAvailableToday(), isTrue);
    });

    test('terminé aujourd’hui : indisponible jusqu’à demain', () async {
      await saved(started: DateTime.now());
      expect(await DailyChallengeService.isChallengeAvailableToday(), isFalse);
    });

    test('5 questions, tirées dans toutes les catégories annoncées', () async {
      await QuestionServiceOptimized.loadEssentialQuestions();
      final challenge = await DailyChallengeService.getCurrentChallenge();
      final q = await DailyChallengeService.getCurrentChallengeQuestions();
      expect(q, hasLength(5));
      expect(q.values.toSet(), challenge.categories.toSet());
    });
  });

  test('badges : seulement quand la condition est remplie', () {
    const cat = 'Sciences';
    final p = UserProgress();
    List<String> answer(bool ok, {int? seconds}) {
      p.addAnswer(ok, 0);
      p.addCategoryStats(cat, ok);
      p.updateCounters(ok, cat, 'easy');
      return BadgeService.checkAllBadges(p, cat, 'easy',
          responseSeconds: seconds);
    }

    for (int i = 0; i < 9; i++) {
      expect(answer(true, seconds: 8), isEmpty);
    }
    expect(answer(false), isNot(contains('speed_demon')));
    expect(answer(true, seconds: 3), contains('speed_demon'));
    for (int i = 0; i < 8; i++) {
      answer(true);
    }
    expect(p.badges, isNot(contains('${cat}_perfect_10')));
    expect(answer(true), contains('${cat}_perfect_10'));
    expect(BadgeService.getBadgeInfo('${cat}_perfect_10'), isNotNull);
    // Les compteurs survivent à la sauvegarde.
    expect(UserProgress.fromMap(p.toMap()).counters['streak'], 10);
  });

  group('synthèse vocale', () {
    const channel = MethodChannel('flutter_tts');
    final calls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    setUp(() {
      calls.clear();
      AdService.isFullScreenAdShowing.value = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return 1;
      });
    });
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('muette pendant une pub plein écran', () async {
      AdService.isFullScreenAdShowing.value = true;
      await MultilingualTTSService.speakQuestion('Question ?');
      expect(calls, isEmpty);
      AdService.isFullScreenAdShowing.value = false;
    });

    test('un arrêt annule la lecture en préparation', () async {
      final speaking = MultilingualTTSService.speakQuestion('Question ?');
      await MultilingualTTSService.stop();
      await speaking;
      expect(calls, isNot(contains('speak')));
    });

    test('lit la question sinon', () async {
      await MultilingualTTSService.speakQuestion('Question ?');
      expect(calls.last, 'speak');
    });

    test('abréviations développées, mots intacts', () {
      expect(MultilingualTTSService.cleanText('Le Dr House, Drapeau', 'fr'),
          'Le Docteur House, Drapeau');
    });
  });

  test('deux parties de suite ne répètent aucune question', () async {
    const category = 'Culture générale';
    await QuestionServiceOptimized.loadEssentialQuestions();
    await QuestionServiceOptimized.ensureCategoryReady(category);
    List<String> draw() =>
        QuestionServiceOptimized.getRandomQuestionsForCategory(category, 10,
                preferredDifficulty: 'hard')
            .map((q) => q.id)
            .toList();
    final first = draw();
    final second = draw();
    expect(first, hasLength(10));
    expect(first.toSet().intersection(second.toSet()), isEmpty);
  });

  test('chaque texte existe dans les 6 langues', () {
    Map<String, dynamic> load(String l) =>
        jsonDecode(File('assets/translations/$l.json').readAsStringSync());
    final used = <String>{
      for (final path in [
        'lib/quiz_screen.dart',
        'lib/screens/quiz_results_screen.dart',
      ])
        for (final m in RegExp(r"_t\(\s*'([a-z_]+)'")
            .allMatches(File(path).readAsStringSync()))
          m[1]!,
      'result_perfect',
      'result_great',
      'result_good',
      'result_keep_going',
      'share_score_text',
    };
    for (final l in ['fr', 'en', 'es', 'ar', 'hi', 'zh']) {
      expect(used.difference(load(l).keys.toSet()), isEmpty, reason: l);
    }
  });

  test('le titre suit le résultat', () {
    expect(QuizResultsScreen.titleKey(1), 'result_perfect');
    expect(QuizResultsScreen.titleKey(0.8), 'result_great');
    expect(QuizResultsScreen.titleKey(0.5), 'result_good');
    expect(QuizResultsScreen.titleKey(0.2), 'result_keep_going');
  });

  testWidgets('réponse longue sur petit écran : pas de débordement',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Widget tile(AnswerState s, String text) =>
        QuizAnswerTile(letter: 'A', text: text, state: s, onTap: () {});
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListView(children: [
          tile(AnswerState.correct, 'Une réponse vraiment très longue ' * 4),
          tile(AnswerState.wrong, 'Dakar'),
        ]),
      ),
    ));
    expect(tester.takeException(), isNull);
    // La coche va à la bonne réponse, la croix à la mauvaise.
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.byIcon(Icons.cancel), findsOneWidget);
  });
}
