import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Consentement publicitaire (RGPD) via la plateforme UMP de Google.
///
/// Le message affiché se crée dans AdMob > Confidentialité et messages.
/// Hors Europe, Google répond « non requis » et rien ne s'affiche.
class ConsentService {
  /// Demande le consentement si nécessaire, puis indique si des pubs peuvent
  /// être demandées. [onFormVisible] suit l'affichage du formulaire.
  static Future<bool> gather({
    required ValueChanged<bool> onFormVisible,
  }) async {
    final info = ConsentInformation.instance;
    try {
      final updated = Completer<void>();
      info.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () {
          if (!updated.isCompleted) updated.complete();
        },
        (error) {
          print('[ConsentService] ⚠️ Mise à jour: ${error.message}');
          if (!updated.isCompleted) updated.complete();
        },
      );
      await updated.future
          .timeout(const Duration(seconds: 10), onTimeout: () {});

      if (await info.getConsentStatus() == ConsentStatus.required) {
        await _showForm(onFormVisible);
      }
      return adsAllowed(
        canRequestAds: await info.canRequestAds(),
        status: await info.getConsentStatus(),
      );
    } catch (e) {
      print('[ConsentService] ⚠️ Consentement indisponible: $e');
      return true;
    }
  }

  /// Seul un consentement requis et non obtenu bloque les pubs. Un statut
  /// inconnu (message pas encore créé dans AdMob, hors ligne) ne les bloque
  /// pas, sinon elles disparaîtraient partout.
  @visibleForTesting
  static bool adsAllowed({
    required bool canRequestAds,
    required ConsentStatus status,
  }) =>
      canRequestAds || status != ConsentStatus.required;

  static Future<void> _showForm(ValueChanged<bool> onFormVisible) async {
    final loaded = Completer<ConsentForm?>();
    ConsentForm.loadConsentForm(
      (form) {
        if (!loaded.isCompleted) loaded.complete(form);
      },
      (error) {
        print('[ConsentService] ⚠️ Formulaire: ${error.message}');
        if (!loaded.isCompleted) loaded.complete(null);
      },
    );
    final form = await loaded.future
        .timeout(const Duration(seconds: 15), onTimeout: () => null);
    if (form == null) return;

    final dismissed = Completer<void>();
    onFormVisible(true);
    try {
      form.show((error) {
        if (!dismissed.isCompleted) dismissed.complete();
      });
      await dismissed.future;
    } finally {
      onFormVisible(false);
    }
  }

  /// Vrai si l'utilisateur doit pouvoir modifier son choix (Europe).
  static Future<bool> isPrivacyChoiceRequired() async {
    try {
      return await ConsentInformation.instance
              .getPrivacyOptionsRequirementStatus() ==
          PrivacyOptionsRequirementStatus.required;
    } catch (_) {
      return false;
    }
  }

  static Future<void> showPrivacyOptions() async {
    await ConsentForm.showPrivacyOptionsForm((error) {
      if (error != null) print('[ConsentService] ⚠️ ${error.message}');
    });
  }
}
