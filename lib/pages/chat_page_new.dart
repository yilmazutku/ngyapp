// lib/pages/chat_page_new.dart
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:flutter/foundation.dart'
    show TargetPlatform, ValueListenable, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import 'package:ngy_app/providers/chat_manager_new.dart';
import 'package:ngy_app/providers/diet_provider.dart';
import 'package:ngy_app/providers/user_provider.dart';
import 'package:ngy_app/models/diet_model.dart';
import 'package:ngy_app/models/meal_model.dart';
import 'package:ngy_app/models/pending_upload.dart';
import 'package:ngy_app/models/user_model.dart';
import 'package:ngy_app/providers/meal_state_and_upload_manager.dart';
import 'package:ngy_app/widgets/chat/chat_bubble_style.dart';
import 'package:ngy_app/widgets/chat/chat_diet_panel.dart';
import 'package:ngy_app/widgets/chat/chat_date_separator.dart';
import 'package:ngy_app/widgets/chat/chat_input_keys.dart';
import 'package:ngy_app/widgets/chat/history_edge.dart';
import 'package:ngy_app/widgets/chat/message_actions_sheet.dart';
import 'package:ngy_app/widgets/chat/message_menu_arrow.dart';
import 'package:ngy_app/widgets/chat/message_reply_quote.dart';
import 'package:ngy_app/widgets/chat/pending_upload_bubble.dart';
import 'package:ngy_app/widgets/full_screen_image_page.dart';
import 'package:ngy_app/widgets/inline_note.dart';
import 'package:ngy_app/widgets/labeled_action_button.dart';
import 'package:ngy_app/widgets/meal_image_card.dart';
import 'package:ngy_app/widgets/meal_thumbnail_image.dart';
import 'package:ngy_app/widgets/camera_capture_page.dart';
import 'package:ngy_app/widgets/reaction_badge.dart';
import 'package:ngy_app/widgets/reaction_picker.dart';
import 'package:ngy_app/pages/admin_meal_photos_page.dart';
import 'package:ngy_app/pages/user_media_gallery_page.dart';
import 'package:ngy_app/utils/date_formatter.dart';
import 'package:ngy_app/utils/dialog_utils.dart';
import 'package:ngy_app/utils/diet_menu_parser.dart';
import 'package:ngy_app/services/fcm_service.dart';
import 'package:ngy_app/services/ios_app_on_mac.dart';

import '../constants/app_constants.dart';

/// Masaüstü platformu mu (Windows, macOS, Linux). Seçilebilir metin yalnızca
/// burada açılır; sağ tık menüsü ve mesajın menü oku ayrıca Mac'teki iOS
/// uygulamasında da vardır (bkz. [_menuByMouse]); dokunmatikte uzun basma
/// davranışları olduğu gibi kalır. Enter ile gönderme ayrıca iPad'in donanım
/// klavyesinde de çalışır (bkz. [chatEnterSendsOn]); Mac'teki iOS
/// uygulamasında Return tuş olarak gelmediği için metin girişinin "gönder"
/// eylemiyle gönderilir (bkz. [isIosAppOnMac]).
bool get _isDesktopPlatform => const {
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    }.contains(defaultTargetPlatform);

bool get _menuByMouse => messageMenuByMouse(
      defaultTargetPlatform,
      iosAppOnMac: isIosAppOnMac,
    );

/// ChatPage displays the chat interface for both regular users and admins.
/// 
/// Features:
/// - Send text messages
/// - Send images from gallery or camera
/// - Upload meal photos
/// - React to the other party's messages (WhatsApp-style, one per person)
/// - View message history with timestamps
/// - Real-time updates via Firestore streams
///
/// Admin behavior:
/// - Admins can view any user's chat by passing overrideChatId
/// - All features are available
///
/// User behavior:
/// - Regular users always view their own chat (overrideChatId is null)
/// - All features including meal upload and reactions are available
class ChatPage extends StatefulWidget {
  /// Optional chat ID override for admin users.
  /// - If null: Opens the current user's own chat
  /// - If non-null: Opens the specified user's chat (admin only)
  final String? overrideChatId;

  /// Açılışta gidilecek mesajın kimliği. Verilirse sohbet mesajı kapsayacak
  /// kadar geriden yüklenir ([ChatManager.openFocusWindow]), en yeni mesaj
  /// yerine o mesajda açılır ve mesaj kısa süre vurgulanır (bkz.
  /// [_buildMessageList]). Mesaj bulunamazsa ya da sohbetin çok gerisindeyse
  /// sohbet en yeni mesajdan açılır ve kullanıcıya söylenir. Öğün Fotoğrafları
  /// sayfasındaki "Sohbette göster" (bkz. [ChatManager.findImageMessage]) ve
  /// danışana giden ifade bildirimi bunu kullanır.
  final String? focusMessageId;

  /// Admin başlığında gösterilecek danışan adı. Çağıran adı zaten biliyorsa
  /// (ör. Öğün Fotoğrafları) verir; başlık için ayrıca okuma yapılmaz.
  final String? userDisplayName;

  const ChatPage({
    super.key,
    this.overrideChatId,
    this.focusMessageId,
    this.userDisplayName,
  });

  /// Sayfanın rota adı: danışanın bildirimi, açık sohbetin üstündeki
  /// sayfaları bu ada kadar kapatır (bkz. [FcmService]).
  static const String routeName = '/chat';

  /// Sayfayı adıyla açan rota; sohbet her yerden bununla açılır.
  static Route<void> route({
    String? overrideChatId,
    String? focusMessageId,
    String? userDisplayName,
  }) =>
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: routeName),
        builder: (_) => ChatPage(
          overrideChatId: overrideChatId,
          focusMessageId: focusMessageId,
          userDisplayName: userDisplayName,
        ),
      );

  /// Sohbet silme onaylarında neyin silinip neyin kaldığı (bkz.
  /// [ChatManager.deleteChat]); sohbet sayfası ve Tüm Sohbetler listesi aynı
  /// metni gösterir.
  static const String deleteChatPhotosNote =
      'Sohbete doğrudan gönderilmiş fotoğraflar da silinir; öğün fotoğrafları '
      'danışanın öğün kayıtlarında kalır ve Öğün Fotoğrafları ile "Planım"da '
      'görünmeye devam eder.';

  @override
  State<ChatPage> createState() => _ChatPageState();
}

/// Sohbet başlığındaki menünün işlemleri (yalnızca admin).
enum _ChatMenuAction { deleteChat }

class _ChatPageState extends State<ChatPage> with WidgetsBindingObserver {
  static const String _uploadErrorTitle = 'Hata';
  static const String _photoLimitTitle = 'Fotoğraf Sınırı';
  static const String _galleryPrivacyNote =
      'Galeriden yalnızca seçtiğiniz fotoğraflar gönderilir; uygulama '
      'galerinizin geri kalanını göremez.';
  static const String _focusNotFoundText =
      'Mesaj sohbette bulunamadı; sohbet en yeni mesajdan açıldı.';
  static const String _focusTooOldText =
      'Bu mesaj sohbetin çok gerisinde kaldığı için gösterilemiyor; sohbet en '
      'yeni mesajdan açıldı.';
  static const String _focusErrorText =
      'Mesaja gidilemedi; sohbet en yeni mesajdan açıldı.';
  static const String _messagesLoadErrorText =
      'Mesajlar yüklenemedi. Lütfen tekrar deneyin.';
  static const String _historyStartText = 'Sohbetin başı';
  static const String _olderLoadErrorText = 'Eski mesajlar yüklenemedi.';
  static const String _olderOfflineText =
      'Bağlantı yok; daha eski mesajlar bağlantı gelince yüklenir.';
  static const String _retryLabel = 'Tekrar dene';
  static const String _sendErrorTitle = 'Mesaj Gönderim Hatası';
  static const String _sendErrorText = 'Mesaj gönderilemedi.';
  static const String _deletePhotoTitle = 'Fotoğrafı Sil';
  static const String _deletePhotoConfirmText =
      'Bu öğün fotoğrafı silinecek. Fotoğraf öğün kayıtlarınızdan da '
      'kaldırılır ve diyetisyeniniz artık göremez; sohbette yerine '
      '"fotoğraf silindi" notu kalır.\n\nDevam etmek istiyor musunuz?';
  static const String _deletePhotoConfirmLabel = 'Sil';
  static const String _deletePhotoCancelLabel = 'Vazgeç';
  static const String _deletingPhotoText = 'Fotoğraf siliniyor...';
  static const String _photoDeletedText = 'Fotoğraf silindi.';
  static const String _deletePhotoErrorText =
      'Fotoğraf silinemedi. Lütfen tekrar deneyin.';
  static const String _youLabel = 'Siz';
  static const String _officeLabel = 'Diyetisyen';
  static const String _clientFallbackLabel = 'Danışan';
  static const String _chatMenuTooltip = 'Diğer işlemler';
  static const String _removeReactionErrorTitle = 'İfade Silinemedi';
  static const String _removeReactionErrorText =
      'İfade silinemedi. Lütfen tekrar deneyin.';
  static const String _viewerReactErrorText =
      'İfade kaydedilemedi. Lütfen tekrar deneyin.';
  static const String _deleteChatLabel = 'Sohbeti Sil';
  static const String _dietLabel = 'Diyet';
  static const String _showDietTooltip = 'Diyeti göster';
  static const String _hideDietTooltip = 'Diyeti gizle';
  static const double _dietPanelBreakpoint = 960;
  static const double _dietPanelWidthFactor = 0.36;
  static const double _dietPanelMinWidth = 360;
  static const double _dietPanelMaxWidth = 440;

  /// Kullanıcı en yeni mesajdan bu kadar yukarı kaydırınca "En yeniye git"
  /// düğmesi görünür.
  static const double _jumpButtonThreshold = 300.0;

  final ImagePicker _picker = ImagePicker();

  /// Current authenticated user's UID
  late final String _currentUid;
  
  /// The resolved chat ID (cached to avoid recalculation)
  late final String _chatId;
  
  /// Bu sohbette ofis tarafında mı (bkz. [ChatManager.isOfficeSide]); kendi
  /// sohbetindeki admin danışan tarafındadır.
  late final bool _isOfficeSide;

  /// Mesaj akışı. Normalde son mesajlar ([ChatManager.messagesStreamFor]);
  /// sohbet bir mesajda açıldıysa o mesajı kapsayan pencere
  /// ([ChatManager.openFocusWindow]). Pencere yüklenirken null.
  Stream<List<MessageData>>? _messagesStream;

  /// Canlı akışın altına eklenen eski mesaj sayfaları (en yeni başta); canlı
  /// dinlenmez. Odaklı açılışta ilk sayfa, hedeften eski bağlam mesajlarıdır.
  /// Liste en üste yaklaştıkça bir sayfa daha eklenir (bkz.
  /// [_loadOlderMessages]).
  List<MessageData> _olderMessages = const [];

  /// Son gelen canlı mesaj listesi (en yeni başta).
  List<MessageData> _liveMessages = const [];

  /// Canlı akışın alt ucu sabit mi ([ChatManager.messagesSinceStream]):
  /// odaklı açılışta ya da ilk eski sayfa yüklenince sabitlenir; yeni mesaj
  /// geldikçe canlı liste büyür ve eski sayfalarla arasında boşluk kalmaz.
  bool _liveAnchored = false;

  bool _loadingOlder = false;

  /// Son eski sayfa yüklenemedi; otomatik tekrar denenmez, en üstte "Tekrar
  /// dene" görünür.
  bool _olderLoadFailed = false;

  /// Eski sayfa sunucu yerine cihazdaki önbellekten geldi (çevrimdışı) ve
  /// önbellekte daha eskisi yok: en üstte bağlantı notu görünür.
  bool _olderOffline = false;

  /// Sohbetin ilk mesajına gelindi; daha eski mesaj yok (bkz.
  /// [_atHistoryStart]).
  bool _reachedStart = false;

  /// Sayfalama sıfırlandıkça artar; bu arada tamamlanan eski bir yükleme
  /// sonucunu yok saymak için.
  int _pagingGeneration = 0;

  /// Liste en üste bu kadar piksel kala eski mesajlar istenir.
  static const double _loadOlderThreshold = 400.0;

  /// Kaydırma çubuğunun kalınlığı: parmakla tutulabilsin.
  static const double _scrollbarThickness = 6.0;

  /// Uygulama ön planda mı; arka plandayken gelen mesajlar okunmuş sayılmaz.
  bool _appInForeground = true;

  late final ChatManager _chatManager;

  /// Mesaj yazma kutusu. Sayfaya aittir: bir sohbette yazılıp gönderilmeyen
  /// metin başka bir sohbetin kutusuna taşınmaz.
  final TextEditingController _messageController = TextEditingController();

  /// Gönderilmemiş metinler, oturum ve sohbet başına (uygulama açık kaldıkça).
  /// Sohbet sayfası kapanıp yeniden açılınca (ör. bildirimle başka sohbete
  /// geçilirken alttaki sohbet kapatıldı) yazılan metin geri gelir.
  static final Map<String, String> _drafts = {};

  String get _draftKey => '$_currentUid/$_chatId';

  /// Bildirim kaydı ([FcmService.openChat]) bir kez yapılır; sayfanın
  /// rotası ancak [didChangeDependencies]'te alınabilir.
  bool _openChatRegistered = false;

  /// Mesaj kutusunun odağı: "Yanıtla" seçilince klavye açılsın.
  final FocusNode _inputFocusNode = FocusNode();

  /// Yanıtlanan mesaj; mesaj kutusunun üstünde alıntısı görünür ve gönderilen
  /// metin bu mesaja yanıt olarak yazılır.
  final ValueNotifier<MessageData?> _replyTarget =
      ValueNotifier<MessageData?>(null);

  /// Admin başlığındaki danışanın adı; alıntılarda danışanın mesajlarının
  /// sahibi olarak yazar.
  String? _clientName;

  bool _dietPanelOpen = false;

  /// Öğün seçicinin seçenekleri; seçici ilk açıldığında bir kez okunur (bkz.
  /// [_loadMealChoices]).
  Future<List<({Meals meal, String label})>>? _mealChoicesFuture;

  /// Mesaj listesinin kaydırma kontrolcüsü. Sayfaya aittir: iki sohbet üst
  /// üste açıldığında (ör. bildirimden) aynı kontrolcü iki listeye bağlanmaz.
  /// Konum saklanmaz: odaklı düzenden çıkınca liste en yeni mesajdan başlar.
  final ScrollController _scrollController =
      ScrollController(keepScrollOffset: false);

  /// Admin başlığındaki danışan adı. [ChatPage.userDisplayName] verilmediyse
  /// açılışta bir kez okunur; her çizimde yeniden okunup başlık titremez.
  Future<UserModel?>? _userFuture;

  /// Sohbet hedef mesajda (odaklı düzende) mı gösteriliyor. "En yeniye git"
  /// ile kapanır ve liste normal düzene, en yeni mesaja döner.
  late bool _focusActive;

  /// Gidilen mesaj: açılışta [ChatPage.focusMessageId]; sonra bir alıntıya ya
  /// da galerideki bir fotoğrafa dokununca o mesaj (bkz. [_focusOn]).
  String? _focusMessageId;

  /// [ChatPage.focusMessageId] ile gelen mesajın baloncuğuna takılan anahtar:
  /// mesajın ekranda kurulup kurulmadığı bununla izlenir.
  final GlobalKey _focusMessageKey = GlobalKey();

  /// Hedef mesajı taşıyan sliver'ın anahtarı; viewport'un sıfır noktası
  /// (bkz. [_buildMessageList]).
  static const Key _focusCenterKey = ValueKey<String>('focusCenterSliver');

  /// Hedef mesajı ortalama bir kez yapılır (mesaj listeye ilk girdiğinde).
  bool _focusRevealStarted = false;

  /// Hedef mesaj şu an vurgulu mu: ortalandıktan sonra kısa süre yanar.
  /// Yalnızca hedef baloncuk dinler; vurgu sayfayı yeniden çizmez.
  final ValueNotifier<bool> _focusHighlighted = ValueNotifier<bool>(false);

  /// "En yeniye git" düğmesi görünsün mü: odaklı düzende en yeni mesaj
  /// ekranda değilken.
  final ValueNotifier<bool> _showJumpToLatest = ValueNotifier<bool>(false);

  /// Düğmedeki okunmamış mesaj sayısı; odaklı açılışta bir kez okunur.
  final ValueNotifier<int> _unreadCount = ValueNotifier<int>(0);

  /// Sohbet henüz okundu işaretlenmedi mi. Odaklı açılışta ekran eski bir
  /// mesajdadır ve okunmamış mesajlar aşağıda görünmeden durur; okundu işareti
  /// kullanıcı en yeni mesaja inince konur (bkz. [_onListMetrics]).
  bool _markReadPending = false;

  /// En yeni mesaj bu kadar piksel içindeyse "ekranda" sayılır.
  static const double _latestTolerance = 16.0;

  /// En yeni mesaj şu an ekranda mı (bkz. [_onListMetrics]).
  bool _atLatest = true;

  /// Son çizilen listedeki en yeni mesajın kimliği; yeni gelen mesajları
  /// ayırt etmek için (bkz. [_noteNewMessages]).
  String? _newestMessageId;

  /// Mesaj listesi (boş da olsa) en az bir kez çizildi mi; ilk listedeki
  /// mesajlar yeni gelmiş sayılmaz.
  bool _messagesShown = false;

  /// En yeni mesaja kaydırma süresi.
  static const Duration _scrollToLatestDuration = Duration(milliseconds: 250);

  /// Hedef baloncuğun kurulmasını beklerken en fazla kaç kare denenir. Mesaj
  /// zaten ilk karede kurulu olur; bu, gecikmeli bir kareye karşı emniyet payı.
  static const int _maxFocusRevealAttempts = 10;

  /// Hedef mesajın ekrandaki yeri: 0.5 = tam orta.
  static const double _focusAlignment = 0.5;

  /// Hedefi ortalama süresi.
  static const Duration _focusRevealDuration = Duration(milliseconds: 300);

  /// Vurgunun ekranda kalma süresi.
  static const Duration _focusHighlightDuration = Duration(seconds: 2);

  @override
  void initState() {
    super.initState();
    
    // Register for app lifecycle changes to handle background/foreground transitions
    WidgetsBinding.instance.addObserver(this);
    
    _chatManager = context.read<ChatManager>();
    _currentUid = _chatManager.userId;
    
    // Resolve chat ID once and cache it
    _chatId = widget.overrideChatId ?? _currentUid;
    
    _isOfficeSide = ChatManager.isOfficeSide(_currentUid, _chatId);

    _messageController.text = _drafts[_draftKey] ?? '';
    _messageController.addListener(_saveDraft);

    _focusMessageId = widget.focusMessageId;
    _focusActive = _focusMessageId != null;
    // Odaklı açılışta ekran eski bir mesajdadır, en yeni mesaj görünmez.
    _atLatest = !_focusActive;

    _clientName = widget.userDisplayName;
    if (_showsUserTitle && widget.userDisplayName == null) {
      final Future<UserModel?> userFuture =
          Provider.of<UserProvider>(context, listen: false)
              .fetchUserDetails(userId: _chatId);
      _userFuture = userFuture;
      userFuture.then((user) {
        if (!mounted || user == null) return;
        final String name = user.fullName;
        if (name.isNotEmpty) setState(() => _clientName = name);
      }, onError: (Object e) {});
    }

    if (_focusActive) {
      // Ekran eski bir mesajda açılıyor: okundu işareti en yeniye inilince.
      _markReadPending = true;
      _loadUnreadCount();
      _openFocusWindow();
    } else {
      // Okundu işareti ilk liste gelince konur (bkz. [_noteNewMessages]).
      _messagesStream = _chatManager.messagesStreamFor(_chatId);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_openChatRegistered) return;
    _openChatRegistered = true;
    // Suppress in-app notifications for this chat while it is on top.
    FcmService().openChat(
      _chatId,
      route: ModalRoute.of(context),
      onNotificationOpen: _openFromNotification,
    );
  }

  /// Yazılan metni sohbetin taslağı olarak saklar; kutu boşalınca siler.
  void _saveDraft() {
    final String text = _messageController.text;
    if (text.trim().isEmpty) {
      _drafts.remove(_draftKey);
    } else {
      _drafts[_draftKey] = text;
    }
  }

  @override
  void dispose() {
    // Remove lifecycle observer
    WidgetsBinding.instance.removeObserver(this);
    // Resume in-app notifications for this chat (another chat page below
    // keeps its own suppression).
    FcmService().closeChat(_chatId, onNotificationOpen: _openFromNotification);
    _messageController.dispose();
    _inputFocusNode.dispose();
    _replyTarget.dispose();
    _scrollController.dispose();
    _focusHighlighted.dispose();
    _showJumpToLatest.dispose();
    _unreadCount.dispose();
    super.dispose();
  }

  /// Admin başka bir danışanın sohbetine bakıyorsa başlıkta danışanın adı
  /// görünür.
  bool get _showsUserTitle => widget.overrideChatId != null && _isOfficeSide;

  bool get _opensGalleryFromTitle => _showsUserTitle || !_isOfficeSide;

  /// Mark chat as read (resets unread count) based on user type. Sayfa
  /// kapanırken de çağrıldığı için context kullanmaz.
  Future<void> _markChatAsRead() async {
    try {
      if (_isOfficeSide) {
        await _chatManager.markChatAsRead(_chatId);
      } else {
        await _chatManager.markChatAsReadForUser(_chatId);
      }
    } catch (e) {
    }
  }

  /// "En yeniye git" düğmesindeki okunmamış sayısını okur.
  Future<void> _loadUnreadCount() async {
    try {
      final int count = await _chatManager.currentUserUnreadCount(_chatId);
      // Bu arada en yeniye inilip okundu işaretlendiyse sayı artık geçersiz.
      if (!mounted || !_markReadPending) return;
      _unreadCount.value = count;
    } catch (e) {
      // Sayı yalnızca bilgi amaçlı: okunamazsa düğme sayısız görünür.
    }
  }

  /// Admin-only: confirm and permanently delete this chat.
  ///
  /// Deletes all messages and the photos sent directly to the chat (meal
  /// photos stay in the client's meal records, see [ChatManager.deleteChat]),
  /// then returns to the previous screen (the admin chat list).
  Future<void> _confirmAndDeleteChat() async {
    final confirmed = await DialogUtils.openConfirm(
      context,
      title: 'Sohbeti Sil',
      message: 'Bu sohbet ve tüm mesajları kalıcı olarak silinecek. '
          '${ChatPage.deleteChatPhotosNote} Bu işlem geri alınamaz.\n\n'
          'Devam etmek istiyor musunuz?',
      confirmText: 'Sil',
      cancelText: 'İptal',
    );

    if (!confirmed) {
      return;
    }

    // Re-checked after the await: the widget may be gone by now.
    if (!mounted) return;
    final chat = context.read<ChatManager>();

    LoadingDialog? loading;
    if (mounted) {
      loading = DialogUtils.openLoading(context, message: 'Sohbet siliniyor...');
    }

    try {
      await chat.deleteChat(_chatId);

      loading?.close();

      if (mounted) {
        await DialogUtils.openInfo(context, title: 'Başarılı', message: 'Sohbet silindi.');
      }

      // Return to the previous screen (the chat list or Öğün Fotoğrafları)
      // now that this chat no longer exists.
      if (mounted) {
        DialogUtils.closeOwnRoute(context);
      }
    } catch (e) {
      loading?.close();

      if (!mounted) return;
      await DialogUtils.openError(
        context,
        title: 'Hata',
        message: 'Sohbet silinemedi. Lütfen tekrar deneyin.',
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    
    // In the background no chat's notifications are suppressed; back in the
    // foreground the chat on top is suppressed again.
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      _appInForeground = false;
      FcmService().setInForeground(false);
    } else if (state == AppLifecycleState.resumed) {
      _appInForeground = true;
      FcmService().setInForeground(true);
      // Ekran en yeni mesajdaysa (arka plandayken gelenler dahil) sohbet
      // okunmuş sayılır; değilse işaret en yeniye inilince konur.
      if (_atLatest) {
        _markReadPending = false;
        _unreadCount.value = 0;
        _markChatAsRead();
      }
    }
  }

  /// Check and request camera permission.
  /// Returns true if permission is granted, false otherwise.
  /// Shows a dialog to open Settings if permission is permanently denied.
  Future<bool> _checkCameraPermission() async {
    var status = await Permission.camera.status;

    // Already granted - proceed
    if (status.isGranted) {
      return true;
    }

    // On iOS, 'denied' means we can still request (user hasn't seen dialog yet)
    // On iOS, 'permanentlyDenied' means user denied and we must go to settings
    // Always try to request first if not permanently denied or restricted
    if (!status.isPermanentlyDenied && !status.isRestricted) {
      status = await Permission.camera.request();
      
      if (status.isGranted) {
        return true;
      }
    }

    // Permission denied or permanently denied - show dialog to open Settings
    if (!mounted) return false;
    
    final shouldOpenSettings = await DialogUtils.openConfirm(
      context,
      title: 'Kamera İzni Gerekli',
      message: 'Fotoğraf çekebilmek için kamera erişim izni gereklidir.\n\n'
          'Lütfen Ayarlar\'a giderek kamera erişimine izin verin.',
      confirmText: 'Ayarlara Git',
      cancelText: 'İptal',
    );

    if (shouldOpenSettings) {
      await openAppSettings();
    }
    return false;
  }

  /// Fotoğraf seçtirir: kameradan tek, galeriden en fazla [limit] tane.
  /// Kamera uygulamanın içinde açılır ([showCameraCapturePage]): çekilen
  /// fotoğraf doğrudan kırpma ve döndürme ekranına geçer, oradan gönderilir.
  /// Kamera izni yoksa ya da vazgeçilirse boş liste döner. Galeri için izin
  /// sorulmaz: sistemin fotoğraf seçicisi (iOS'ta PHPicker, Android'de Photo
  /// Picker, masaüstünde dosya seçici) izin istemez; masaüstünde kamera izni
  /// de sorulmaz.
  Future<List<XFile>> _pickImages(ImageSource source, {required int limit}) async {
    if (source == ImageSource.camera) {
      if (!_isDesktopPlatform && !await _checkCameraPermission()) {
        return const [];
      }
      if (!mounted) return const [];
      final XFile? photo = await showCameraCapturePage(context);
      return photo == null ? const [] : [photo];
    }

    // Çoklu seçicinin sınırı en az 2 olabilir.
    if (limit < 2) {
      final XFile? image = await _picker.pickImage(source: ImageSource.gallery);
      return image == null ? const [] : [image];
    }
    return _picker.pickMultiImage(limit: limit);
  }

  /// Seçici sınırı uygulamadıysa (bazı platformlar) öğünün kalan hakkından
  /// fazla fotoğraflar bırakılır ve kullanıcıya söylenir.
  Future<List<XFile>> _limitPicked(List<XFile> picked, int limit) async {
    if (picked.length <= limit) return picked;
    if (mounted) {
      await DialogUtils.openInfo(
        context,
        title: _photoLimitTitle,
        message: '${MealModel.maxImagesReachedMessage}\n\nSeçtiğiniz '
            'fotoğraflardan ilk $limit tanesi gönderilecek.',
      );
    }
    return picked.take(limit).toList();
  }

  /// Seçilen öğün fotoğraflarını sıraya ekler: fotoğraflar listenin altında
  /// hemen görünür ve tek tek yüklenir (bkz. [PendingUpload]); ekran
  /// kilitlenmez.
  void _enqueueMealUploads(List<XFile> images, Meals meal) {
    if (images.isEmpty || !mounted) return;
    final ChatManager chat = context.read<ChatManager>();
    final MealManager mealManager =
        Provider.of<MealManager>(context, listen: false);
    // Yükleme sayfa kapandıktan sonra da sürer (ve yeniden denenir): yalnızca
    // gerekenler tutulur, sayfa bellekte kalmaz.
    final String uid = _currentUid;

    chat.enqueueUploads([
      for (final XFile image in images)
        PendingUpload(
          chatId: _chatId,
          image: image,
          meal: meal,
          runner: (upload) =>
              mealManager.uploadChatMealPhoto(upload, userId: uid),
        ),
    ]);
    _showLatest();
  }

  /// Öğün fotoğrafı yükleme akışı: öğün seçimi → öğünün kalan fotoğraf
  /// hakkı (seçtirmeden önce) → kaynak → fotoğraf(lar) → sıraya ekleme.
  /// Galeriden öğünün kalan hakkı kadar fotoğraf birden seçilebilir.
  Future<void> _startMealUploadFlow() async {
    final Meals? meal = await _chooseMeal();
    if (meal == null) {
      return;
    }

    final int slotsLeft = await _mealImageSlotsLeft(meal);
    if (slotsLeft <= 0) {
      return;
    }

    final ImageSource? source = await _chooseSource();
    if (source == null) {
      return;
    }

    final List<XFile> picked = await _limitPicked(
      await _pickImages(source, limit: slotsLeft),
      slotsLeft,
    );
    _enqueueMealUploads(picked, meal);
  }

  /// Öğüne bugün daha kaç fotoğraf eklenebilir ([MealModel.maxImages]).
  /// Sırada bekleyen ya da yüklenen aynı öğün fotoğrafları da hak sayılır:
  /// kayıtta henüz görünmeseler de yüklenecekler. Hak kalmadıysa uyarı
  /// gösterip 0 döner; kullanıcı fotoğraf seçip yüklemeyi beklemeden öğrenir.
  /// Okunamazsa sınır sayılır: yükleme sırasında [MealManager.uploadMealImg]
  /// sınırı yine uygular.
  Future<int> _mealImageSlotsLeft(Meals meal) async {
    if (!mounted) return 0;
    final mealManager = Provider.of<MealManager>(context, listen: false);
    final ChatManager chat = context.read<ChatManager>();

    int slotsLeft;
    try {
      slotsLeft = await mealManager.mealImageSlotsLeft(
        userId: _currentUid,
        meal: meal,
      );
    } catch (e) {
      slotsLeft = MealModel.maxImages;
    }
    final DateTime now = DateTime.now();
    slotsLeft -= chat
        .pendingUploadsOf(_chatId)
        .where((upload) =>
            upload.meal == meal &&
            upload.holdsMealSlot &&
            DateFormatter.isSameDay(upload.createdAt, now))
        .length;
    if (slotsLeft > 0) return slotsLeft;

    if (!mounted) return 0;
    await _showMealImageLimitDialog();
    return 0;
  }

  Future<void> _showMealImageLimitDialog() {
    return DialogUtils.openInfo(
      context,
      title: MealModel.maxImagesReachedTitle,
      message: MealModel.maxImagesReachedMessage,
    );
  }

  /// Show a modal bottom sheet for meal type selection.
  ///
  /// Öğünler danışanın bugünkü diyetindeki saatleriyle listelenir ("Öğle
  /// (12:30)", "Ara (15:30)"; saat diyette yoksa "-"): birden çok ara öğünü
  /// olan danışan doğru olanı saatinden seçer, fotoğraf o öğüne kaydedilir ve
  /// o öğünün hatırlatması iptal olur. Seçenekler okunurken sayfa içinde
  /// yükleniyor gösterilir.
  ///
  /// Returns the selected Meals enum value, or null if cancelled.
  Future<Meals?> _chooseMeal() async {
    _mealChoicesFuture ??= _loadMealChoices();

    return showModalBottomSheet<Meals>(
      context: context,
      builder: (ctx) {
        return SafeArea(
          child: FutureBuilder<List<({Meals meal, String label})>>(
            future: _mealChoicesFuture,
            builder: (context, snapshot) {
              final List<({Meals meal, String label})>? choices = snapshot.data;

              return ListView(
                shrinkWrap: true,
                children: [
                  const ListTile(
                    title: Text('Öğün Seçin', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                  if (choices == null)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else
                    for (final ({Meals meal, String label}) choice in choices)
                      ListTile(
                        title: Text(choice.label),
                        onTap: () {
                          Navigator.of(ctx).pop(choice.meal);
                        },
                      ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  /// Diyeti olmayan danışanın seçicideki öğünleri. Saat gösterilemediği için
  /// ara öğünler tek "Ara" seçeneğinde toplanır: saatsiz üç "Ara" birbirinden
  /// ayırt edilemezdi.
  static const List<Meals> _mealsWithoutDiet = [
    Meals.br,
    Meals.firstmid,
    Meals.lunch,
    Meals.dinner,
  ];

  /// Öğün seçicinin seçenekleri: danışanın bugünkü diyet menüsündeki öğünler,
  /// "Planım"daki sıra ve saatlerle ("Öğle (12:30)", "Ara (15:30)"); en sonda
  /// "Diğer". Saat her zaman diyetten gelir; diyette yazılı değilse "-"
  /// görünür, varsayılan saat uydurulmaz.
  ///
  /// Diyet yoksa ya da okunamazsa öğünler saatsiz listelenir ("Öğle (-)"):
  /// danışanın bir diyeti olmadığı anlaşılır ve seçici yine boş kalmaz.
  Future<List<({Meals meal, String label})>> _loadMealChoices() async {
    final DietProvider dietProvider =
        Provider.of<DietProvider>(context, listen: false);

    DietMenu menu = const DietMenu.empty();
    try {
      final DietDocument? diet =
          await dietProvider.fetchLatestDietDocument(_currentUid);
      menu = DietMenu.forDate(
        weekday: DietMenu.fromSubtitles(diet?.subtitles),
        weekend: DietMenu.fromSubtitles(diet?.weekendSubtitles),
        date: DateTime.now(),
      );
    } catch (e) {
      // Diyet okunamazsa diyetsiz seçenekler gösterilir.
    }

    final List<Meals> meals = menu.mealsWithContent.isNotEmpty
        ? menu.mealsWithContent
        : _mealsWithoutDiet;

    return [
      for (final Meals meal in meals)
        (
          meal: meal,
          label: '${meal.displayLabel} (${formatMealTime(menu.timeOf(meal))})',
        ),
      (meal: Meals.none, label: Meals.none.displayLabel),
    ];
  }

  /// Show a dialog for image source selection (gallery or camera).
  /// Masaüstünde kamera olmadığı için doğrudan galeri (dosya seçici) açılır.
  ///
  /// Returns the selected ImageSource, or null if cancelled.
  Future<ImageSource?> _chooseSource() async {
    if (_isDesktopPlatform) return ImageSource.gallery;
    return showDialog<ImageSource>(
      context: context,
      builder: (_) => AlertDialog(
        scrollable: true,
        title: const Text('Kaynak'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InlineNote(
              icon: Icons.lock_outline,
              text: _galleryPrivacyNote,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 16),
            const Text('Görsel kaynağını seçin.'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context, ImageSource.gallery);
            },
            child: const Text('Galeri'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context, ImageSource.camera);
            },
            child: const Text('Kamera'),
          ),
        ],
      ),
    );
  }

  /// Sohbeti hedef mesajda açmak için mesaj penceresini yükler (bkz.
  /// [ChatManager.openFocusWindow]). Açılamazsa sohbet en yeni mesajdan açılır
  /// ve nedeni kullanıcıya söylenir.
  Future<void> _openFocusWindow() async {
    final String? targetId = _focusMessageId;
    if (targetId == null) return;

    final FocusWindow window;
    try {
      window = await _chatManager.openFocusWindow(_chatId, targetId);
    } catch (e) {
      if (!mounted || !_focusActive || _focusMessageId != targetId) return;
      _showFocusUnavailable(_focusErrorText);
      return;
    }
    // Bu arada odaktan çıkıldıysa (ör. mesaj gönderildi) ya da başka bir
    // mesaja gidildiyse bu pencereye gerek yok.
    if (!mounted || !_focusActive || _focusMessageId != targetId) return;

    final Stream<List<MessageData>>? messages = window.messages;
    if (messages == null) {
      _showFocusUnavailable(window.failure == FocusWindowFailure.tooOld
          ? _focusTooOldText
          : _focusNotFoundText);
      return;
    }

    setState(() {
      _messagesStream = messages;
      _liveAnchored = true;
      _olderMessages = window.olderMessages;
      _reachedStart =
          window.olderMessages.length < ChatManager.focusWindowOlderCount;
    });
  }

  /// Hedef mesaja gidilemedi: sohbet en yeni mesajdan açılır ve nedeni kısa
  /// bir bilgi şeridiyle söylenir.
  void _showFocusUnavailable(String message) {
    _leaveFocus();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  /// Sohbeti [messageId] mesajında yeniden açar (bkz. [_openFocusWindow]):
  /// yanıttaki alıntıya ya da galerideki bir fotoğrafa dokununca. Mesaj
  /// yüklü olmasa da (eski sayfalarda) bulunur ve vurgulanır.
  ///
  /// Mesaj zaten yüklüyse (canlı listede ya da eski sayfalarda) sorgu
  /// yapılmaz: liste yerinde o mesaja odaklanır. Canlı akışın alt ucu
  /// sabitlenir ki yeni mesajlar gelince hedef listeden düşmesin.
  void _focusOn(String messageId) {
    if (!mounted) return;
    _showJumpToLatest.value = false;
    final bool loaded =
        _liveMessages.any((message) => message.id == messageId) ||
            _olderMessages.any((message) => message.id == messageId);
    setState(() {
      _focusMessageId = messageId;
      _focusActive = true;
      _focusRevealStarted = false;
      if (loaded) {
        _anchorLiveMessages();
      } else {
        _resetPaging();
      }
    });
    if (!loaded) _openFocusWindow();
  }

  /// Canlı akışın alt ucunu listedeki en eski canlı mesaja sabitler
  /// ([ChatManager.messagesSinceStream]): yeni mesaj geldikçe liste büyür,
  /// hiçbir mesaj listeden düşmez. Zaten sabitse bir şey yapmaz.
  void _anchorLiveMessages() {
    if (_liveAnchored || _liveMessages.isEmpty) return;
    final MessageData oldestLive = _liveMessages.last;
    final Timestamp? cursor =
        oldestLive.createdAt ?? oldestLive.clientCreatedAt;
    if (cursor == null) return;
    _liveAnchored = true;
    _messagesStream = _chatManager.messagesSinceStream(_chatId, cursor);
  }

  /// Odaklı düzenden çıkar: liste son mesajlarla, en yeni mesajdan başlar.
  void _leaveFocus() {
    _showJumpToLatest.value = false;
    setState(() {
      _focusActive = false;
      _resetPaging();
      _messagesStream = _chatManager.messagesStreamFor(_chatId);
    });
  }

  /// Eski sayfaları bırakır; sohbet yeniden son mesajlarla başlar.
  void _resetPaging() {
    _pagingGeneration++;
    _olderMessages = const [];
    _liveAnchored = false;
    _loadingOlder = false;
    _olderLoadFailed = false;
    _olderOffline = false;
    _reachedStart = false;
  }

  /// Sohbetin başı listede mi. Canlı akış sabitlenmemişken yalnızca son
  /// [ChatManager.messagesPageSize] mesaj dinlenir; yeni mesajlarla liste
  /// dolunca en eski mesaj listeden düşer ve baş artık listede değildir.
  bool get _atHistoryStart =>
      _reachedStart &&
      (_liveAnchored || _liveMessages.length < ChatManager.messagesPageSize);

  /// Liste en üste yaklaşınca bir sonraki eski sayfayı ister. Kaydırma ya da
  /// ölçü bildirimi sırasında çağrılır; durum değişikliği hemen ardından
  /// yapılır.
  void _requestOlderMessages() {
    if (_loadingOlder ||
        _atHistoryStart ||
        _olderLoadFailed ||
        _liveMessages.isEmpty) {
      return;
    }
    Future<void>.microtask(_loadOlderMessages);
  }

  /// Eski mesajların bir sonraki sayfasını yükler ve listenin altına (en
  /// üste) ekler.
  ///
  /// İlk sayfada canlı akışın alt ucu, o an listedeki en eski mesaja
  /// sabitlenir ([_anchorLiveMessages]): yeni mesaj geldikçe canlı liste
  /// büyür, eski sayfalarla arasında boşluk kalmaz. Sayfa sunucudan okunur;
  /// çevrimdışıyken cihazdaki önbellekten gelir, önbellekte daha eskisi
  /// yoksa en üstte bağlantı notu ve "Tekrar dene" görünür.
  Future<void> _loadOlderMessages() async {
    if (!mounted ||
        _loadingOlder ||
        _atHistoryStart ||
        _olderLoadFailed ||
        _liveMessages.isEmpty) {
      return;
    }

    // Son mesajlar tek sayfaya sığdıysa daha eskisi yoktur.
    if (!_liveAnchored &&
        _liveMessages.length < ChatManager.messagesPageSize) {
      setState(() => _reachedStart = true);
      return;
    }

    final MessageData oldest =
        _olderMessages.isNotEmpty ? _olderMessages.last : _liveMessages.last;
    final Timestamp? cursor = oldest.createdAt ?? oldest.clientCreatedAt;
    if (cursor == null) return;

    final int generation = _pagingGeneration;
    setState(() {
      _loadingOlder = true;
      _anchorLiveMessages();
    });

    try {
      final ({List<MessageData> messages, bool fromCache}) page =
          await _chatManager.fetchOlderPage(_chatId, cursor);
      if (!mounted || generation != _pagingGeneration) return;
      final bool shortPage =
          page.messages.length < ChatManager.messagesPageSize;
      setState(() {
        _olderMessages = [..._olderMessages, ...page.messages];
        if (page.fromCache) {
          // Önbellek eksik olabilir: kısa sayfa sohbetin başı sayılmaz.
          _olderOffline = shortPage;
          _olderLoadFailed = shortPage;
        } else {
          _reachedStart = shortPage;
        }
        _loadingOlder = false;
      });
    } catch (e) {
      if (!mounted || generation != _pagingGeneration) return;
      setState(() {
        _loadingOlder = false;
        _olderLoadFailed = true;
      });
    }
  }

  void _retryOlderMessages() {
    setState(() {
      _olderLoadFailed = false;
      _olderOffline = false;
    });
    _loadOlderMessages();
  }

  /// Eski sayfalar canlı dinlenmez: üzerinde işlem yapılan mesaj (ifade,
  /// fotoğraf silme) yeniden okunup listede güncellenir. Canlı listedeki
  /// mesajlar zaten kendiliğinden güncellenir.
  Future<void> _refreshOlderMessage(String messageId) async {
    if (!_olderMessages.any((message) => message.id == messageId)) return;

    final int generation = _pagingGeneration;
    final MessageData? fresh;
    try {
      fresh = await _chatManager.fetchMessage(_chatId, messageId);
    } catch (e) {
      return;
    }
    if (fresh == null || !mounted || generation != _pagingGeneration) return;

    final int index =
        _olderMessages.indexWhere((message) => message.id == messageId);
    if (index < 0) return;
    setState(() {
      _olderMessages = [..._olderMessages]..[index] = fresh!;
    });
  }

  /// Listenin en üstündeki satır: eski mesajlar yüklenirken gösterge,
  /// yüklenemediyse "Tekrar dene", sohbetin başına gelindiyse küçük bir not.
  Widget? _buildHistoryEdge() {
    if (_loadingOlder) return const HistoryEdge.loading();
    if (_olderLoadFailed) {
      return HistoryEdge.retry(
        text: '${_olderOffline ? _olderOfflineText : _olderLoadErrorText} '
            '$_retryLabel',
        onRetry: _retryOlderMessages,
      );
    }
    if (_atHistoryStart) return const HistoryEdge.note(_historyStartText);
    return null;
  }

  /// İlk çizimden sonra hedef mesajı ortalamayı bir kez planlar.
  void _scheduleFocusReveal() {
    if (_focusRevealStarted) return;

    _focusRevealStarted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _revealFocusedMessage();
    });
  }

  /// Hedef mesajı ekranın ortasına getirir ve kısa süre vurgular.
  ///
  /// Mesaj, sıfır noktasına oturan sliver'ın ilk çocuğu olduğu için ilk karede
  /// zaten kuruludur ve ekranın alt kenarında durur; buradaki hareket onu
  /// ortaya alır.
  Future<void> _revealFocusedMessage() async {
    for (int attempt = 0; attempt < _maxFocusRevealAttempts; attempt++) {
      final BuildContext? bubbleContext = _focusMessageKey.currentContext;
      if (bubbleContext != null && bubbleContext.mounted) {
        await Scrollable.ensureVisible(
          bubbleContext,
          alignment: _focusAlignment,
          duration: _focusRevealDuration,
          curve: Curves.easeOut,
        );
        await _flashFocusHighlight();
        return;
      }

      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
  }

  /// Hedef mesajı kısa süre vurgular; kullanıcı hangi mesaja geldiğini görsün.
  Future<void> _flashFocusHighlight() async {
    if (!mounted) return;
    _focusHighlighted.value = true;

    await Future<void>.delayed(_focusHighlightDuration);
    if (!mounted) return;
    _focusHighlighted.value = false;
  }

  /// Liste kaydırıldığında ya da ölçüleri değiştiğinde (ilk yerleşim, yeni
  /// mesaj) en yeni mesajın ekranda olup olmadığına bakar: ekrandaysa bekleyen
  /// okundu işaretini koyar, odaklı düzende değilse "En yeniye git" düğmesini
  /// gösterir.
  ///
  /// Liste ters (reverse) olduğundan en yeni mesaj kaydırma aralığının alt
  /// ucundadır ([ScrollMetrics.minScrollExtent]); odaklı düzende bu uç
  /// negatiftir, normal düzende sıfır.
  bool _onListMetrics(
    ScrollMetrics metrics,
    int depth, {
    required bool focusLayout,
  }) {
    if (depth != 0) return false;

    final bool atLatest =
        metrics.pixels <= metrics.minScrollExtent + _latestTolerance;
    _atLatest = atLatest;

    // Ters listede en eski mesaj kaydırma aralığının üst ucunda.
    if (metrics.maxScrollExtent - metrics.pixels <= _loadOlderThreshold) {
      _requestOlderMessages();
    }
    if (atLatest && _markReadPending && _appInForeground) {
      _markReadPending = false;
      _unreadCount.value = 0;
      _markChatAsRead();
    }
    // Odaklı düzende en yeni mesaj ekranda değilse; normal düzende kullanıcı
    // biraz yukarı kaydırınca ya da en yenide değilken okunmamış mesaj
    // geldiyse (yeni mesaj görünür alanın altında kalır).
    _showJumpToLatest.value = focusLayout
        ? !atLatest
        : metrics.pixels > metrics.minScrollExtent + _jumpButtonThreshold ||
            (!atLatest && _unreadCount.value > 0);
    return false;
  }

  /// Listeyi en yeni mesajın ekranda olup olmadığını izleyen dinleyicilerle
  /// sarar. Ölçü bildirimi ilk yerleşimde ve yeni mesaj eklenince, kaydırma
  /// bildirimi kullanıcı kaydırdıkça gelir.
  Widget _trackLatest(Widget list, {required bool focusLayout}) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) => _onListMetrics(
        notification.metrics,
        notification.depth,
        focusLayout: focusLayout,
      ),
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) => _onListMetrics(
          notification.metrics,
          notification.depth,
          focusLayout: focusLayout,
        ),
        child: list,
      ),
    );
  }

  /// "En yeniye git": odaklı düzendeyse normal düzene döner (liste en
  /// yeniden başlar), normal düzende en yeni mesaja kaydırır; okundu işareti
  /// orada konur.
  void _jumpToLatest() => _showLatest();

  /// Sohbet açıkken bu sohbetin bildirimine basıldı (bkz.
  /// [FcmService.openChat]): bildirim bir mesajı gösteriyorsa (ifade) o
  /// mesaja, göstermiyorsa (yeni mesaj) en yeni mesaja gidilir.
  void _openFromNotification(String? messageId) {
    if (!mounted) return;
    if (messageId == null) {
      _showLatest();
    } else {
      _focusOn(messageId);
    }
  }

  /// Kullanıcının az önce gönderdiği mesaj ekranda görünsün: odaklı düzendeyse
  /// normal düzene geçilir, normal düzende en yeni mesaja kaydırılır.
  void _showLatest() {
    if (_focusActive) {
      _leaveFocus();
      return;
    }
    _scrollToLatest();
  }

  /// Listeyi en yeni mesaja kaydırır (ters listede kaydırma aralığının alt
  /// ucu).
  void _scrollToLatest() {
    if (!_scrollController.hasClients) return;
    final ScrollPosition position = _scrollController.positions.last;
    if (position.pixels <= position.minScrollExtent) return;
    position.animateTo(
      position.minScrollExtent,
      duration: _scrollToLatestDuration,
      curve: Curves.easeOut,
    );
  }

  /// Liste her yenilendiğinde yeni gelen mesajlara bakar.
  ///
  /// İlk liste gelince (odaklı açılış değilse) sohbet okunmuş işaretlenir:
  /// işaret listedeki mesajlardan sonra yazıldığı için açılış anında gelen
  /// bir mesaj da okunmuş sayılır. Sonra gelen mesajlar aşağıdaki gibi
  /// işaretlenir; çıkarken ayrıca işaret yazılmaz.
  ///
  /// Kullanıcı en yeni mesajdaysa yeni mesaj ekrandadır: sohbet okunmuş
  /// sayılır (sohbet açıkken gelen mesaj okunmamış rozeti bırakmaz); odaklı
  /// düzende yeni mesajlar görünür alanın altına eklendiği için liste onları
  /// gösterecek kadar kayar. Kullanıcı eski mesajlardaysa okundu işareti en
  /// yeniye inince konur; karşı taraftan gelenler "En yeniye git"
  /// rozetindeki sayıya eklenir ve düğme (normal düzende de) görünür.
  void _noteNewMessages(List<MessageData> items, {required bool focusLayout}) {
    final bool firstList = !_messagesShown;
    _messagesShown = true;
    final String? previous = _newestMessageId;
    _newestMessageId = items.isEmpty ? null : items.first.id;
    if (firstList) {
      if (!_markReadPending) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _markIncomingSeen();
        });
      }
      return;
    }

    // Liste boştuysa (yeni sohbet) gelen her mesaj yenidir.
    final int previousIndex = previous == null
        ? items.length
        : items.indexWhere((message) => message.id == previous);
    if (previousIndex <= 0) return;

    final int incoming = items
        .take(previousIndex)
        .where((message) => message.senderId != _currentUid)
        .length;
    final bool atLatest = _atLatest;

    // Liste bu karede yerleşince uygulanır: yeni mesajın yeri ancak o zaman
    // bellidir; bildirim de çizim sırasında değil sonrasında yapılmalı.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (atLatest) {
        if (focusLayout) _scrollToLatest();
        if (incoming > 0) _markIncomingSeen();
      } else if (incoming > 0) {
        _markReadPending = true;
        _unreadCount.value += incoming;
        _showJumpToLatest.value = true;
      }
    });
  }

  /// En yeni mesajdayken gelen mesaj görüldü: uygulama ön plandaysa sohbet
  /// okunmuş işaretlenir; arka plandaysa işaret, uygulamaya dönülünce konur.
  void _markIncomingSeen() {
    if (_appInForeground) {
      _markChatAsRead();
    } else {
      _markReadPending = true;
    }
  }

  /// Yazılan metni gönderir. Kutu hemen boşalır ve mesaj yerelde hemen
  /// listeye düşer (bkz. [ChatManager.sendTextTo]); ekranda görünsün diye en
  /// yeni mesaja inilir. Sunucu reddederse metin kutuya geri konur.
  Future<void> _sendText() async {
    final String text = _messageController.text.trim();
    if (text.isEmpty) return;

    final ChatManager chat = context.read<ChatManager>();
    final MessageData? replyTarget = _replyTarget.value;
    _messageController.clear();
    _replyTarget.value = null;

    final Future<void> sending = chat.sendTextTo(
      _chatId,
      text,
      replyTo: replyTarget == null ? null : MessageReply.of(replyTarget),
    );
    _showLatest();
    // Masaüstünde gönderdikten sonra yazmaya devam edebilmek için odak kutuya
    // döner (kutu odakta değilken gönder düğmesine basıldıysa da).
    if (_isDesktopPlatform) _inputFocusNode.requestFocus();

    try {
      await sending;
    } catch (e) {
      if (!mounted) return;
      // Bu arada yeni bir şey yazılmadıysa gönderilemeyen metin (ve yanıtı)
      // geri gelir.
      if (_messageController.text.isEmpty) {
        _messageController.text = text;
        _replyTarget.value ??= replyTarget;
      }
      DialogUtils.openError(
        context,
        title: _sendErrorTitle,
        message: _sendErrorText,
      );
    }
  }

  /// Danışanın kendi gönderdiği öğün fotoğrafını onay alarak siler.
  ///
  /// Fotoğraf öğün kaydından (Öğün Fotoğrafları, Görseller sekmesi, "Planım")
  /// ve Storage'dan kalkar; sohbetteki mesaj "fotoğraf silindi" notuna döner
  /// (bkz. [MealManager.deleteChatMealPhoto]). Yüklemeyle iptal olan o günkü
  /// öğün hatırlatması fotoğraf silinince geri kurulmaz.
  Future<void> _confirmAndDeleteMealPhoto(MessageData message) async {
    final String? imageUrl = message.imageUrl;
    if (imageUrl == null) return;

    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final MealManager mealManager =
        Provider.of<MealManager>(context, listen: false);

    final bool confirmed = await DialogUtils.openConfirm(
      context,
      title: _deletePhotoTitle,
      message: _deletePhotoConfirmText,
      confirmText: _deletePhotoConfirmLabel,
      cancelText: _deletePhotoCancelLabel,
    );
    if (!confirmed) return;

    LoadingDialog? loading;
    if (mounted) {
      loading = DialogUtils.openLoading(context, message: _deletingPhotoText);
    }

    try {
      await mealManager.deleteChatMealPhoto(
        userId: _currentUid,
        imageUrl: imageUrl,
        fallbackMeal: message.photoMeal,
        fallbackDate: (message.clientCreatedAt ?? message.createdAt)?.toDate(),
      );
      _refreshOlderMessage(message.id);

      loading?.close();

      messenger.showSnackBar(
        const SnackBar(content: Text(_photoDeletedText)),
      );
    } catch (e) {
      loading?.close();

      if (!mounted) return;
      await DialogUtils.openError(
        context,
        title: _uploadErrorTitle,
        message: _deletePhotoErrorText,
      );
    }
  }

  /// Toggle the current viewer's reaction on [message].
  ///
  /// Tapping the same reaction the viewer already left removes it; otherwise
  /// the reaction is set/replaced. A Cloud Function then notifies the other
  /// party that a reaction was left on their message: the office is notified
  /// for a client's reaction, the client for the office's.
  Future<void> _handleToggleReaction(MessageData message, String emoji) async {
    try {
      await _toggleReaction(message, emoji, message.reactions[_currentUid]);
    } catch (e) {
      if (!mounted) return;
      DialogUtils.openError(
        context,
        title: 'İfade Bırakılamadı',
        message: 'İfade kaydedilemedi. Lütfen tekrar deneyin.',
      );
    }
  }

  /// [message]'a [emoji] ifadesini bırakır; [currentEmoji] bakanın o anki
  /// ifadesidir, aynıysa ifade kaldırılır. Hata çağırana iletilir.
  Future<void> _toggleReaction(
    MessageData message,
    String emoji,
    String? currentEmoji,
  ) async {
    await _chatManager.toggleReaction(
      _chatId,
      message.id,
      emoji,
      currentEmoji: currentEmoji,
    );
    _refreshOlderMessage(message.id);
  }

  /// İfade rozetine dokunma yalnızca admin'de: kendi ifadesini kaldırır.
  void Function(MessageData message)? get _ownReactionTapHandler =>
      _isOfficeSide ? _confirmRemoveOwnReaction : null;

  /// Admin kendi bıraktığı ifadenin rozetine dokundu: "İfade silinsin mi?"
  /// sorusuna "Evet" derse ifade kaldırılır, "Hayır" derse kalır.
  Future<void> _confirmRemoveOwnReaction(MessageData message) async {
    final String? emoji = message.reactions[_currentUid];
    if (emoji == null) return;
    if (!await confirmRemoveReaction(context, emoji) || !mounted) return;
    try {
      await _chatManager.removeReaction(_chatId, message.id);
      _refreshOlderMessage(message.id);
    } catch (e) {
      if (!mounted) return;
      DialogUtils.openError(
        context,
        title: _removeReactionErrorTitle,
        message: _removeReactionErrorText,
      );
    }
  }

  /// Mesaj menüsünde (uzun basma / sağ tık) seçilen işlem.
  void _handleMessageAction(MessageData message, MessageAction action) {
    if (!mounted) return;
    switch (action) {
      case MessageAction.reply:
        _replyTarget.value = message;
        _inputFocusNode.requestFocus();
      case MessageAction.copy:
        _copyMessage(message);
      case MessageAction.showInMealPhotos:
        _openInMealPhotos(message);
      case MessageAction.deletePhoto:
        _confirmAndDeleteMealPhoto(message);
    }
  }

  /// Mesajın menüsündeki işlemler (ifadeler ayrıca, bkz. [_buildMessageBubble]).
  List<MessageAction> _actionsFor(MessageData message) {
    final bool hasText = (message.text ?? '').isNotEmpty;
    return [
      MessageAction.reply,
      if (hasText && !message.isMealPhoto && !message.photoDeleted)
        MessageAction.copy,
      // Admin, danışanın öğün fotoğrafını Öğün Fotoğrafları'nda görebilir.
      if (_isOfficeSide && message.isMealPhoto && message.senderId == _chatId)
        MessageAction.showInMealPhotos,
      // Danışan sohbetten yüklediği öğün fotoğrafını silebilir.
      if (!_isOfficeSide &&
          message.senderId == _currentUid &&
          message.isMealPhoto)
        MessageAction.deletePhoto,
    ];
  }

  /// Mesajın metnini panoya kopyalar; ayrıca bilgi gösterilmez.
  void _copyMessage(MessageData message) {
    Clipboard.setData(
      ClipboardData(text: Meals.chatTextForDisplay(message.text ?? '')),
    );
  }

  /// Alıntılarda mesajın sahibinin adı: kendi mesajı "Siz", ofisin mesajı
  /// danışana diyetisyenin adıyla, admin'e "Diyetisyen"; danışanın mesajı
  /// danışanın adıyla.
  String _senderLabel(String senderId) {
    if (senderId == _currentUid) return _youLabel;
    if (ChatManager.isOfficeSide(senderId, _chatId)) {
      return _isOfficeSide
          ? _officeLabel
          : PushNotificationReference.chatAdminToUserTitle;
    }
    return _clientName ?? _clientFallbackLabel;
  }

  /// Fotoğrafı tam ekranda açar: önce küçük görsel görünür, orijinal iner.
  /// Altında admin danışanın fotoğrafına ifade bırakabilir; danışan kendi
  /// öğün fotoğrafını sağ üstteki "Fotoğrafı Sil" ile silebilir
  /// (görüntüleyici kapanır, silme onayı sorulur).
  Future<void> _openPhoto(MessageData message) async {
    final String? imageUrl = message.imageUrl;
    if (imageUrl == null) return;

    final Meals? meal = message.isMealPhoto ? message.photoMeal : null;
    final DateTime? sentAt = message.sentAt;
    final bool canReact = _isOfficeSide && _canReactTo(message);
    final bool canDelete =
        _actionsFor(message).contains(MessageAction.deletePhoto);

    WidgetBuilder? bottomBar;
    if (canReact) {
      bottomBar = (_) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Center(
              child: LiveReactionRow(
                currentEmoji: message.reactions[_currentUid],
                errorText: _viewerReactErrorText,
                onReact: (emoji, current) =>
                    _toggleReaction(message, emoji, current),
              ),
            ),
          );
    }
    // Dolu zeminli düğme: fotoğrafın üstünde her renkte okunur.
    final WidgetBuilder? deleteAction = canDelete
        ? (viewerContext) {
            final ColorScheme colors = Theme.of(viewerContext).colorScheme;
            return FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onError,
              ),
              icon: Icon(MessageAction.deletePhoto.icon),
              label: Text(MessageAction.deletePhoto.label),
              onPressed: () =>
                  Navigator.of(viewerContext).pop(MessageAction.deletePhoto),
            );
          }
        : null;

    final MessageAction? action = await showFullScreenImage<MessageAction>(
      context,
      imageUrl: imageUrl,
      thumbUrl: message.thumbUrl,
      title: [
        if (meal != null) meal.displayLabel,
        if (sentAt != null) DateFormatter.formatLongDateTime(sentAt),
      ].join(' · '),
      topActionBuilder: deleteAction,
      bottomBarBuilder: bottomBar,
    );
    if (action == MessageAction.deletePhoto && mounted) {
      await _confirmAndDeleteMealPhoto(message);
    }
  }

  /// Admin: danışanın öğün fotoğrafını Öğün Fotoğrafları'nda, fotoğrafın
  /// günüyle ve danışana süzülmüş olarak açar; fotoğraf vurgulanır. Orada bu
  /// danışanın bir fotoğrafı için "Sohbette göster" seçilirse sayfa kapanır
  /// ve sohbet o mesaja gider (yeni bir sohbet sayfası açılmaz).
  Future<void> _openInMealPhotos(MessageData message) async {
    final String? imageUrl = message.imageUrl;
    if (imageUrl == null) return;

    final MealManager mealManager =
        Provider.of<MealManager>(context, listen: false);
    final DateTime day = mealManager.mealPhotoLocation(_chatId, imageUrl)?.date ??
        message.sentAt ??
        DateTime.now();
    final String? messageId = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => AdminMealPhotosPage(
          initialDay: day,
          focusUserId: _chatId,
          focusImageUrl: imageUrl,
          returnToChatUserId: _chatId,
        ),
      ),
    );
    if (messageId == null || !mounted) return;
    _focusOn(messageId);
  }

  @override
  Widget build(BuildContext context) {
    final bool dietPanelShown =
        _showsUserTitle && _dietPanelOpen && _dietPanelFits(context);
    final double dietPanelWidth = (MediaQuery.sizeOf(context).width *
            _dietPanelWidthFactor)
        .clamp(_dietPanelMinWidth, _dietPanelMaxWidth);
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        // Başlığa dokununca sohbette yüklenen fotoğrafların galerisi açılır:
        // admin danışanın adına, danışan diyetisyenin adına dokunur.
        title: _opensGalleryFromTitle
            ? _buildGalleryTitle(
                _showsUserTitle
                    ? _buildUserNameTitle()
                    : const Text(
                        PushNotificationReference.chatAdminToUserTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
              )
            : const Text(PushNotificationReference.chatAdminToUserTitle),
        actions: [
          if (_showsUserTitle)
            LabeledActionButton(
              icon: Icons.restaurant_menu_rounded,
              label: _dietLabel,
              tooltip: dietPanelShown ? _hideDietTooltip : _showDietTooltip,
              backgroundColor: Colors.white,
              foregroundColor: Colors.deepPurple,
              onPressed: _toggleDiet,
            ),
          // Silme gibi geri alınamayan işlem menüde durur: başlıkta
          // yanlışlıkla basılmasın. Silmeden önce onay alınır.
          if (_isOfficeSide)
            PopupMenuButton<_ChatMenuAction>(
              tooltip: _chatMenuTooltip,
              onSelected: (action) {
                switch (action) {
                  case _ChatMenuAction.deleteChat:
                    _confirmAndDeleteChat();
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem<_ChatMenuAction>(
                  value: _ChatMenuAction.deleteChat,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.delete_outline,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    title: Text(
                      _deleteChatLabel,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _buildConversation()),
          if (dietPanelShown) ...[
            const VerticalDivider(width: 1),
            SizedBox(
              width: dietPanelWidth,
              child: ChatDietPanel(
                userId: _chatId,
                onClose: () => setState(() => _dietPanelOpen = false),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildConversation() {
    return Column(
      children: [
        // Messages list - uses cached stream, doesn't rebuild on ChatManager
        // changes; yalnızca bekleyen yüklemeler değişince yeniden çizilir.
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Selector<ChatManager, List<PendingUpload>>(
                selector: (_, chat) => chat.pendingUploadsOf(_chatId),
                builder: (context, pending, _) =>
                    StreamBuilder<List<MessageData>>(
                  stream: _messagesStream,
                  builder: (context, snap) {
                    // Akış değişince (ör. odaktan çıkınca) eldeki liste
                    // yenisi gelene kadar ekranda kalır; yalnızca hiç veri
                    // yokken yükleniyor gösterilir.
                    final List<MessageData>? data = snap.data;
                    if (data == null) {
                      if (snap.hasError) {
                        return const Center(
                          child: Text(_messagesLoadErrorText),
                        );
                      }
                      return const Center(child: CircularProgressIndicator());
                    }

                    _liveMessages = data;
                    final List<MessageData> items = _olderMessages.isEmpty
                        ? data
                        : [...data, ..._olderMessages];

                    if (items.isEmpty && pending.isEmpty) {
                      _noteNewMessages(items, focusLayout: false);
                      return const Center(child: Text('Henüz mesaj yok.'));
                    }

                    return _buildMessageList(items, pending);
                  },
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 12,
                child: _JumpToLatestButton(
                  visible: _showJumpToLatest,
                  unreadCount: _unreadCount,
                  onPressed: _jumpToLatest,
                ),
              ),
            ],
          ),
        ),

        _ChatInputRow(
          controller: _messageController,
          focusNode: _inputFocusNode,
          onSend: _sendText,
          // Ofis öğün yüklemez: öğün fotoğrafını sohbetin sahibi yükler.
          onMealUpload: _isOfficeSide ? null : _startMealUploadFlow,
          replyTarget: _replyTarget,
          replyLabelOf: (message) => _senderLabel(message.senderId),
        ),
      ],
    );
  }

  /// Mesaj listesi.
  ///
  /// Hedef mesaj yoksa -- ya da bulunamadıysa ya da "En yeniye git" veya bir
  /// gönderimle odaktan çıkıldıysa -- sohbet her zamanki gibi en yeni mesajdan
  /// açılır. Hedef varsa (odak penceresi onu hep kapsar) liste ikiye
  /// bölünür: hedef ve ondan eski mesajlar viewport'un sıfır noktasına oturan
  /// ("center") sliver'a, hedeften yeni mesajlar ise onun altına konur.
  /// Böylece aradaki mesajlar hiç kurulmadan doğrudan hedef mesaja açılır;
  /// liste yine tek parça gibi kaydırılır (yukarı eskiye, aşağı yeniye).
  ///
  /// Arka arkaya gönderilen aynı öğünün fotoğrafları tek albüm baloncuğunda
  /// toplanır (bkz. [_groupIntoRows]); liste satırlardan kurulur.
  Widget _buildMessageList(
    List<MessageData> items,
    List<PendingUpload> pending,
  ) {
    final List<_ChatRow> rows = _groupIntoRows(items);
    final String? focusMessageId = _focusActive ? _focusMessageId : null;
    final int targetIndex = focusMessageId == null
        ? -1
        : rows.indexWhere((row) => row.contains(focusMessageId));
    _noteNewMessages(items, focusLayout: targetIndex >= 0);

    // En üstteki satır (ters listede sonda): eski mesaj göstergesi ya da notu.
    final Widget? historyEdge = _buildHistoryEdge();
    final int edgeCount = historyEdge == null ? 0 : 1;
    final int pendingCount = pending.length;

    // Her satır kendi anahtarıyla kurulur; yeni mesaj gelince satırlar
    // listede yer değiştirir ama her biri kendi baloncuğunu korur. Anahtarsız
    // listede baloncuklar yerlerindeki yeni mesaja dönüşüyor, sağdaki/soldaki
    // hizası değiştiği için bütün sohbet yana kayıyordu.
    final Map<Key, int> rowIndexByKey = {
      for (int index = 0; index < rows.length; index++)
        rows[index].key: index,
    };
    final Map<Key, int> pendingIndexByKey = {
      for (int index = 0; index < pendingCount; index++)
        _pendingKey(pending[index]): index,
    };

    if (targetIndex < 0) {
      // Ters listede en altta (en yeni) bekleyen yüklemeler, sonra mesajlar.
      return _withScrollbar(_trackLatest(
        ListView.builder(
          controller: _scrollController,
          reverse: true, // Newest messages at bottom
          itemCount: pendingCount + rows.length + edgeCount,
          findChildIndexCallback: (key) {
            final int? row = rowIndexByKey[key];
            if (row != null) return pendingCount + row;
            final int? upload = pendingIndexByKey[key];
            return upload == null ? null : pendingCount - 1 - upload;
          },
          itemBuilder: (context, i) {
            if (i < pendingCount) {
              return _buildPendingBubble(
                pending,
                pendingCount - 1 - i,
                items,
              );
            }
            final int index = i - pendingCount;
            return index < rows.length
                ? _buildRow(rows, index)
                : historyEdge!;
          },
        ),
        focusLayout: false,
      ));
    }

    _scheduleFocusReveal();

    return _withScrollbar(_trackLatest(
      CustomScrollView(
        controller: _scrollController,
        reverse: true, // Newest messages at bottom
        center: _focusCenterKey,
        slivers: [
          // Hedeften yeni mesajlar ve en altta bekleyen yüklemeler: sıfır
          // noktasının altında, yeniye doğru.
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, i) => i < targetIndex
                  ? _buildRow(rows, targetIndex - 1 - i)
                  : _buildPendingBubble(pending, i - targetIndex, items),
              childCount: targetIndex + pendingCount,
              findChildIndexCallback: (key) {
                final int? row = rowIndexByKey[key];
                if (row != null) {
                  return row < targetIndex ? targetIndex - 1 - row : null;
                }
                final int? upload = pendingIndexByKey[key];
                return upload == null ? null : targetIndex + upload;
              },
            ),
          ),
          // Hedef ve ondan eski mesajlar: sıfır noktasından yukarı doğru.
          SliverList(
            key: _focusCenterKey,
            delegate: SliverChildBuilderDelegate(
              (context, i) => targetIndex + i < rows.length
                  ? _buildRow(rows, targetIndex + i)
                  : historyEdge!,
              childCount: rows.length - targetIndex + edgeCount,
              findChildIndexCallback: (key) {
                final int? row = rowIndexByKey[key];
                return row == null || row < targetIndex
                    ? null
                    : row - targetIndex;
              },
            ),
          ),
        ],
      ),
      focusLayout: true,
    ));
  }

  /// Uzun sohbette sağda kaydırma çubuğu: üstüne basılı tutup sürükleyerek
  /// sohbette hızlıca yukarı aşağı gidilir. Liste ile aynı kontrolcüyü
  /// kullanır. Masaüstünde varsayılan kaydırma çubuğu kapatılır; yoksa iki
  /// çubuk görünür.
  Widget _withScrollbar(Widget list) {
    return Scrollbar(
      controller: _scrollController,
      interactive: true,
      thickness: _scrollbarThickness,
      radius: const Radius.circular(_scrollbarThickness),
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: list,
      ),
    );
  }

  /// Bekleyen yükleme satırının anahtarı (mesaj satırlarınınkinden ayrı).
  static Key _pendingKey(PendingUpload upload) =>
      ValueKey<String>('pending:${upload.id}');

  /// Baloncukların genişlik sınırları; mesaj ve bekleyen yükleme baloncuğu
  /// aynı ölçüleri kullanır.
  _BubbleMetrics _bubbleMetrics() =>
      _BubbleMetrics.of(MediaQuery.sizeOf(context));

  /// Satırın gün ayırıcısı: listede kendisinden eski satır başka bir günse
  /// (ya da yüklü en eski satırsa) üstünde gün yazar.
  String? _dayLabelAbove(List<_ChatRow> rows, int index) {
    final DateTime day = rows[index].oldest.sentAt ?? DateTime.now();
    if (index + 1 < rows.length) {
      final DateTime older = rows[index + 1].newest.sentAt ?? DateTime.now();
      if (DateFormatter.isSameDay(day, older)) return null;
    }
    return DateFormatter.formatChatDayLabel(day);
  }

  /// Albümdeki iki fotoğraf arasında en fazla bu kadar süre olabilir.
  static const Duration _albumGap = Duration(minutes: 2);

  /// Albüm en az bu kadar fotoğrafla kurulur; daha azı tek tek görünür.
  static const int _albumMinPhotos = 4;

  /// Mesajları liste satırlarına ayırır (en yeni başta): aynı kişinin arka
  /// arkaya ([_albumGap] içinde, aynı gün) gönderdiği aynı öğünün
  /// fotoğrafları, 3'ten fazlaysa ([_albumMinPhotos]) tek satırda (albüm)
  /// toplanır; diğer her mesaj kendi satırındadır. Yanıt olan ya da
  /// fotoğrafı silinmiş mesaj albüme girmez.
  static List<_ChatRow> _groupIntoRows(List<MessageData> items) {
    final List<_ChatRow> rows = [];
    List<MessageData> group = [];

    void flush() {
      if (group.length >= _albumMinPhotos) {
        rows.add(_ChatRow(group));
      } else {
        for (final MessageData message in group) {
          rows.add(_ChatRow([message]));
        }
      }
    }

    for (final MessageData message in items) {
      if (group.isNotEmpty && _joinsAlbum(group, message)) {
        group.add(message);
        continue;
      }
      flush();
      group = [message];
    }
    flush();
    return rows;
  }

  /// [older], en yeni başta sıralı [group] albümüne katılabilir mi.
  static bool _joinsAlbum(List<MessageData> group, MessageData older) {
    final MessageData first = group.first;
    final MessageData last = group.last;
    if (!_isAlbumPhoto(first) || !_isAlbumPhoto(older)) return false;
    if (older.senderId != first.senderId ||
        older.photoMeal != first.photoMeal) {
      return false;
    }
    final DateTime newerAt = last.sentAt!;
    final DateTime olderAt = older.sentAt!;
    return DateFormatter.isSameDay(newerAt, olderAt) &&
        newerAt.difference(olderAt).abs() <= _albumGap;
  }

  static bool _isAlbumPhoto(MessageData message) =>
      message.isMealPhoto &&
      !message.photoDeleted &&
      message.replyTo == null &&
      message.photoMeal != null &&
      message.sentAt != null;

  /// Bekleyen yükleme baloncuğu ([pending] sıra sırasıyla, [index] yüklenme
  /// sırası). İlki, son mesaj başka bir gündeyse "Bugün" ayırıcısıyla
  /// başlar.
  Widget _buildPendingBubble(
    List<PendingUpload> pending,
    int index,
    List<MessageData> items,
  ) {
    final PendingUpload upload = pending[index];
    final ChatManager chat = context.read<ChatManager>();
    final DateTime now = DateTime.now();
    final DateTime? newest = items.isEmpty ? null : items.first.sentAt;
    final bool showToday =
        index == 0 && (newest == null || !DateFormatter.isSameDay(newest, now));

    final Widget bubble = PendingUploadBubble(
      key: ValueKey<String>(upload.id),
      upload: upload,
      photoSizeOf: _bubbleMetrics().photoSize,
      onDiscard: () => chat.discardUpload(upload),
      onRetry: () => chat.retryUpload(upload),
    );
    if (!showToday) {
      return KeyedSubtree(key: _pendingKey(upload), child: bubble);
    }

    return Column(
      key: _pendingKey(upload),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChatDateSeparator(label: DateFormatter.formatChatDayLabel(now)),
        bubble,
      ],
    );
  }

  /// Karşı tarafın mesajıysa ifade bırakılabilir. `_chatId` sohbet sahibinin
  /// (danışanın) UID'si: `senderId == _chatId` mesajın danışandan geldiğini,
  /// başka bir admin UID'si ofisten geldiğini gösterir. Kendi mesajına ifade
  /// bırakılamaz; fotoğrafı silinmiş mesaja da.
  bool _canReactTo(MessageData message) =>
      !message.photoDeleted &&
      (_isOfficeSide
          ? message.senderId == _chatId
          : ChatManager.isOfficeSide(message.senderId, _chatId));

  /// Tek bir satır: mesaj baloncuğu ya da albüm (gerekirse üstünde gün
  /// ayırıcısıyla); listenin iki biçimi de bunu kullanır.
  Widget _buildRow(List<_ChatRow> rows, int index) {
    final _ChatRow row = rows[index];

    Widget bubble({required bool highlighted}) {
      if (row.isAlbum) {
        return _AlbumBubble(
          messages: row.messages.reversed.toList(),
          isMe: row.newest.senderId == _currentUid,
          myUid: _currentUid,
          highlighted: highlighted,
          metrics: _bubbleMetrics(),
          canReactTo: _canReactTo,
          actionsFor: _actionsFor,
          onImageTap: _openPhoto,
          onToggleReaction: _handleToggleReaction,
          onAction: _handleMessageAction,
          onOwnReactionTap: _ownReactionTapHandler,
        );
      }

      final MessageData msg = row.newest;
      final MessageReply? reply = msg.replyTo;
      return _MessageBubble(
        message: msg,
        highlighted: highlighted,
        isMe: msg.senderId == _currentUid,
        myUid: _currentUid,
        canReact: _canReactTo(msg),
        actions: _actionsFor(msg),
        metrics: _bubbleMetrics(),
        replySenderLabel: reply == null ? null : _senderLabel(reply.senderId),
        onImageTap: _openPhoto,
        onToggleReaction: _handleToggleReaction,
        onAction: _handleMessageAction,
        onReplyTap: _focusOn,
        onOwnReactionTap: _ownReactionTapHandler,
      );
    }

    final String? focusMessageId = _focusActive ? _focusMessageId : null;
    final Widget body;
    if (focusMessageId == null || !row.contains(focusMessageId)) {
      body = bubble(highlighted: false);
    } else {
      // Anahtar yalnızca hedef satırda: ortalama bu anahtarla yapılır. Vurgu
      // yalnızca bu satırı yeniden çizer.
      body = ValueListenableBuilder<bool>(
        key: _focusMessageKey,
        valueListenable: _focusHighlighted,
        builder: (context, highlighted, _) => bubble(highlighted: highlighted),
      );
    }

    final String? dayLabel = _dayLabelAbove(rows, index);
    if (dayLabel == null) return KeyedSubtree(key: row.key, child: body);
    return Column(
      key: row.key,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChatDateSeparator(label: dayLabel),
        body,
      ],
    );
  }

  /// Tappable app bar title: [title] plus a small photo icon hinting that it
  /// opens the gallery of photos uploaded in this chat.
  Widget _buildGalleryTitle(Widget title) {
    return Tooltip(
      message: 'Yüklenen fotoğrafları gör',
      child: InkWell(
        onTap: _openUserMediaGallery,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: title),
              const SizedBox(width: 6),
              const Icon(Icons.photo_library_outlined, size: 18),
            ],
          ),
        ),
      ),
    );
  }

  /// Alttan açılan pencerelerin (galeri, diyet) ekran yüksekliğine oranı;
  /// üstte kalan şeride basılınca pencere kapanır.
  static const double _sheetHeightFactor = 0.9;

  bool _dietPanelFits(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= _dietPanelBreakpoint;

  void _toggleDiet() {
    if (_dietPanelFits(context)) {
      setState(() => _dietPanelOpen = !_dietPanelOpen);
      return;
    }
    _openDietSheet();
  }

  Future<void> _openDietSheet() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) => FractionallySizedBox(
        heightFactor: _sheetHeightFactor,
        child: ChatDietPanel(
          userId: _chatId,
          onClose: () => DialogUtils.closeOwnRoute(sheetContext),
        ),
      ),
    );
  }

  /// Open the gallery listing every photo uploaded in this chat. Galeri
  /// alttan açılan bir pencerededir: dışına basılınca ya da aşağı
  /// çekilince aşağı kayarak kapanır. Galeride bir fotoğraf için "Sohbette
  /// göster" seçilirse sohbet o mesaja gider.
  Future<void> _openUserMediaGallery() async {
    final String? messageId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => FractionallySizedBox(
        heightFactor: _sheetHeightFactor,
        child: UserMediaGalleryPage(
          userId: _chatId,
          onDeletePhoto: _isOfficeSide ? null : _confirmAndDeleteMealPhoto,
        ),
      ),
    );
    if (messageId == null || !mounted) return;
    _focusOn(messageId);
  }

  /// Build a title widget displaying the user's full name.
  ///
  /// Uses [ChatPage.userDisplayName] when the caller already knows it;
  /// otherwise shows the name read once in [initState]. Shows loading text
  /// while fetching, and falls back to "Sohbet" on error.
  Widget _buildUserNameTitle() {
    final String? knownName = widget.userDisplayName;
    if (knownName != null) {
      return Text(
        knownName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    return FutureBuilder<UserModel?>(
      future: _userFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Text('Yükleniyor...');
        }
        
        String displayName = 'Sohbet'; // Fallback
        
        if (snapshot.hasData && snapshot.data != null) {
          final user = snapshot.data!;
          final firstName = user.name.trim();
          final lastName = user.surname.trim();
          displayName = lastName.isNotEmpty ? '$firstName $lastName' : firstName;
        }
        
        return Text(
          displayName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        );
      },
    );
  }
}

/// Baloncuk ölçüleri: ekran genişliğinin bir oranı, geniş ekranda (masaüstü)
/// sabit bir üst sınır. Mesaj ve bekleyen yükleme baloncukları aynı ölçüyü
/// kullanır.
class _BubbleMetrics {
  final double textMaxWidth;
  final double imageWidth;

  /// Ölçüsü kayıtlı olmayan eski fotoğrafların yüksekliği.
  final double legacyImageHeight;

  /// En dar (dikey) ve en geniş (yatay) fotoğraf oranı. Bunların dışındaki
  /// fotoğraflar (ör. uzun ekran görüntüsü) bu orana kırpılır; baloncuk aşırı
  /// uzamaz.
  static const double _minPhotoAspectRatio = 0.75;
  static const double _maxPhotoAspectRatio = 1.9;

  const _BubbleMetrics({
    required this.textMaxWidth,
    required this.imageWidth,
    required this.legacyImageHeight,
  });

  /// Metin baloncuğunun en fazla genişliği: geniş satırlar okumayı zorlaştırır.
  static const double _maxTextBubbleWidth = 520;
  static const double _maxImageWidth = 360;
  static const double _textWidthFactor = 0.75;
  static const double _imageWidthFactor = 0.65;
  static const double _legacyImageHeightFactor = 0.25;

  /// Fotoğrafın sohbette kapladığı alan bu orana küçültülür (%25 daha az
  /// yer); en ve boy aynı oranda (alanın karekökü) küçülür, oran bozulmaz.
  static const double _photoAreaFactor = 0.75;
  static final double _photoSideFactor = math.sqrt(_photoAreaFactor);

  factory _BubbleMetrics.of(Size screen) {
    final double imageWidth =
        (screen.width * _imageWidthFactor).clamp(0.0, _maxImageWidth) *
            _photoSideFactor;
    return _BubbleMetrics(
      textMaxWidth:
          (screen.width * _textWidthFactor).clamp(0.0, _maxTextBubbleWidth),
      imageWidth: imageWidth,
      legacyImageHeight:
          (screen.height * _legacyImageHeightFactor * _photoSideFactor)
              .clamp(0.0, imageWidth),
    );
  }

  /// Fotoğrafın baloncuktaki ölçüsü: tam genişlik, yükseklik fotoğrafın
  /// oranından. Oranı kayıtlı olmayan eski fotoğrafta sabit yükseklik.
  /// Görsel inmeden doğru yer ayrılır; liste kaymaz, fotoğraf kırpılmaz.
  Size photoSize(double? aspectRatio) {
    if (aspectRatio == null) return Size(imageWidth, legacyImageHeight);
    final double ratio =
        aspectRatio.clamp(_minPhotoAspectRatio, _maxPhotoAspectRatio);
    return Size(imageWidth, imageWidth / ratio);
  }
}

/// Mesaj listesinin bir satırı: tek mesaj ya da aynı öğünün arka arkaya
/// gönderilmiş fotoğraflarından oluşan albüm (bkz.
/// [_ChatPageState._groupIntoRows]).
class _ChatRow {
  /// Satırdaki mesajlar, en yeni başta.
  final List<MessageData> messages;

  const _ChatRow(this.messages);

  MessageData get newest => messages.first;
  MessageData get oldest => messages.last;
  bool get isAlbum => messages.length > 1;

  /// Listedeki anahtarı: en eski mesajın kimliği. Albüme yeni fotoğraf
  /// eklense de (en yeni değişir) aynı kalır.
  Key get key => ValueKey<String>('row:${oldest.id}');

  bool contains(String messageId) =>
      messages.any((message) => message.id == messageId);
}

/// Bakan [message]'a kendi ifadesini bıraktıysa rozete dokununca
/// [onOwnReactionTap]'i çağıran işlev; bırakmadıysa (ör. rozette yalnızca
/// diğer kişinin ifadesi var) rozet dokunulmaz.
VoidCallback? _ownReactionTap(
  MessageData message,
  String myUid,
  void Function(MessageData message)? onOwnReactionTap,
) =>
    onOwnReactionTap == null || !message.reactions.containsKey(myUid)
        ? null
        : () => onOwnReactionTap(message);

void _applyMessageChoice(
  MessageData message,
  MessageActionChoice? choice, {
  required void Function(MessageData message, String emoji) onToggleReaction,
  required void Function(MessageData message, MessageAction action) onAction,
}) {
  final String? emoji = choice?.emoji;
  final MessageAction? action = choice?.action;
  if (emoji != null) {
    onToggleReaction(message, emoji);
  } else if (action != null) {
    onAction(message, action);
  }
}

/// Albüm baloncuğu: aynı öğünün arka arkaya gönderilen fotoğrafları tek
/// baloncukta, iki sütunlu kare ızgarada (tek kalan son fotoğraf tam
/// genişlikte). Her fotoğraf kendi mesajıdır: dokununca tam ekranda açılır,
/// uzun basınca (masaüstünde ve Mac'teki iOS uygulamasında sağ tıklayınca ya
/// da fotoğrafın sağ üstündeki menü okuyla da) o fotoğrafın menüsü açılır ve
/// ifadesi kendi köşesinde görünür.
class _AlbumBubble extends StatelessWidget {
  /// Albümdeki fotoğraf mesajları, eskiden yeniye.
  final List<MessageData> messages;
  final bool isMe;
  final String myUid;
  final bool highlighted;
  final _BubbleMetrics metrics;
  final bool Function(MessageData message) canReactTo;
  final List<MessageAction> Function(MessageData message) actionsFor;
  final void Function(MessageData message) onImageTap;
  final void Function(MessageData message, String emoji) onToggleReaction;
  final void Function(MessageData message, MessageAction action) onAction;

  /// Bakan kendi ifadesinin rozetine dokununca (bkz. [_ownReactionTap]).
  final void Function(MessageData message)? onOwnReactionTap;

  const _AlbumBubble({
    required this.messages,
    required this.isMe,
    required this.myUid,
    required this.highlighted,
    required this.metrics,
    required this.canReactTo,
    required this.actionsFor,
    required this.onImageTap,
    required this.onToggleReaction,
    required this.onAction,
    this.onOwnReactionTap,
  });

  /// Izgaradaki fotoğraflar arası boşluk.
  static const double _gap = 3;
  static const double _padding = 4;
  static const double _tileRadius = 8;

  @override
  Widget build(BuildContext context) {
    final MessageData newest = messages.last;
    final double width = metrics.imageWidth;
    final double tile = (width - _gap) / 2;
    // Henüz sunucuya ulaşmamış fotoğraf varsa saat ikonu onda görünür.
    final MessageData timeOf = messages.firstWhere(
      (message) => message.createdAt == null,
      orElse: () => newest,
    );

    final List<Widget> gridRows = [
      for (int i = 0; i < messages.length; i += 2)
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : _gap),
          child: i + 1 < messages.length
              ? Row(
                  children: [
                    _buildTile(context, messages[i], tile, tile),
                    const SizedBox(width: _gap),
                    _buildTile(context, messages[i + 1], tile, tile),
                  ],
                )
              : _buildTile(context, messages[i], width, tile),
        ),
    ];

    // Yalnızca vurgu rengi canlandırılır; hiza canlandırılmaz (bkz.
    // [_MessageBubble.build]).
    return AnimatedContainer(
      duration: _MessageBubble._highlightFadeDuration,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: highlighted
            ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.18)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Align(
        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: width + _padding * 2,
          padding: const EdgeInsets.all(_padding),
          decoration: BoxDecoration(
            color: ChatBubbleStyle.of(isMe: isMe).background,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              _MealPhotoLabel(
                meal: newest.photoMeal,
                style: ChatBubbleStyle.of(isMe: isMe),
                text: Meals.chatTextForDisplay(newest.text ?? ''),
              ),
              ...gridRows,
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 4, 6, 2),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: _MessageTime(message: timeOf, isMe: isMe),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTile(
    BuildContext context,
    MessageData message,
    double width,
    double height,
  ) {
    final String? thumbUrl = message.thumbUrl;
    final Widget tile = GestureDetector(
      onTap: () => onImageTap(message),
      onLongPress:
          _isDesktopPlatform ? null : () => _openActionsSheet(context, message),
      onSecondaryTapDown: _menuByMouse
          ? (details) => _openMenuAt(
                context,
                message,
                details.globalPosition & Size.zero,
              )
          : null,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(_tileRadius),
            child: MealThumbnailImage(
              url: thumbUrl ?? message.imageUrl ?? '',
              isOriginal: thumbUrl == null,
            ),
          ),
          if (message.reactions.isNotEmpty)
            Positioned(
              left: 4,
              bottom: 0,
              child: ReactionBadge(
                reactions: message.reactions,
                onTap: _ownReactionTap(message, myUid, onOwnReactionTap),
              ),
            ),
        ],
      ),
    );

    return SizedBox(
      width: width,
      height: height,
      child: _menuByMouse
          ? MessageMenuArrow.onMedia(
              cornerRadius: _tileRadius,
              onOpen: (anchor) => _openMenuAt(context, message, anchor),
              child: tile,
            )
          : tile,
    );
  }

  /// Dokunmatikte uzun basınca: fotoğrafın ifade ve işlem menüsü.
  Future<void> _openActionsSheet(
    BuildContext context,
    MessageData message,
  ) async {
    final MessageActionChoice? choice = await showMessageActionsSheet(
      context,
      canReact: canReactTo(message),
      actions: actionsFor(message),
      currentEmoji: message.reactions[myUid],
    );
    if (!context.mounted) return;
    _applyMessageChoice(
      message,
      choice,
      onToggleReaction: onToggleReaction,
      onAction: onAction,
    );
  }

  /// Sağ tıklayınca tıklanan noktada, menü okuna tıklayınca okun altında
  /// (altta yer yoksa üstünde): fotoğrafın menüsü.
  Future<void> _openMenuAt(
    BuildContext context,
    MessageData message,
    Rect anchor,
  ) async {
    final MessageActionChoice? choice = await showMessageMenuAt(
      context,
      globalPosition: anchor.topLeft,
      anchorSize: anchor.size,
      canReact: canReactTo(message),
      actions: actionsFor(message),
      currentEmoji: message.reactions[myUid],
    );
    if (!context.mounted) return;
    _applyMessageChoice(
      message,
      choice,
      onToggleReaction: onToggleReaction,
      onAction: onAction,
    );
  }
}

/// Tek mesajın baloncuğu: varsa yanıtladığı mesajın alıntısı, öğün
/// fotoğrafında öğün etiketi, fotoğraf (oranında, küçük görselle), metin ve
/// yalnızca saat; hepsi tek baloncukta. Gün, listedeki gün ayırıcısında
/// yazar.
///
/// Dokunmatikte uzun basınca mesaj menüsü (ifadeler + işlemler) açılır;
/// masaüstünde metin seçilebilir ve sağ tık aynı işlemleri sunar. Masaüstünde
/// ve Mac'teki iOS uygulamasında fare baloncuğun üzerine gelince sağ üstünde
/// menü oku belirir; oka tıklanınca aynı işlemler okun altında (altta yer
/// yoksa üstünde) açılır.
class _MessageBubble extends StatelessWidget {
  final MessageData message;
  final bool isMe;

  /// UID of the person viewing the chat (used to find their own reaction).
  final String myUid;

  /// Karşı tarafın mesajı mı: ifade bırakılabilir.
  final bool canReact;

  /// Mesaj şu an vurgulu mu (bir mesaja gidildiğinde kısa süre arka planı
  /// yanar).
  final bool highlighted;

  /// Menüde sunulan işlemler (bkz. [MessageAction]).
  final List<MessageAction> actions;

  final _BubbleMetrics metrics;

  /// Yanıtlanan mesajın sahibinin adı; yanıt değilse null.
  final String? replySenderLabel;

  final void Function(MessageData message) onImageTap;

  /// Called with the tapped emoji when the viewer picks a reaction.
  final void Function(MessageData message, String emoji) onToggleReaction;

  final void Function(MessageData message, MessageAction action) onAction;

  /// Alıntıya dokununca yanıtlanan mesaja gidilir.
  final void Function(String messageId) onReplyTap;

  /// Bakan kendi ifadesinin rozetine dokununca (bkz. [_ownReactionTap]).
  final void Function(MessageData message)? onOwnReactionTap;

  const _MessageBubble({
    required this.message,
    required this.isMe,
    required this.myUid,
    required this.canReact,
    required this.highlighted,
    required this.actions,
    required this.metrics,
    required this.replySenderLabel,
    required this.onImageTap,
    required this.onToggleReaction,
    required this.onAction,
    required this.onReplyTap,
    this.onOwnReactionTap,
  });

  /// Fotoğraflı baloncuğun iç boşluğu.
  static const double _photoPadding = 4;
  static const double _cornerRadius = 12;

  /// Vurgunun açılıp kapanma süresi.
  static const Duration _highlightFadeDuration = Duration(milliseconds: 300);

  @override
  Widget build(BuildContext context) {
    final ChatBubbleStyle style = ChatBubbleStyle.of(isMe: isMe);
    final CrossAxisAlignment align =
        isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    // Uygulamanın yazdığı öğün açıklamaları eski mesajlarda da güncel adla
    // görünür ("Ara Öğün 2" -> "Ara").
    final String text = Meals.chatTextForDisplay(message.text ?? '');
    final String? imageUrl = message.imageUrl;
    final bool isMealPhoto = imageUrl != null && message.isMealPhoto;
    final MessageReply? reply = message.replyTo;
    final String? replyLabel = replySenderLabel;

    final Widget content = Container(
      constraints: BoxConstraints(
        maxWidth: imageUrl == null
            ? metrics.textMaxWidth
            : metrics.imageWidth + _photoPadding * 2,
      ),
      padding: imageUrl == null
          ? const EdgeInsets.symmetric(horizontal: 12, vertical: 8)
          : const EdgeInsets.all(_photoPadding),
      decoration: BoxDecoration(
        color: style.background,
        borderRadius: BorderRadius.circular(_cornerRadius),
      ),
      // Metin baloncuğunun genişliği içeriğe göre (kısa mesajın baloncuğu
      // kısa kalır, saat sağ alta oturur); fotoğraflı baloncuk fotoğrafın
      // genişliğindedir, ek ölçüm gerekmez.
      child: _shrinkToContent(
        imageUrl == null,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (reply != null && replyLabel != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: MessageReplyQuote(
                  senderLabel: replyLabel,
                  text: reply.text,
                  imageUrl: reply.imageUrl,
                  onTap: () => onReplyTap(reply.messageId),
                  background: style.quoteBackground,
                  accentColor: style.quoteAccent,
                  textColor: style.quoteText,
                ),
              ),
            if (isMealPhoto)
              _MealPhotoLabel(
                  meal: message.photoMeal, text: text, style: style),
            if (imageUrl != null) _buildPhoto(imageUrl),
            if (message.photoDeleted)
              _DeletedPhotoNote(text: text, style: style)
            else if (text.isNotEmpty && !isMealPhoto)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  imageUrl == null ? 0 : 6,
                  imageUrl == null ? 0 : 6,
                  imageUrl == null ? 0 : 6,
                  0,
                ),
                child: Text(
                  text,
                  style: TextStyle(fontSize: 15, color: style.text),
                ),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                0,
                4,
                imageUrl == null ? 0 : 6,
                imageUrl == null ? 0 : 2,
              ),
              child: Align(
                alignment: Alignment.centerRight,
                child: _MessageTime(message: message, isMe: isMe),
              ),
            ),
          ],
        ),
      ),
    );

    final Widget body = _isDesktopPlatform
        // Masaüstünde metin fareyle seçilebilir; sağ tık menüsü kopyalamayı
        // ve mesaj işlemlerini sunar.
        ? SelectionArea(
            contextMenuBuilder: (menuContext, region) =>
                _buildDesktopMenu(context, region),
            child: content,
          )
        // Uzun basınca mesaj menüsü. HitTestBehavior.deferToChild keeps taps
        // on the image working (opens the full-screen viewer).
        : GestureDetector(
            behavior: HitTestBehavior.deferToChild,
            onLongPress: () => _openActionsSheet(context),
            onSecondaryTapDown: _menuByMouse
                ? (details) =>
                    _openMenuAt(context, details.globalPosition & Size.zero)
                : null,
            child: content,
          );
    final Widget bubble = _menuByMouse
        ? _withMenuArrow(
            context,
            style: style,
            photoOnTop: imageUrl != null &&
                !isMealPhoto &&
                (reply == null || replyLabel == null),
            child: body,
          )
        : body;

    // Yalnızca vurgu rengi canlandırılır. Hiza canlandırılmaz: gönderen
    // tarafı değişen bir satır (ör. silinip yeniden kurulan) yana kaymaz.
    return AnimatedContainer(
      duration: _highlightFadeDuration,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: highlighted
            ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.18)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Align(
        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
        child: Column(
          crossAxisAlignment: align,
          mainAxisSize: MainAxisSize.min,
          children: [
            bubble,
            // Reactions left on this message (shown to everyone in the chat).
            if (message.reactions.isNotEmpty)
              ReactionBadge(
                reactions: message.reactions,
                onTap: _ownReactionTap(message, myUid, onOwnReactionTap),
              ),
          ],
        ),
      ),
    );
  }

  /// Fotoğraf: küçük görseli indirilir (liste kartlarının optimize
  /// görseliyle, [MealThumbnailImage]); küçük görseli olmayan eski mesajda
  /// orijinal küçültülerek çözülür. Orijinal yalnızca tam ekranda iner.
  static Widget _shrinkToContent(bool shrink, Widget child) =>
      shrink ? IntrinsicWidth(child: child) : child;

  Widget _buildPhoto(String imageUrl) {
    final Size size = metrics.photoSize(message.imageAspectRatio);
    final String? thumbUrl = message.thumbUrl;
    return GestureDetector(
      onTap: () => onImageTap(message),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: size.width,
          height: size.height,
          child: MealThumbnailImage(
            url: thumbUrl ?? imageUrl,
            isOriginal: thumbUrl == null,
          ),
        ),
      ),
    );
  }

  /// Dokunmatikte uzun basınca açılan menü: ifade ya da işlem seçilir.
  Future<void> _openActionsSheet(BuildContext context) async {
    final MessageActionChoice? choice = await showMessageActionsSheet(
      context,
      canReact: canReact,
      actions: actions,
      currentEmoji: message.reactions[myUid],
    );
    if (!context.mounted) return;
    _applyMessageChoice(
      message,
      choice,
      onToggleReaction: onToggleReaction,
      onAction: onAction,
    );
  }

  Widget _withMenuArrow(
    BuildContext context, {
    required ChatBubbleStyle style,
    required bool photoOnTop,
    required Widget child,
  }) {
    Future<void> open(Rect anchor) => _openMenuAt(context, anchor);
    if (photoOnTop) {
      return MessageMenuArrow.onMedia(
        cornerRadius: _cornerRadius,
        onOpen: open,
        child: child,
      );
    }
    return MessageMenuArrow(
      background: style.background,
      iconColor: style.secondaryText,
      cornerRadius: _cornerRadius,
      onOpen: open,
      child: child,
    );
  }

  Future<void> _openMenuAt(BuildContext context, Rect anchor) async {
    final MessageActionChoice? choice = await showMessageMenuAt(
      context,
      globalPosition: anchor.topLeft,
      anchorSize: anchor.size,
      canReact: canReact,
      actions: actions,
      currentEmoji: message.reactions[myUid],
    );
    if (!context.mounted) return;
    _applyMessageChoice(
      message,
      choice,
      onToggleReaction: onToggleReaction,
      onAction: onAction,
    );
  }

  /// Masaüstü sağ tık menüsü: seçili metin varsa "Kopyala", ardından
  /// "Yanıtla", karşı tarafın mesajıysa "İfade Bırak" ve mesajın diğer
  /// işlemleri. Menü kapanır, sonra işlem yapılır.
  Widget _buildDesktopMenu(
    BuildContext context,
    SelectableRegionState region,
  ) {
    final Offset anchor = region.contextMenuAnchors.primaryAnchor;

    VoidCallback closeThen(VoidCallback action) => () {
          region.hideToolbar();
          action();
        };
    ContextMenuButtonItem itemFor(MessageAction action) =>
        ContextMenuButtonItem(
          label: action.label,
          onPressed: closeThen(() => onAction(message, action)),
        );

    final List<ContextMenuButtonItem> items = [
      ...region.contextMenuButtonItems
          .where((item) => item.type == ContextMenuButtonType.copy),
      if (actions.contains(MessageAction.reply))
        itemFor(MessageAction.reply),
      if (canReact)
        ContextMenuButtonItem(
          label: kMessageReactLabel,
          onPressed: closeThen(() => _pickReactionAt(context, anchor)),
        ),
      for (final MessageAction action in actions)
        if (action != MessageAction.reply) itemFor(action),
    ];
    if (items.isEmpty) return const SizedBox.shrink();

    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: region.contextMenuAnchors,
      buttonItems: items,
    );
  }

  /// İfade seçicisini [globalPosition] noktasında açar.
  Future<void> _pickReactionAt(
    BuildContext context,
    Offset globalPosition,
  ) async {
    final String? selected = await showReactionPicker(
      context,
      globalPosition: globalPosition,
      currentEmoji: message.reactions[myUid],
    );
    if (selected != null) {
      onToggleReaction(message, selected);
    }
  }
}

/// Öğün fotoğrafı baloncuğunun başındaki öğün etiketi ("Öğle"), öğünün
/// renk ve ikonuyla.
class _MealPhotoLabel extends StatelessWidget {
  final Meals? meal;

  /// Öğün çözülemezse gösterilen açıklama ("Öğün: Öğle").
  final String text;

  final ChatBubbleStyle style;

  const _MealPhotoLabel({
    required this.meal,
    required this.text,
    required this.style,
  });

  @override
  Widget build(BuildContext context) {
    final Meals? meal = this.meal;
    final Color color = meal == null
        ? style.secondaryText
        : style.mealLabel(mealTypeColor(meal));

    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 2, 6, 6),
      child: Row(
        children: [
          Icon(
            meal == null ? Icons.restaurant : mealTypeIcon(meal),
            size: 16,
            color: color,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              meal?.displayLabel ?? text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w600, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// Baloncuğun sağ altındaki saat ("14:05"). Kendi mesajında, mesaj henüz
/// sunucuya ulaşmadıysa yanında saat ikonu, ulaştıysa (gönderildiyse) çift
/// tik görünür. Tik okundu bilgisi değildir: yalnızca gönderimin başarılı
/// olduğunu gösterir.
class _MessageTime extends StatelessWidget {
  final MessageData message;

  /// Bakanın kendi mesajı mı: gönderim durumu yalnızca onda görünür.
  final bool isMe;

  const _MessageTime({required this.message, required this.isMe});

  static const double _fontSize = 11;
  static const double _pendingIconSize = 12;
  static const double _sentIconSize = 15;

  @override
  Widget build(BuildContext context) {
    final DateTime? sentAt = message.sentAt;
    final bool sending = message.createdAt == null;
    final Color color = ChatBubbleStyle.of(isMe: isMe).secondaryText;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(sentAt == null ? '' : DateFormatter.formatTime(sentAt),
            style: TextStyle(fontSize: _fontSize, color: color)),
        if (sending) ...[
          const SizedBox(width: 3),
          Icon(Icons.schedule, size: _pendingIconSize, color: color),
        ] else if (isMe) ...[
          const SizedBox(width: 3),
          Icon(Icons.done_all, size: _sentIconSize, color: color),
        ],
      ],
    );
  }
}

/// Fotoğrafı silinmiş öğün mesajının metni: silindiği ikon ve soluk, eğik
/// yazıyla belli olur.
class _DeletedPhotoNote extends StatelessWidget {
  final String text;

  final ChatBubbleStyle style;

  const _DeletedPhotoNote({required this.text, required this.style});

  static const double _iconSize = 16;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.hide_image_outlined,
          size: _iconSize,
          color: style.secondaryText,
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 15,
              fontStyle: FontStyle.italic,
              color: style.secondaryText,
            ),
          ),
        ),
      ],
    );
  }
}

/// En yeni mesaja dönüş düğmesi, listenin altında ortada. Kullanıcı eski
/// mesajlara kaydırınca (ya da sohbet eski bir mesajda açıldıysa) görünür; bu
/// arada gelen okunmamış mesajların sayısı rozette yazar.
class _JumpToLatestButton extends StatelessWidget {
  final ValueListenable<bool> visible;
  final ValueListenable<int> unreadCount;
  final VoidCallback onPressed;

  const _JumpToLatestButton({
    required this.visible,
    required this.unreadCount,
    required this.onPressed,
  });

  static const String _tooltip = 'En yeniye git';

  /// Küçük düğmenin (40) %30 büyüğü.
  static const double _size = 52;
  static const double _iconSize = 31;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: visible,
      builder: (context, isVisible, _) {
        if (!isVisible) return const SizedBox.shrink();

        return Center(
          child: ValueListenableBuilder<int>(
            valueListenable: unreadCount,
            builder: (context, count, _) => Badge(
              isLabelVisible: count > 0,
              label: Text('$count'),
              child: SizedBox.square(
                dimension: _size,
                child: FloatingActionButton(
                  heroTag: null,
                  tooltip: _tooltip,
                  onPressed: onPressed,
                  child: const Icon(
                    Icons.keyboard_double_arrow_down,
                    size: _iconSize,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Mesaj yazma satırı: ek menüsü ("Öğün Yükle"), mesaj kutusu ve gönder
/// düğmesi; yanıt yazılırken üstünde alıntı çubuğu.
class _ChatInputRow extends StatefulWidget {
  /// Sohbet sayfasının mesaj kutusu (bkz. [_ChatPageState._messageController]).
  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onSend;

  /// Öğün fotoğrafı yükleme. Ofis öğün yüklemediği için onda null; ek
  /// menüsü ("+") de gösterilmez.
  final VoidCallback? onMealUpload;

  /// Yanıtlanan mesaj; null değilse kutunun üstünde alıntısı görünür.
  final ValueNotifier<MessageData?> replyTarget;

  /// Alıntıdaki mesaj sahibinin adı.
  final String Function(MessageData message) replyLabelOf;

  const _ChatInputRow({
    required this.controller,
    required this.focusNode,
    required this.onSend,
    required this.onMealUpload,
    required this.replyTarget,
    required this.replyLabelOf,
  });

  @override
  State<_ChatInputRow> createState() => _ChatInputRowState();
}

class _ChatInputRowState extends State<_ChatInputRow> with SingleTickerProviderStateMixin {
  static const String _hintText = 'Mesaj yazın…';
  static const String _sendTooltip = 'Gönder';
  static const String _attachTooltip = 'Ekler';
  static const String _mealUploadLabel = 'Öğün Yükle';

  /// Ek menüsü ve "+" düğmesinin ortak dokunma bölgesi.
  static const Object _menuTapRegion = _ChatInputRow;

  bool _isMenuOpen = false;
  late final AnimationController _animationController;
  late final Animation<double> _rotationAnimation;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 200),
      vsync: this,
    );
    _rotationAnimation = Tween<double>(begin: 0, end: 0.125).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  void _toggleMenu() {
    setState(() {
      _isMenuOpen = !_isMenuOpen;
      if (_isMenuOpen) {
        _animationController.forward();
      } else {
        _animationController.reverse();
      }
    });
  }

  void _closeMenu() {
    if (!_isMenuOpen) return;
    setState(() {
      _isMenuOpen = false;
      _animationController.reverse();
    });
  }

  void _closeMenuAndRun(VoidCallback action) {
    _closeMenu();
    action();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final VoidCallback? onMealUpload = widget.onMealUpload;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Ek menüsü. Ekranda başka bir yere (menü ve "+" dışına)
            // basılınca aşağı kayarak kapanır.
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeInOut,
              alignment: Alignment.topCenter,
              child: _isMenuOpen && onMealUpload != null
                  ? TapRegion(
                      groupId: _menuTapRegion,
                      onTapOutside: (_) => _closeMenu(),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            _AttachmentOption(
                              icon: Icons.restaurant_rounded,
                              label: _mealUploadLabel,
                              color: Colors.orange,
                              onTap: () => _closeMenuAndRun(onMealUpload),
                            ),
                          ],
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),

            // Yanıt yazılırken yanıtlanan mesajın alıntısı.
            ValueListenableBuilder<MessageData?>(
              valueListenable: widget.replyTarget,
              builder: (context, target, _) {
                if (target == null) return const SizedBox.shrink();
                final MessageReply reply = MessageReply.of(target);
                return MessageReplyComposerBar(
                  senderLabel: widget.replyLabelOf(target),
                  text: reply.text,
                  imageUrl: reply.imageUrl,
                  onCancel: () => widget.replyTarget.value = null,
                );
              },
            ),

            // Input row
            Row(
              children: [
                // Plus button to toggle menu (yalnızca danışanda).
                if (onMealUpload != null) ...[
                  // Menüyle aynı bölge: "+"ya basmak menüyü dışarıdan
                  // kapatmaz, açıp kapatır.
                  TapRegion(
                    groupId: _menuTapRegion,
                    child: RotationTransition(
                      turns: _rotationAnimation,
                      child: IconButton(
                        icon: Icon(
                          Icons.add_circle_rounded,
                          color: _isMenuOpen ? colorScheme.primary : null,
                          size: 28,
                        ),
                        onPressed: _toggleMenu,
                        tooltip: _attachTooltip,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                ],

                // Text input field
                Expanded(
                  child: ChatInputKeyHandler(
                    controller: widget.controller,
                    hasReply: () => widget.replyTarget.value != null,
                    onSend: widget.onSend,
                    onCancelReply: () => widget.replyTarget.value = null,
                    child: TextField(
                      controller: widget.controller,
                      focusNode: widget.focusNode,
                      minLines: 1,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction:
                          isIosAppOnMac ? TextInputAction.send : null,
                      onSubmitted:
                          isIosAppOnMac ? (_) => widget.onSend() : null,
                      onEditingComplete: isIosAppOnMac ? () {} : null,
                      decoration: InputDecoration(
                        hintText: _hintText,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        isDense: true,
                      ),
                    ),
                  ),
                ),

                const SizedBox(width: 4),

                // Gönder: kutu boşken pasif görünür.
                TextFieldTapRegion(
                  child: ValueListenableBuilder<TextEditingValue>(
                    valueListenable: widget.controller,
                    builder: (context, value, _) {
                      final bool canSend = value.text.trim().isNotEmpty;
                      return IconButton(
                        tooltip: _sendTooltip,
                        icon: Icon(
                          Icons.send_rounded,
                          color: canSend ? colorScheme.primary : null,
                        ),
                        onPressed: canSend ? widget.onSend : null,
                      );
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Individual attachment option button for the expandable menu
class _AttachmentOption extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  const _AttachmentOption({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDisabled = onTap == null;
    
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Opacity(
        opacity: isDisabled ? 0.5 : 1.0,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: color, size: 24),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
