import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'unified_audio_service_optimized.dart'; // ⚡ OPTIMISÉ
import '../config/admob_config.dart';
import 'ad_policy.dart';
import 'smart_ad_strategy.dart';

class AdService {
  // IDs AdMob pour Quizz4U - PRODUCTION
  // Application ID: ca-app-pub-7487587531173203~1375704927
  // ✅ Tous les IDs sont en mode production

  static String get bannerAdUnitId {
    return AdMobConfig.getBannerAdUnitId();
  }

  static String get interstitialAdUnitId {
    return AdMobConfig.getInterstitialAdUnitId();
  }

  static String get rewardedAdUnitId {
    return AdMobConfig.getRewardedAdUnitId();
  }

  // Initialiser AdMob
  static Future<void> initialize() async {
    try {
      // Vérifier si on est sur une plateforme mobile
      if (!Platform.isAndroid && !Platform.isIOS) {
        print(
            '[AdService] ⚠️ Plateforme non supportée pour AdMob (Web/Desktop)');
        return;
      }

      await MobileAds.instance.initialize();

      // Configuration production - pas de mode test
      MobileAds.instance.updateRequestConfiguration(
        RequestConfiguration(
          // Mode production - pas de testDeviceIds
          testDeviceIds: [], // Aucun appareil de test
        ),
      );

      print('[AdService] ✅ AdMob initialisé avec succès');
      print(
          '[AdService] 📊 Mode: ${AdMobConfig.isTestMode ? "TEST" : "PRODUCTION"}');
      print('[AdService] 📊 Banner ID: $bannerAdUnitId');
      print('[AdService] 📊 Interstitial ID: $interstitialAdUnitId');
      print('[AdService] 📊 Rewarded ID: $rewardedAdUnitId');

      // Charger toutes les publicités au démarrage
      await loadInterstitialAd();
      await loadRewardedAd();
    } catch (e) {
      print('[AdService] ❌ Erreur initialisation AdMob: $e');
    }
  }

  // Créer une bannière (chargée une seule fois)
  static Future<BannerAd?> createBannerAd() async {
    try {
      if (!await AdPolicy.canShow(AdFormat.banner)) {
        return null;
      }

      print('[AdService] 🔄 Création bannière publicitaire...');

      final ad = BannerAd(
        adUnitId: bannerAdUnitId,
        size: AdSize.banner,
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (ad) {
            print('[AdService] ✅ Bannière chargée avec succès');
          },
          onAdFailedToLoad: (ad, error) {
            print('[AdService] ❌ Bannière échouée: ${error.message}');
          },
          onAdOpened: (ad) => print('[AdService] 📺 Bannière ouverte'),
          onAdClosed: (ad) => print('[AdService] 📺 Bannière fermée'),
        ),
      );

      await ad.load();
      return ad;
    } catch (e) {
      print('[AdService] ❌ Erreur création bannière: $e');
      return null;
    }
  }

  // Créer une publicité interstitielle
  static InterstitialAd? _interstitialAd;
  static bool _isLoadingInterstitial = false;

  /// Vrai pendant qu'une pub plein écran (interstitielle ou récompensée)
  /// est affichée. Le quiz s'en sert pour mettre son chrono en pause.
  static final ValueNotifier<bool> isFullScreenAdShowing =
      ValueNotifier<bool>(false);

  static Future<void> loadInterstitialAd() async {
    // Une pub déjà prête ou un chargement en cours : ne pas en redemander une
    // (sinon la précédente est écrasée sans être affichée ni libérée).
    if (_interstitialAd != null || _isLoadingInterstitial) {
      return;
    }

    try {
      if (!await AdPolicy.canShow(AdFormat.interstitial)) {
        return;
      }

      print('[AdService] 🔄 Chargement publicité interstitielle...');
      _isLoadingInterstitial = true;

      await InterstitialAd.load(
        adUnitId: interstitialAdUnitId,
        request: const AdRequest(),
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (ad) {
            _isLoadingInterstitial = false;
            _interstitialAd?.dispose();
            _interstitialAd = ad;
            print('[AdService] ✅ Interstitielle chargée avec succès');
          },
          onAdFailedToLoad: (error) {
            _isLoadingInterstitial = false;
            print('[AdService] ❌ Interstitielle échouée: $error');
            _interstitialAd = null;

            // Nouvelle tentative plus tard en cas d'échec
            Future.delayed(const Duration(seconds: 60), () {
              print(
                  '[AdService] 🔄 Nouvelle tentative de chargement interstitielle...');
              loadInterstitialAd();
            });
          },
        ),
      );
    } catch (e) {
      _isLoadingInterstitial = false;
      print('[AdService] ❌ Erreur chargement interstitielle: $e');
      _interstitialAd = null;
    }
  }

  /// Affiche l'interstitielle si elle est prête et attend sa fermeture.
  /// Retourne true si une pub a réellement été affichée.
  static Future<bool> showInterstitialAd() async {
    print('[AdService] 📺 Tentative d\'affichage publicité interstitielle');

    if (!await AdPolicy.canShow(AdFormat.interstitial)) {
      return false;
    }

    final ad = _interstitialAd;
    if (ad == null) {
      print('[AdService] ⚠️ Aucune publicité interstitielle disponible');
      loadInterstitialAd();
      return false;
    }
    _interstitialAd = null;

    final closed = Completer<bool>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        print('[AdService] 📺 Publicité interstitielle fermée');
        ad.dispose();
        if (!closed.isCompleted) closed.complete(true);
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        print('[AdService] ❌ Erreur affichage interstitielle: $error');
        ad.dispose();
        if (!closed.isCompleted) closed.complete(false);
      },
    );

    // Coupe la musique (et mémorise si elle jouait) pendant la pub
    UnifiedAudioServiceOptimized.instance.setAdPlaying(true);
    isFullScreenAdShowing.value = true;

    bool shown = false;
    try {
      await ad.show();
      // Attendre que l'utilisateur ferme la pub avant de reprendre
      shown = await closed.future.timeout(
        const Duration(minutes: 3),
        onTimeout: () => true,
      );
    } catch (e) {
      print('[AdService] ❌ Erreur affichage interstitielle: $e');
    } finally {
      isFullScreenAdShowing.value = false;
      // Relance la musique seulement si elle jouait avant la pub
      UnifiedAudioServiceOptimized.instance.setAdPlaying(false);
      // Précharger la suivante
      loadInterstitialAd();
    }
    return shown;
  }

  // Créer une publicité récompensée
  static RewardedAd? _rewardedAd;
  static bool _isLoadingRewarded = false;

  static Future<void> loadRewardedAd() async {
    if (_rewardedAd != null || _isLoadingRewarded) {
      return;
    }
    try {
      if (!await AdPolicy.canShow(AdFormat.rewarded)) {
        return;
      }

      _isLoadingRewarded = true;
      await RewardedAd.load(
        adUnitId: rewardedAdUnitId,
        request: const AdRequest(),
        rewardedAdLoadCallback: RewardedAdLoadCallback(
          onAdLoaded: (ad) {
            _isLoadingRewarded = false;
            _rewardedAd = ad;
            print('[AdService] ✅ Récompensée chargée avec succès');
          },
          onAdFailedToLoad: (error) {
            _isLoadingRewarded = false;
            print('[AdService] ❌ Récompensée échouée: $error');
            _rewardedAd = null;
          },
        ),
      );
    } catch (e) {
      _isLoadingRewarded = false;
      print('[AdService] ❌ Erreur chargement récompensée: $e');
    }
  }

  static Future<void> showRewardedAd({
    required Function() onRewarded,
  }) async {
    if (!await AdPolicy.canShow(AdFormat.rewarded)) {
      return;
    }

    final ad = _rewardedAd;
    if (ad == null) {
      print('[AdService] ⚠️ Aucune publicité récompensée disponible');
      return;
    }
    _rewardedAd = null;

    final closed = Completer<void>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        if (!closed.isCompleted) closed.complete();
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        print('[AdService] ❌ Erreur affichage récompensée: $error');
        ad.dispose();
        if (!closed.isCompleted) closed.complete();
      },
    );

    UnifiedAudioServiceOptimized.instance.setAdPlaying(true);
    isFullScreenAdShowing.value = true;
    try {
      await ad.show(
        onUserEarnedReward: (_, reward) {
          onRewarded();
        },
      );
      await closed.future.timeout(const Duration(minutes: 3), onTimeout: () {});
      print('[AdService] ✅ Publicité récompensée affichée');
    } catch (e) {
      print('[AdService] ❌ Erreur affichage récompensée: $e');
    } finally {
      isFullScreenAdShowing.value = false;
      UnifiedAudioServiceOptimized.instance.setAdPlaying(false);
      loadRewardedAd();
    }
  }

  // ===== NOUVELLES MÉTHODES STRATÉGIQUES =====

  // Publicité récompensée pour bonus XP
  static Future<void> showRewardedAdForXPBonus({
    required Function(int bonusXP) onRewarded,
  }) async {
    print(
        '[AdService] 🎁 Tentative d\'affichage publicité récompensée pour bonus XP');

    // Vérifier si une publicité récompensée est disponible
    if (_rewardedAd == null) {
      print('[AdService] 🔄 Rechargement de la publicité récompensée...');
      await loadRewardedAd();

      // Attendre un peu pour le chargement
      await Future.delayed(const Duration(seconds: 3));

      // Vérifier à nouveau
      if (_rewardedAd == null) {
        print('[AdService] ❌ Impossible de charger une publicité récompensée');
        // Ne pas donner de bonus XP gratuit - l'utilisateur doit regarder la pub
        print(
            '[AdService] ⚠️ Aucun bonus XP accordé - publicité non disponible');
        return;
      }
    }

    try {
      await showRewardedAd(
        onRewarded: () {
          // Bonus XP aléatoire entre 20 et 50 - SEULEMENT si la pub est regardée
          int bonusXP = 20 + (DateTime.now().millisecond % 31);
          onRewarded(bonusXP);
          print(
              '[AdService] 🎁 Bonus XP accordé après regard de la pub: $bonusXP points');
        },
      );
    } catch (e) {
      print('[AdService] ❌ Erreur lors de l\'affichage: $e');
      // Ne pas donner de bonus XP gratuit en cas d'erreur
      print('[AdService] ⚠️ Aucun bonus XP accordé - erreur d\'affichage');
    }
  }

  // Publicité récompensée pour débloquer une question
  static Future<void> showRewardedAdForQuestionHint({
    required Function() onRewarded,
  }) async {
    await showRewardedAd(
      onRewarded: () {
        onRewarded();
        print('[AdService] 💡 Indice de question débloqué');
      },
    );
  }

  // Publicité récompensée pour continuer après échec
  static Future<void> showRewardedAdForContinue({
    required Function() onRewarded,
  }) async {
    await showRewardedAd(
      onRewarded: () {
        onRewarded();
        print('[AdService] 🔄 Continuer après échec débloqué');
      },
    );
  }

  // Publicité interstitielle stratégique - après 3 questions
  static Future<void> showStrategicInterstitial() async {
    await SmartAdStrategy.showSmartAd();
  }

  // Publicité interstitielle - fin de quiz
  static Future<void> showEndGameInterstitial() async {
    await SmartAdStrategy.showSmartAd(context: AdContext.quizComplete);
  }

  // Publicité interstitielle - changement de catégorie
  static Future<void> showCategoryChangeInterstitial() async {
    await SmartAdStrategy.showSmartAd(context: AdContext.categoryComplete);
  }

  // Publicité interstitielle - après 5 bonnes réponses consécutives
  static Future<void> showStreakInterstitial() async {
    await SmartAdStrategy.showSmartAd(context: AdContext.streakMilestone);
  }

  // Forcer le rechargement de toutes les publicités
  static Future<void> reloadAllAds() async {
    print('[AdService] 🔄 Rechargement de toutes les publicités...');

    try {
      // Libérer les anciennes publicités
      _interstitialAd?.dispose();
      _rewardedAd?.dispose();
      _interstitialAd = null;
      _rewardedAd = null;

      // Recharger les nouvelles publicités
      await Future.wait([
        loadInterstitialAd(),
        loadRewardedAd(),
      ]);

      // Attendre un peu pour s'assurer du chargement
      await Future.delayed(const Duration(seconds: 2));

      print('[AdService] ✅ Toutes les publicités rechargées');
    } catch (e) {
      print('[AdService] ❌ Erreur lors du rechargement: $e');
    }
  }

  // Nettoyer les ressources
  static void dispose() {
    _interstitialAd?.dispose();
    _rewardedAd?.dispose();
    print('[AdService] 🧹 Ressources publicitaires libérées');
  }
}
