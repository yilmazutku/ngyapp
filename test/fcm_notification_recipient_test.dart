import 'package:flutter_test/flutter_test.dart';
import 'package:ngy_app/providers/chat_manager_new.dart';
import 'package:ngy_app/services/fcm_service.dart';

void main() {
  const String client = 'danisan-1';
  const String previousClient = 'danisan-0';
  final String admin = ChatManager.chatOfficeIds.first;
  final String clientAdmin =
      ChatManager.adminIds.difference(ChatManager.chatOfficeIds).first;

  Map<String, dynamic> chat(String chatId) =>
      {'type': 'chat', 'chatId': chatId};
  Map<String, dynamic> chatAdmin(String chatId) =>
      {'type': 'chat_admin', 'chatId': chatId, 'senderId': chatId};

  group('uygulama açıkken sohbet bildirimi kime gösterilir', () {
    test('danışan kendi sohbetinin bildirimini görür', () {
      expect(FcmService.isMeantFor(chat(client), client), isTrue);
    });

    test(
        'cihazda önceki hesabın jetonu kaldıysa onun sohbet bildirimi '
        'gösterilmez', () {
      expect(FcmService.isMeantFor(chat(previousClient), client), isFalse);
    });

    test('danışana admin bildirimi gösterilmez', () {
      expect(FcmService.isMeantFor(chatAdmin(previousClient), client),
          isFalse);
      expect(FcmService.isMeantFor(chatAdmin(client), client), isFalse);
    });

    test('admin danışanlardan gelen bildirimleri görür', () {
      expect(FcmService.isMeantFor(chatAdmin(client), admin), isTrue);
    });

    test('admine danışana giden bildirim gösterilmez', () {
      expect(FcmService.isMeantFor(chat(client), admin), isFalse);
    });

    test('danışan gibi yazışan admin kendi sohbetinin bildirimini görür', () {
      expect(FcmService.isMeantFor(chat(clientAdmin), clientAdmin), isTrue);
    });

    test('danışan gibi yazışan admine danışanların bildirimi gösterilmez', () {
      expect(FcmService.isMeantFor(chatAdmin(client), clientAdmin), isFalse);
      expect(FcmService.isMeantFor(chat(client), clientAdmin), isFalse);
    });

    test('ofis, danışan gibi yazışan adminin bildirimini görür', () {
      expect(FcmService.isMeantFor(chatAdmin(clientAdmin), admin), isTrue);
      expect(FcmService.isMeantFor(chat(clientAdmin), admin), isFalse);
    });

    test('duyuru bildirimi herkese gösterilir', () {
      const Map<String, dynamic> news = {'type': 'news'};
      expect(FcmService.isMeantFor(news, client), isTrue);
      expect(FcmService.isMeantFor(news, admin), isTrue);
    });
  });

  group('uygulama açıkken bant, sohbet bildirimleri bu cihazda kapalıysa', () {
    test('danışan mesajı ve ifadesinin bandı gösterilmez', () {
      expect(
          FcmService.hidesInAppBanner('chat_admin', chatMuted: true), isTrue);
      expect(
          FcmService.hidesInAppBanner('chat_admin', chatMuted: false), isFalse);
    });

    test('ofisin mesajının bandı (danışan gibi yazışan admin) gösterilmez', () {
      expect(FcmService.hidesInAppBanner('chat', chatMuted: true), isTrue);
      expect(FcmService.hidesInAppBanner('chat', chatMuted: false), isFalse);
    });

    test('sistem bildirimlerinin bandı etkilenmez', () {
      expect(
          FcmService.hidesInAppBanner(FcmService.adminSystemType,
              chatMuted: true),
          isFalse);
    });

    test('duyuru bandı yalnızca kendi ayarına bağlıdır', () {
      expect(FcmService.hidesInAppBanner('news', chatMuted: true),
          !FcmService.showInAppAnnouncementNotifications);
      expect(FcmService.hidesInAppBanner('news', chatMuted: false),
          !FcmService.showInAppAnnouncementNotifications);
    });
  });
}
