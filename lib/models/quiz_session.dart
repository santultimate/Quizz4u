import 'dart:math';

import 'question_model.dart';

/// Une réponse ratée, pour le récapitulatif de fin de partie.
class QuizMistake {
  final QuestionModel question;

  /// Réponse choisie ; null si le temps est écoulé.
  final String? given;

  const QuizMistake(this.question, this.given);
}

/// Règles d'une partie : points, séries et jokers. Aucune interface ici.
class QuizSession {
  static const int basePoints = 10;
  static const int extraSeconds = 15;

  int score = 0;
  int correct = 0;
  int answered = 0;
  int streak = 0;
  int bestStreak = 0;
  final List<QuizMistake> mistakes = [];

  bool fiftyFiftyAvailable = true;
  bool extraTimeAvailable = true;

  double get accuracy => answered == 0 ? 0 : correct / answered;

  /// Bonus de série : +5 dès 3 bonnes réponses de suite, +10 dès 5.
  static int streakBonus(int streak) => streak >= 5
      ? 10
      : streak >= 3
          ? 5
          : 0;

  /// Enregistre une réponse et retourne les points gagnés.
  int answer(QuestionModel question, String? given,
      {required int secondsLeft}) {
    answered++;
    if (given == null || question.answers[given] != true) {
      streak = 0;
      mistakes.add(QuizMistake(question, given));
      return 0;
    }
    correct++;
    streak++;
    bestStreak = max(bestStreak, streak);
    final points = basePoints + (secondsLeft / 3).round() + streakBonus(streak);
    score += points;
    return points;
  }

  /// Joker 50/50 : deux mauvaises réponses à masquer.
  Set<String> useFiftyFifty(QuestionModel question, Random random) {
    if (!fiftyFiftyAvailable) return {};
    fiftyFiftyAvailable = false;
    final wrong = [
      for (final e in question.answers.entries)
        if (!e.value) e.key,
    ]..shuffle(random);
    return wrong.take(2).toSet();
  }

  bool useExtraTime() {
    if (!extraTimeAvailable) return false;
    extraTimeAvailable = false;
    return true;
  }

  /// Bonus d'XP de fin de partie : précision d'au moins 80 %.
  int get accuracyBonusXp =>
      accuracy >= 0.8 ? ((accuracy * 100 - 80).round() * 2) + 10 : 0;
}
