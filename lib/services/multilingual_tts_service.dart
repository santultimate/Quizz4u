import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../utils/logger.dart';
import 'ad_service.dart';
import 'localization_service.dart';

/// Lecture des questions à voix haute, dans la langue de l'application.
///
/// Le moteur vocal est un autre processus, parfois lent sur les petits
/// téléphones : on ne le sollicite que si le joueur peut entendre la question
/// (application au premier plan, aucune pub plein écran).
class MultilingualTTSService {
  static const Map<String, ({String locale, double rate, double pitch})>
      _voices = {
    'fr': (locale: 'fr-FR', rate: 0.6, pitch: 1.0),
    'en': (locale: 'en-US', rate: 0.65, pitch: 1.0),
    'ar': (locale: 'ar-SA', rate: 0.55, pitch: 1.0),
    'zh': (locale: 'zh-CN', rate: 0.6, pitch: 1.1),
    'hi': (locale: 'hi-IN', rate: 0.6, pitch: 1.0),
    'es': (locale: 'es-ES', rate: 0.65, pitch: 1.0),
  };

  static FlutterTts? _tts;
  static String? _configuredLanguage;

  /// Numéro de la dernière demande : une lecture dépassée est abandonnée.
  static int _request = 0;

  static bool get _audible {
    final state = WidgetsBinding.instance.lifecycleState;
    return (state == null || state == AppLifecycleState.resumed) &&
        !AdService.isFullScreenAdShowing.value;
  }

  static Future<void> speakQuestion(String question) async {
    final request = ++_request;
    bool cancelled() => request != _request || !_audible;
    try {
      final language = await LocalizationService.getCurrentLanguage();
      if (cancelled()) return;
      final tts = _tts ??= FlutterTts();
      if (language != _configuredLanguage) {
        await _configure(tts, language);
        if (cancelled()) return;
      }
      await tts.speak(cleanText(question, language));
    } catch (e) {
      Logger.debug('TTS', '❌ Lecture: $e');
    }
  }

  static Future<void> stop() async {
    _request++;
    try {
      await _tts?.stop();
    } catch (e) {
      Logger.debug('TTS', '❌ Arrêt: $e');
    }
  }

  static Future<void> _configure(FlutterTts tts, String language) async {
    if (Platform.isIOS) {
      await tts.setSharedInstance(true);
      await tts.setIosAudioCategory(
        IosTextToSpeechAudioCategory.ambient,
        [
          IosTextToSpeechAudioCategoryOptions.allowBluetooth,
          IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
          IosTextToSpeechAudioCategoryOptions.mixWithOthers,
        ],
        IosTextToSpeechAudioMode.voicePrompt,
      );
    }
    final voice = _voices[language] ?? _voices['fr']!;
    await tts.setLanguage(voice.locale);
    await tts.setSpeechRate(voice.rate);
    await tts.setPitch(voice.pitch);
    await tts.setVolume(1.0);
    _configuredLanguage = language;
  }

  /// Développe les abréviations, sans toucher au milieu des mots
  /// (« Dr » ne doit pas transformer « Drapeau »).
  @visibleForTesting
  static String cleanText(String text, String language) {
    var cleaned = text
        .replaceAll(RegExp(r'[*_~`]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final abbreviations = switch (language) {
      'fr' => {
          r'\bM\. ': 'Monsieur ',
          r'\bMme\b': 'Madame',
          r'\bDr\b\.?': 'Docteur',
          r'\betc\.': 'et cetera',
        },
      'en' => {
          r'\bMr\.': 'Mister',
          r'\bMrs\.': 'Misses',
          r'\bDr\.': 'Doctor',
        },
      _ => const <String, String>{},
    };
    abbreviations.forEach((pattern, full) {
      cleaned = cleaned.replaceAll(RegExp(pattern), full);
    });
    return cleaned;
  }
}
