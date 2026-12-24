import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import 'models/daily_challenge.dart';
import 'models/question_model.dart';
import 'models/quiz_session.dart';
import 'screens/quiz_results_screen.dart';
import 'services/ad_service.dart';
import 'services/daily_challenge_service.dart';
import 'services/multilingual_tts_service.dart';
import 'services/progress_service.dart';
import 'services/question_service_optimized.dart';
import 'services/question_translation_service.dart';
import 'services/review_service.dart';
import 'services/settings_service.dart';
import 'services/smart_ad_strategy.dart';
import 'services/translation_service.dart';
import 'services/unified_audio_service_optimized.dart';
import 'theme/app_colors.dart';
import 'utils/logger.dart';
import 'widgets/quiz_answer_tile.dart';
import 'widgets/quiz_explanation_sheet.dart';
import 'widgets/quiz_pause_dialog.dart';

/// Une partie de quiz : par catégorie, défi du jour ou révision des erreurs.
class QuizScreen extends StatefulWidget {
  final String category;
  final bool isDailyChallenge;
  final DailyChallenge? challenge;
  final bool isReviewMode;

  const QuizScreen({
    super.key,
    required this.category,
    this.isDailyChallenge = false,
    this.challenge,
    this.isReviewMode = false,
  });

  /// La même partie avec de nouvelles questions.
  QuizScreen again() => QuizScreen(
        category: category,
        isDailyChallenge: isDailyChallenge,
        challenge: challenge,
        isReviewMode: isReviewMode,
      );

  @override
  State<QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends State<QuizScreen> with WidgetsBindingObserver {
  static const int _questionsPerQuiz = 10;

  final Random _random = Random();
  final QuizSession _session = QuizSession();

  List<QuestionModel> _questions = [];
  Map<String, String> _questionCategories = {};
  List<String> _options = [];
  int _index = 0;
  bool _loading = true;

  Timer? _timer;
  int _duration = SettingsService.defaultTimerDuration;
  int _secondsLeft = SettingsService.defaultTimerDuration;

  bool _paused = false;
  bool _inBackground = false;
  bool _answered = false;
  String? _given;
  Set<String> _eliminated = {};
  int _lastPoints = 0;

  /// Secondes passées sur la question, pauses et bonus de temps exclus.
  int _responseSeconds = 0;
  int _startXp = 0;

  bool _soundEnabled = true;
  bool _ttsEnabled = false;

  QuestionModel get _question => _questions[_index];
  String _t(String key, [Map<String, String> params = const {}]) =>
      TranslationService.translateWithParams(key, params);

  String get _title => widget.isReviewMode
      ? _t('review_mode')
      : widget.isDailyChallenge
          ? _t('daily_challenge')
          : QuestionTranslationService.translateCategory(widget.category);

  /// Catégorie d'origine : révision et défi mélangent les catégories.
  String get _category => _questionCategories[_question.id] ?? widget.category;

  // ==================== CYCLE DE VIE ====================

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AdService.preloadFullScreenAds();
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _inBackground = state != AppLifecycleState.resumed;
    if (_inBackground) MultilingualTTSService.stop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    // Arrêt de la lecture seulement : le réglage du joueur ne change pas.
    UnifiedAudioServiceOptimized.instance.stopBackgroundMusic();
    MultilingualTTSService.stop();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _duration = await SettingsService.getTimerDuration();
      _soundEnabled = await SettingsService.isSoundEnabled();
      _ttsEnabled = await SettingsService.isTtsEnabled();
      await QuestionServiceOptimized.loadEssentialQuestions();
      await ProgressService.loadProgress();
      _startXp = ProgressService.currentProgress.experiencePoints;
      _questions = await _pickQuestions();
    } catch (e) {
      Logger.debug('QuizScreen', '❌ Chargement: $e');
    }
    if (!mounted) return;
    setState(() => _loading = false);
    if (_questions.isEmpty) return;
    _startQuestion();
    _startMusic();
  }

  Future<List<QuestionModel>> _pickQuestions() async {
    if (widget.isReviewMode) {
      _questionCategories = {
        for (final e in await ReviewService.getWrongEntries())
          '${e['id']}': '${e['category']}',
      };
      return ReviewService.loadReviewQuestions(count: _questionsPerQuiz);
    }
    if (widget.isDailyChallenge) {
      final questions =
          await DailyChallengeService.getCurrentChallengeQuestions();
      _questionCategories = {
        for (final e in questions.entries) e.key.id: e.value,
      };
      return questions.keys.toList();
    }
    await QuestionServiceOptimized.ensureCategoryReady(widget.category);
    return QuestionServiceOptimized.getRandomQuestionsForCategory(
      widget.category,
      _questionsPerQuiz,
      preferredDifficulty: await SettingsService.getDifficultyLevel(),
    );
  }

  Future<void> _startMusic() async {
    try {
      if (!await SettingsService.isBackgroundMusicEnabled()) return;
      final audio = UnifiedAudioServiceOptimized.instance;
      await audio.setBackgroundVolume(SettingsService.defaultBackgroundVolume);
      if (mounted) await audio.playBackgroundMusic();
    } catch (e) {
      Logger.debug('QuizScreen', '❌ Musique: $e');
    }
  }

  // ==================== DÉROULEMENT ====================

  void _startQuestion() {
    setState(() {
      _options = _question.answers.keys.toList()..shuffle(_random);
      _secondsLeft = _duration;
      _answered = false;
      _given = null;
      _eliminated = {};
      _lastPoints = 0;
      _responseSeconds = 0;
    });
    if (_ttsEnabled) _speak();
    _runTimer();
  }

  void _runTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      // Le chrono attend pendant une pub ou hors de l'application.
      if (_inBackground ||
          _paused ||
          _answered ||
          AdService.isFullScreenAdShowing.value) {
        return;
      }
      _responseSeconds++;
      if (_secondsLeft <= 1) {
        setState(() => _secondsLeft = 0);
        _answer(null);
      } else {
        setState(() => _secondsLeft--);
      }
    });
  }

  /// [given] vaut null quand le temps est écoulé.
  Future<void> _answer(String? given) async {
    if (_answered || _paused) return;
    _timer?.cancel();
    MultilingualTTSService.stop();

    final question = _question;
    final category = _category;
    final points = _session.answer(question, given, secondsLeft: _secondsLeft);
    final isCorrect = points > 0;
    setState(() {
      _answered = true;
      _given = given;
      _lastPoints = points;
    });
    SmartAdStrategy.incrementQuestionCount();
    final recorded = _record(question, category, isCorrect, points);
    _playSound(isCorrect);

    // Laisser voir la bonne réponse avant d'ouvrir l'explication.
    await Future.delayed(const Duration(milliseconds: 900));
    if (!mounted) return;
    await QuizExplanationSheet.show(
      context: context,
      isCorrect: isCorrect,
      timedOut: given == null,
      correctAnswer: question.correctAnswer,
      explanation: question.explanation,
    );
    await recorded;
    if (!mounted) return;

    if (_index < _questions.length - 1) {
      _index++;
      _startQuestion();
    } else {
      await _finish();
    }
  }

  Future<void> _record(QuestionModel question, String category, bool isCorrect,
      int points) async {
    try {
      await ProgressService.addAnswer(isCorrect, points, category,
          difficulty:
              QuestionServiceOptimized.normalizeDifficulty(question.difficulty),
          responseSeconds: _responseSeconds);
      if (!isCorrect) {
        await ReviewService.recordWrong(
          questionId: question.id,
          category: category,
          questionPreview: question.question,
        );
      } else if (widget.isReviewMode) {
        await ReviewService.removeResolved(question.id, category);
      }
      if (widget.isDailyChallenge && isCorrect) {
        await DailyChallengeService.updateProgress(1);
      }
    } catch (e) {
      Logger.debug('QuizScreen', '❌ Progression: $e');
    }
  }

  Future<void> _playSound(bool isCorrect) async {
    if (!_soundEnabled) return;
    try {
      final audio = UnifiedAudioServiceOptimized.instance;
      isCorrect ? await audio.playGoodSound() : await audio.playBadSound();
    } catch (e) {
      Logger.debug('QuizScreen', '❌ Son: $e');
    }
  }

  /// Chaque réponse a déjà été comptée par [_record] : ici, seulement l'XP
  /// de fin de partie.
  Future<void> _finish() async {
    final xp = _session.score + _session.accuracyBonusXp;
    try {
      await ProgressService.addExperience(xp, reason: 'Quiz');
    } catch (e) {
      Logger.debug('QuizScreen', '❌ XP: $e');
    }
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => QuizResultsScreen(
        session: _session,
        category: widget.category,
        title: _title,
        // Tout l'XP de la partie : réponses, score et bonus.
        xpGained: ProgressService.currentProgress.experiencePoints - _startXp,
        ranked: !widget.isReviewMode,
        replay: (_) => widget.again(),
      ),
    ));
  }

  // ==================== ACTIONS ====================

  void _pause() {
    if (_paused || _answered || _questions.isEmpty) return;
    setState(() => _paused = true);
    MultilingualTTSService.stop();
    QuizPauseDialog.show(
      context: context,
      onContinue: () {
        if (mounted) setState(() => _paused = false);
      },
      onRestart: _restart,
      onQuit: _goHome,
    );
  }

  void _restart() => Navigator.of(context)
      .pushReplacement(MaterialPageRoute(builder: (_) => widget.again()));

  // /home = HomeScreen (ne pas repasser par LoadingScreen '/')
  void _goHome() =>
      Navigator.of(context).pushNamedAndRemoveUntil('/home', (r) => false);

  void _fiftyFifty() {
    if (_answered || _paused) return;
    setState(() => _eliminated = _session.useFiftyFifty(_question, _random));
  }

  void _extraTime() {
    if (_answered || _paused || !_session.useExtraTime()) return;
    setState(() => _secondsLeft += QuizSession.extraSeconds);
  }

  Future<void> _speak() async {
    try {
      await MultilingualTTSService.speakQuestion(_question.question);
    } catch (e) {
      Logger.debug('QuizScreen', '❌ Lecture: $e');
    }
  }

  void _showHelp() {
    setState(() => _paused = true);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_t('how_to_play')),
        content: Text('${_t('how_to_play_body')}\n${_t('how_to_play_bonus')}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(_t('ok')),
          ),
        ],
      ),
    ).then((_) {
      if (mounted) setState(() => _paused = false);
    });
  }

  // ==================== INTERFACE ====================

  @override
  Widget build(BuildContext context) {
    final playing = !_loading && _questions.isNotEmpty;
    return PopScope(
      // En pleine partie, « retour » met en pause au lieu de tout perdre.
      canPop: !playing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _pause();
      },
      child: Scaffold(
        backgroundColor: AppColors.primary,
        appBar: AppBar(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          elevation: 0,
          leading: IconButton(
            icon: Icon(playing ? Icons.pause : Icons.home),
            tooltip: _t(playing ? 'game_paused' : 'home'),
            onPressed: playing ? _pause : _goHome,
          ),
          title: Text(_title),
          actions: [
            if (playing)
              IconButton(
                icon: const Icon(Icons.help_outline),
                tooltip: _t('how_to_play'),
                onPressed: _answered ? null : _showHelp,
              ),
          ],
        ),
        body: SafeArea(
          child: _loading
              ? _message(const CircularProgressIndicator(color: Colors.white),
                  _t('loading_questions'))
              : _questions.isEmpty
                  ? _message(
                      const Icon(Icons.inbox, color: Colors.white, size: 56),
                      _t(widget.isReviewMode
                          ? 'no_review_questions'
                          : 'no_questions'),
                      action: _goHome)
                  : _quiz(),
        ),
      ),
    );
  }

  Widget _message(Widget top, String text, {VoidCallback? action}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            top,
            const SizedBox(height: 20),
            Text(text,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 18)),
            if (action != null) ...[
              const SizedBox(height: 20),
              FilledButton.tonal(
                  onPressed: action, child: Text(_t('back_to_menu'))),
            ],
          ],
        ),
      ),
    );
  }

  Widget _quiz() {
    return Column(
      children: [
        _statusBar(),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: Column(
                key: ValueKey(_index),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _questionText(),
                  const SizedBox(height: 20),
                  for (int i = 0; i < _options.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: QuizAnswerTile(
                        letter: 'ABCDEF'[i],
                        text: _options[i],
                        state: _stateOf(_options[i]),
                        onTap: () => _answer(_options[i]),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        _jokers(),
      ],
    );
  }

  AnswerState _stateOf(String option) {
    if (_answered) {
      if (_question.answers[option] == true) return AnswerState.correct;
      return option == _given ? AnswerState.wrong : AnswerState.dimmed;
    }
    return _eliminated.contains(option)
        ? AnswerState.eliminated
        : AnswerState.idle;
  }

  Widget _statusBar() {
    final ratio = (_secondsLeft / _duration).clamp(0.0, 1.0);
    final color = ratio > 0.66
        ? Colors.lightGreenAccent
        : ratio > 0.33
            ? Colors.amber
            : const Color(0xFFFF8A80);
    const style = TextStyle(
        color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          Row(
            children: [
              Text('${_index + 1}/${_questions.length}', style: style),
              const Spacer(),
              if (_session.streak >= 2)
                Text('🔥 ${_session.streak}', style: style),
              const Spacer(),
              const Icon(Icons.star, color: Colors.amber, size: 20),
              const SizedBox(width: 4),
              Text('${_session.score}', style: style),
              if (_answered && _lastPoints > 0)
                Text('  +$_lastPoints',
                    style: style.copyWith(color: Colors.lightGreenAccent)),
            ],
          ),
          const SizedBox(height: 8),
          Semantics(
            label: _t('time_remaining_seconds', {'seconds': '$_secondsLeft'}),
            excludeSemantics: true,
            child: Row(
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: ratio),
                      duration: const Duration(milliseconds: 900),
                      builder: (_, value, __) => LinearProgressIndicator(
                        value: value,
                        minHeight: 10,
                        color: color,
                        backgroundColor: Colors.white24,
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 48,
                  child: Text('$_secondsLeft s',
                      textAlign: TextAlign.end,
                      style: style.copyWith(color: color)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _questionText() {
    return Column(
      children: [
        Text(
          // Espace insécable : le « ? » ne passe pas seul à la ligne.
          _question.question.replaceAll(RegExp(r' (?=[?!:»])'), '\u00A0'),
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 22,
            height: 1.3,
            color: Colors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (_ttsEnabled)
          IconButton(
            onPressed: _speak,
            tooltip: _t('text_to_speech'),
            icon: const Icon(Icons.volume_up, color: Colors.white, size: 28),
          ),
      ],
    );
  }

  Widget _jokers() {
    Widget joker(IconData icon, String label, bool available, VoidCallback f) =>
        Expanded(
          child: OutlinedButton.icon(
            onPressed: available && !_answered ? f : null,
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              disabledForegroundColor: Colors.white38,
              side: BorderSide(
                  color: available && !_answered
                      ? Colors.white70
                      : Colors.white24),
              minimumSize: const Size.fromHeight(48),
            ),
            icon: Icon(icon, size: 20),
            label: Text(label),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Row(
        children: [
          joker(Icons.filter_2, '50/50', _session.fiftyFiftyAvailable,
              _fiftyFifty),
          const SizedBox(width: 12),
          joker(
              Icons.more_time,
              '+${_t('time_seconds', {
                    'seconds': '${QuizSession.extraSeconds}'
                  })}',
              _session.extraTimeAvailable,
              _extraTime),
        ],
      ),
    );
  }
}
