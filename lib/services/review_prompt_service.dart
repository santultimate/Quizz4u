import 'package:flutter/foundation.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ad_service.dart';

/// Invitation à noter l'app, après une bonne partie et rarement.
/// Le Play Store / App Store garde le dernier mot sur l'affichage.
class ReviewPromptService {
  static const _goodQuizzesKey = 'review_good_quizzes';
  static const _lastPromptKey = 'review_last_prompt_ms';

  @visibleForTesting
  static bool shouldAsk({
    required int goodQuizzes,
    required DateTime? lastPrompt,
    required DateTime now,
  }) =>
      goodQuizzes >= 3 &&
      (lastPrompt == null || now.difference(lastPrompt).inDays >= 90);

  /// À appeler au retour à l'accueil, une fois les résultats fermés.
  static Future<void> onQuizClosed({required double accuracy}) async {
    if (accuracy < 0.8) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final goodQuizzes = (prefs.getInt(_goodQuizzesKey) ?? 0) + 1;
      await prefs.setInt(_goodQuizzesKey, goodQuizzes);

      final lastMs = prefs.getInt(_lastPromptKey);
      final now = DateTime.now();
      final ask = shouldAsk(
        goodQuizzes: goodQuizzes,
        lastPrompt: lastMs == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(lastMs),
        now: now,
      );
      if (!ask) return;

      // Laisser l'accueil s'afficher, et ne jamais se superposer à une pub.
      await Future.delayed(const Duration(milliseconds: 1500));
      if (AdService.isFullScreenAdShowing.value) return;

      final review = InAppReview.instance;
      if (!await review.isAvailable()) return;
      await prefs.setInt(_lastPromptKey, now.millisecondsSinceEpoch);
      await review.requestReview();
    } catch (e) {
      print('[ReviewPromptService] ⚠️ $e');
    }
  }
}
