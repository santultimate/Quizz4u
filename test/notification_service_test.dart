import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quizz4u/services/notification_service.dart';
import 'package:quizz4u/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeMessaging implements FirebaseMessaging {
  final calls = <String>[];
  bool offline = false;

  @override
  Future<void> setAutoInitEnabled(bool enabled) async =>
      calls.add('autoInit:$enabled');

  @override
  Future<void> deleteToken() async {
    calls.add('delete');
    if (offline) throw Exception('hors ligne');
  }

  @override
  Future<String?> getToken({String? vapidKey}) async {
    calls.add('get');
    return 'nouveau';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

Future<String?> _savedToken() async =>
    (await SharedPreferences.getInstance()).getString('fcm_token');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _FakeMessaging messaging;
  late NotificationService service;

  setUp(() {
    SharedPreferences.setMockInitialValues({'fcm_token': 'ancien'});
    messaging = _FakeMessaging();
    service = NotificationService.withMessaging(messaging);
  });

  test('couper les notifications désinscrit l’appareil', () async {
    await service.setEnabled(false);
    expect(messaging.calls, ['autoInit:false', 'delete']);
    expect(await _savedToken(), isNull);
    expect(await SettingsService.isNotificationsEnabled(), isFalse);
  });

  test('les réactiver réinscrit l’appareil', () async {
    await service.setEnabled(false);
    messaging.calls.clear();
    await service.setEnabled(true);
    expect(messaging.calls, ['autoInit:true', 'get']);
    expect(await _savedToken(), 'nouveau');
  });

  test('hors ligne, le jeton est gardé puis supprimé plus tard', () async {
    messaging.offline = true;
    await service.setEnabled(false);
    expect(await SettingsService.isNotificationsEnabled(), isFalse);
    expect(await _savedToken(), 'ancien');
    messaging.offline = false;
    await service.setEnabled(false);
    expect(await _savedToken(), isNull);
  });

  test('après des appuis rapides, le dernier choix l’emporte', () async {
    await Future.wait([
      service.setEnabled(false),
      service.setEnabled(true),
      service.setEnabled(false),
    ]);
    expect(await SettingsService.isNotificationsEnabled(), isFalse);
    expect(await _savedToken(), isNull);
    expect(messaging.calls.last, anyOf('delete', 'autoInit:false'));
  });
}
