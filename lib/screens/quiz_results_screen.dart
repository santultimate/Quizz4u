import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/quiz_session.dart';
import '../services/ad_service.dart';
import '../services/leaderboard_service.dart';
import '../services/premium_service.dart';
import '../services/progress_service.dart';
import '../services/review_prompt_service.dart';
import '../services/translation_service.dart';
import '../theme/app_colors.dart';
import '../widgets/ad_banner_widget.dart';

/// Bilan d'une partie : score, série, erreurs corrigées et suite à donner.
class QuizResultsScreen extends StatefulWidget {
  final QuizSession session;
  final String category;

  /// Nom affiché de la partie (catégorie, défi ou révision).
  final String title;
  final int xpGained;

  /// Le mode révision n'entre pas au classement.
  final bool ranked;

  /// Relance le même type de partie.
  final WidgetBuilder replay;

  const QuizResultsScreen({
    super.key,
    required this.session,
    required this.category,
    required this.title,
    required this.xpGained,
    required this.replay,
    this.ranked = true,
  });

  /// Message adapté au résultat : on ne félicite pas un 2/10.
  static String titleKey(double accuracy) => accuracy >= 1
      ? 'result_perfect'
      : accuracy >= 0.8
          ? 'result_great'
          : accuracy >= 0.5
              ? 'result_good'
              : 'result_keep_going';

  @override
  State<QuizResultsScreen> createState() => _QuizResultsScreenState();
}

class _QuizResultsScreenState extends State<QuizResultsScreen> {
  final _name = TextEditingController();
  bool _saved = false;
  bool _saving = false;
  bool _bonusUsed = false;

  QuizSession get _s => widget.session;
  bool get _rankable => widget.ranked && _s.score > 0;
  String _t(String key, [Map<String, String> params = const {}]) =>
      TranslationService.translateWithParams(key, params);

  @override
  void initState() {
    super.initState();
    _restoreName();
    Future.delayed(const Duration(milliseconds: 1500), () async {
      if (mounted) await AdService.showEndGameInterstitial();
    });
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// Un joueur déjà connu n'a plus à retaper son nom : on enregistre.
  Future<void> _restoreName() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString('player_name') ?? '';
    if (!mounted || name.isEmpty) return;
    _name.text = name;
    if (_rankable) await _save();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (_saved || _saving) return;
    if (name.isEmpty) {
      _snack(_t('enter_name_to_save'));
      return;
    }
    setState(() => _saving = true);
    final ok = await LeaderboardService.saveRecord(
      playerName: name,
      score: _s.score,
      totalQuestions: _s.answered,
      category: widget.category,
      accuracy: _s.accuracy,
    );
    if (ok) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('player_name', name);
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _saved = ok;
    });
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _claimBonus() async {
    setState(() => _bonusUsed = true); // une seule fois par partie
    Future<void> grant(int xp) async {
      await ProgressService.addExperience(xp, reason: 'Bonus');
      if (mounted) _snack(_t('bonus_xp_earned', {'xp': '$xp'}));
    }

    if (await PremiumService.isPremiumUser()) {
      await grant(50);
    } else {
      await AdService.showRewardedAdForXPBonus(onRewarded: grant);
    }
  }

  void _goHome() {
    Navigator.of(context).pushNamedAndRemoveUntil('/home', (r) => false);
    ReviewPromptService.onQuizClosed(accuracy: _s.accuracy);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final card = dark ? AppColors.surfaceDark : Colors.white;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goHome();
      },
      child: Scaffold(
        backgroundColor: AppColors.primary,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _header(),
                    const SizedBox(height: 16),
                    _stats(),
                    const SizedBox(height: 16),
                    if (_rankable) _nameCard(card),
                    if (!_bonusUsed)
                      TextButton.icon(
                        onPressed: _claimBonus,
                        icon:
                            const Icon(Icons.play_circle, color: Colors.amber),
                        label: Text(
                          _t('watch_ad_for_xp'),
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                    const SizedBox(height: 8),
                    if (_s.mistakes.isNotEmpty) _mistakes(card),
                    const SizedBox(height: 8),
                    const AdBannerWidget(
                      placement: 'quiz_results',
                      height: 50,
                      margin: EdgeInsets.zero,
                    ),
                  ],
                ),
              ),
              _actions(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return Column(
      children: [
        if (_s.accuracy >= 0.8)
          Lottie.asset('assets/animations/congrats.json',
              height: 110, repeat: false)
        else
          const SizedBox(height: 12),
        Text(
          _t(QuizResultsScreen.titleKey(_s.accuracy)),
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 8),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: _s.score.toDouble()),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (context, value, _) => Text(
            '${value.round()}',
            style: const TextStyle(
              fontSize: 64,
              height: 1.1,
              fontWeight: FontWeight.w900,
              color: Colors.amber,
            ),
          ),
        ),
        Text(
          widget.title,
          style: const TextStyle(fontSize: 16, color: Colors.white70),
        ),
      ],
    );
  }

  Widget _stats() {
    Widget stat(String value, String label) => Expanded(
          child: Column(
            children: [
              Text(value,
                  style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: Colors.white)),
              Text(label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13, color: Colors.white70)),
            ],
          ),
        );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        stat('${_s.correct}/${_s.answered}', _t('correct_answers')),
        stat('${_s.bestStreak}', _t('best_streak')),
        stat('+${widget.xpGained}', 'XP'),
      ],
    );
  }

  Widget _nameCard(Color card) {
    if (_saved) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.check_circle, color: Colors.white, size: 20),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              _t('score_saved_for', {'name': _name.text.trim()}),
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ],
      );
    }
    return Material(
      color: card,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _name,
                maxLength: 20,
                textCapitalization: TextCapitalization.words,
                onSubmitted: (_) => _save(),
                decoration: InputDecoration(
                  hintText: _t('enter_your_name'),
                  border: InputBorder.none,
                  counterText: '',
                ),
              ),
            ),
            TextButton(
              onPressed: _saving ? null : _save,
              child: Text(_t('save')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _mistakes(Color card) {
    return Material(
      color: card,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              _t('your_mistakes'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          for (final m in _s.mistakes)
            ExpansionTile(
              shape: const Border(),
              title: Text(m.question.question,
                  style: const TextStyle(fontSize: 15)),
              subtitle: Text(
                '✓ ${m.question.correctAnswer}',
                style: const TextStyle(
                  fontSize: 15,
                  color: AppColors.success,
                  fontWeight: FontWeight.bold,
                ),
              ),
              expandedAlignment: AlignmentDirectional.centerStart,
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('✗ ${m.given ?? _t('time_up')}',
                    style: const TextStyle(color: AppColors.error)),
                if ((m.question.explanation ?? '').isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(m.question.explanation!),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _actions() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Row(
        children: [
          IconButton.filledTonal(
            onPressed: _goHome,
            tooltip: _t('back_to_menu'),
            icon: const Icon(Icons.home),
          ),
          const SizedBox(width: 8),
          IconButton.filledTonal(
            onPressed: () => LeaderboardService.shareScore(
              playerName: _name.text.trim(),
              score: _s.score,
              totalQuestions: _s.answered,
              category: widget.category,
              accuracy: _s.accuracy,
            ),
            tooltip: _t('share'),
            icon: const Icon(Icons.share),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton.icon(
              onPressed: () => Navigator.of(context)
                  .pushReplacement(MaterialPageRoute(builder: widget.replay)),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.secondary,
                foregroundColor: Colors.black,
                minimumSize: const Size.fromHeight(52),
              ),
              icon: const Icon(Icons.refresh),
              label: Text(_t('play_again'),
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
  }
}
