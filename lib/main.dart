// import 'package:firebase_auth/firebase_auth.dart';
// import 'package:firebase_core/firebase_core.dart';
// import 'package:flutter/material.dart';
// import 'package:provider/provider.dart';
// import 'package:flutter_localizations/flutter_localizations.dart';
// import 'package:untitled/pages/login_page.dart';
// import 'package:untitled/providers/appointment_manager.dart';
// import 'package:untitled/providers/diet_provider.dart';
// import 'package:untitled/providers/image_manager.dart';
// import 'package:untitled/providers/login_manager.dart';
// import 'package:untitled/providers/meal_state_and_upload_manager.dart';
// import 'package:untitled/providers/user_provider.dart';
// import 'package:untitled/providers/payment_provider.dart';
// import 'package:untitled/providers/test_provider.dart';
// import 'package:untitled/providers/meas_provider.dart';
// import 'firebase_options.dart';
// import 'models/logger.dart';
//
// final logger = Logger('MyApp');

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:ngy_app/pages/admin_chat_page.dart';
import 'package:ngy_app/pages/chat_page_new.dart';
import 'package:ngy_app/providers/chat_manager_new.dart';
import 'package:ngy_app/providers/timeslot_manager.dart';
import 'package:ngy_app/services/ios_app_on_mac.dart';

import 'firebase_options.dart';
import 'models/kvkk_consent_model.dart';
import 'pages/admin_appointments_page.dart';
import 'platform/platform_config.dart';
import 'platform/platform_config_factory.dart';
import 'pages/admin_create_user_page.dart';
import 'pages/admin_meal_photos_page.dart';
import 'pages/admin_payments_page.dart';
import 'pages/admin_timeslots_page.dart';
import 'pages/appointments_page.dart';
import 'pages/danisanlar_ozet_page.dart';
import 'pages/document_control_page.dart';
import 'pages/kvkk_consent_page.dart';
import 'pages/login_page.dart';
import 'pages/meal_upload_page.dart';
import 'pages/meas_page.dart';
import 'pages/profile_page.dart';
import 'pages/user_payments_page.dart';
import 'providers/admin_notifications_provider.dart';
import 'providers/app_update_provider.dart';
import 'providers/appointment_manager.dart';
import 'providers/blood_test_provider.dart';
import 'providers/chat_notification_settings_provider.dart';
import 'providers/customer_summary_provider.dart';
import 'providers/daily_data_provider.dart';
import 'providers/event_provider.dart';
import 'providers/diet_provider.dart';
import 'providers/login_manager.dart';
import 'providers/meal_photo_notifications_provider.dart';
import 'providers/meal_state_and_upload_manager.dart';
import 'providers/meas_provider.dart';
import 'providers/mock_test_data_provider.dart';
import 'providers/payment_provider.dart';
import 'providers/photo_upload_settings_provider.dart';
import 'providers/appointment_colors_provider.dart';
import 'providers/appointment_durations_provider.dart';
import 'providers/special_lines_provider.dart';
import 'providers/sub_provider.dart';
import 'providers/summary_colors_provider.dart';
import 'providers/test_provider.dart';
import 'providers/user_provider.dart';
import 'services/fcm_service.dart';
import 'services/meal_reminder_service.dart';
import 'tabs/admin_images_page.dart';
import 'news/news_provider.dart';
import 'news/news_list_page.dart';
import 'news/admin_news_page.dart';
import 'pages/testing_page.dart';
import 'utils/dialog_utils.dart';
import 'widgets/admin_notification_bell.dart';
import 'widgets/app_update_gate.dart';
import 'widgets/labeled_action_button.dart';

/// Global platform configuration instance
late final PlatformConfig platformConfig;

// AUTO_LOGIN: Set to true to auto-login with signInAutomatically() credentials
// Set to false to use the login form with user-provided email/password
const bool AUTO_LOGIN = false;

/// Global navigator key for notification tap navigation
final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();

void main() async {

  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // Initialize date formatting for Turkish locale
  await initializeDateFormatting('tr_TR', null);
  Intl.defaultLocale = 'tr_TR';

  // Auto-login for development/testing when AUTO_LOGIN is true
  if (AUTO_LOGIN) {
    await signInAutomatically();
  }

  // Initialize platform-specific configuration (notifications, etc.)
  // This uses the Strategy Pattern to handle platform differences
  platformConfig = await PlatformConfigFactory.initializePlatform(
    navigatorKey: navKey,
  );

  await loadIosAppOnMac();

  runApp(const MyApp());

  // Schedule meal reminders if user is logged in
  _scheduleMealRemindersForCurrentUser();
}

/// Schedule meal reminders for the current user if logged in
Future<void> _scheduleMealRemindersForCurrentUser() async {
  try {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null && MealReminderService().isSupported) {
      await MealReminderService().initialize();
      await MealReminderService().scheduleMealReminders(user.uid);
    }
  } catch (e) {
  }
}

// Keep this for testing purposes; remove or modify for production
Future<void> signInAutomatically() async {
  const email = 'utkuyy97@gmail.com';//'denemehesap@gmail.com';
  const password = '612009';
  try {
    await FirebaseAuth.instance.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
  } on FirebaseAuthException {
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => ChatManager(
            db: FirebaseFirestore.instance,
            auth: FirebaseAuth.instance,
            storage: FirebaseStorage.instance,
          ),
        ),
        ChangeNotifierProvider(create: (_) => DailyDataProvider()),
        ChangeNotifierProvider(create: (_) => MealManager()),
        ChangeNotifierProvider(create: (_) => SubProvider()),
        ChangeNotifierProvider(
          create: (ctx) => AppointmentManager(subProvider: ctx.read<SubProvider>()),
        ),
        ChangeNotifierProvider(create: (_) => TimeslotManager()),
        ChangeNotifierProvider(create: (_) => EventProvider()),
        ChangeNotifierProvider(create: (_) => LoginProvider()),
        ChangeNotifierProvider(create: (_) => AdminNotificationsProvider()),
        ChangeNotifierProvider(
          create: (ctx) => UserProvider(
            onUserDeleted: ctx
                .read<AdminNotificationsProvider>()
                .removePendingNotificationsOfUser,
          ),
        ),
        ChangeNotifierProvider(
          create: (ctx) => PaymentProvider(subProvider: ctx.read<SubProvider>()),
        ),
        ChangeNotifierProvider(create: (_) => MeasProvider()),
        ChangeNotifierProvider(create: (_) => TestProvider()),
        ChangeNotifierProvider(create: (_) => DietProvider()),
        ChangeNotifierProvider(create: (_) => MockTestDataProvider()),
        ChangeNotifierProvider(
            create: (_) => SpecialLinesProvider()..startListening()),
        ChangeNotifierProvider(create: (_) => AppointmentColorsProvider()),
        ChangeNotifierProvider(create: (_) => AppointmentDurationsProvider()),
        ChangeNotifierProvider(create: (_) => NewsProvider()),
        ChangeNotifierProvider(create: (_) => CustomerSummaryProvider()),
        ChangeNotifierProvider(create: (_) => SummaryColorsProvider()),
        ChangeNotifierProvider(create: (_) => AppUpdateProvider()),
        ChangeNotifierProvider(create: (_) => MealPhotoNotificationsProvider()),
        ChangeNotifierProvider(create: (_) => PhotoUploadSettingsProvider()),
        ChangeNotifierProvider(
            create: (_) => ChatNotificationSettingsProvider()),
        ChangeNotifierProvider(
          create: (ctx) => BloodTestProvider(
            notifications: ctx.read<AdminNotificationsProvider>(),
            packageStatusChanges: ctx.read<SubProvider>().packageStatusChanges,
          ),
        ),
      ],
      child: AppLifecycleManager(
        child: MaterialApp(
          navigatorKey: navKey, // <-- IMPORTANT for notification tap navigation
          debugShowCheckedModeBanner: false,
          // The update check sits above the navigator rather than in front of
          // the auth flow: AuthWrapper is built immediately and restores the
          // saved session while the check runs, so neither one waits on the
          // other.
          // Tapping anywhere outside a text field closes the keyboard, on every
          // screen. Done once here rather than per page: a field that forgets it
          // leaves the on-screen keyboard covering the page with no way back.
          builder: (context, child) => AppUpdateGate(
            navigatorKey: navKey,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
              child: child,
            ),
          ),
          theme: ThemeData(
            primarySwatch: Colors.purple,
            primaryColor: const Color(0xFFA16AEC),
            scaffoldBackgroundColor: Colors.grey[100],
            appBarTheme: const AppBarTheme(
              backgroundColor: Color(0xFFA16AEC),
              titleTextStyle: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
              iconTheme: IconThemeData(color: Colors.white),
              elevation: 2,
            ),
            textTheme: const TextTheme(
              bodyMedium: TextStyle(color: Colors.black87),
            ),
            cardColor: Colors.white,
            iconTheme: const IconThemeData(color: Color(0xFFA16AEC)),
            elevatedButtonTheme: ElevatedButtonThemeData(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFA16AEC),
                foregroundColor: Colors.white,
              ),
            ),
          ),
          supportedLocales: const [
            Locale('tr', 'TR'),
            Locale('en', 'US'),
          ],
          locale: const Locale('tr', 'TR'),
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const AuthWrapper(),
        ),
      ),
    );
  }
}

/// Wrapper widget that handles authentication state and navigates accordingly.
/// - Shows a loading screen while checking auth state
/// - If user is logged in, navigates to HomePage (after KVKK check)
/// - If user is not logged in, shows LoginPage
class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  /// Future for checking KVKK consent status
  Future<KvkkConsentStatus>? _kvkkCheckFuture;
  
  /// Track the current user ID to reset KVKK check when user changes
  String? _currentUserId;
  
  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        // Show loading while waiting for auth state
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(
              child: CircularProgressIndicator(),
            ),
          );
        }
        
        // User is not logged in - show login page
        if (!snapshot.hasData || snapshot.data == null) {
          // Reset cached values when user logs out
          _kvkkCheckFuture = null;
          _currentUserId = null;
          return const LoginPage();
        }
        
        // User is logged in - check KVKK consent before showing HomePage
        final userId = snapshot.data!.uid;
        
        // Reset KVKK check if user changed (e.g., logged out and logged in with different account)
        if (_currentUserId != userId) {
          _currentUserId = userId;
          _kvkkCheckFuture = _checkKvkkConsent(userId);
        }
        
        // Initialize KVKK check future if not already done
        _kvkkCheckFuture ??= _checkKvkkConsent(userId);
        
        return FutureBuilder<KvkkConsentStatus>(
          future: _kvkkCheckFuture,
          builder: (context, kvkkSnapshot) {
            // Show loading while checking KVKK consent
            if (kvkkSnapshot.connectionState == ConnectionState.waiting) {
              return const Scaffold(
                body: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 16),
                      Text('Oturum kontrol ediliyor...'),
                    ],
                  ),
                ),
              );
            }
            
            switch (kvkkSnapshot.data ?? KvkkConsentStatus.unknown) {
              case KvkkConsentStatus.valid:
                return const HomePage();
              case KvkkConsentStatus.missing:
                return KvkkConsentPage(
                  onAccepted: () => setState(() => _kvkkCheckFuture =
                      Future<KvkkConsentStatus>.value(
                          KvkkConsentStatus.valid)),
                );
              case KvkkConsentStatus.unknown:
                return _ConsentCheckFailedPage(
                  onRetry: () => setState(
                      () => _kvkkCheckFuture = _checkKvkkConsent(userId)),
                  onSignOut: () => signOutToRoot(context),
                );
            }
          },
        );
      },
    );
  }
  
  /// Check if user has valid KVKK consent
  Future<KvkkConsentStatus> _checkKvkkConsent(String userId) async {
    try {
      final userProvider = Provider.of<UserProvider>(context, listen: false);
      return await userProvider.checkKvkkConsent(userId: userId);
    } catch (e) {
      return KvkkConsentStatus.unknown;
    }
  }
}

/// Oturumu "Çıkış yapılıyor..." göstererek kapatır ([LoginProvider.signOut])
/// ve ilk sayfaya döner. İlk sayfa her zaman [AuthWrapper]'dır (giriş, KVKK
/// onayı ve ana sayfa arasında o seçer; hiçbir sayfa onu değiştirmez):
/// oturum kapanınca giriş sayfasını o gösterir, bu arada açılmış sayfalar
/// (ör. bildirimden sohbet) kapanır. Çıkış başarısız olursa hata gösterilir.
Future<void> signOutToRoot(BuildContext context) async {
  final NavigatorState navigator = Navigator.of(context, rootNavigator: true);
  final LoginProvider loginProvider =
      Provider.of<LoginProvider>(context, listen: false);
  final LoadingDialog loading = DialogUtils.openLoading(
    context,
    message: DialogUtils.signingOutMessage,
  );
  try {
    await loginProvider.signOut();
  } catch (e) {
    loading.close();
    // Çağıran sayfa bu arada kapanmış olabilir: diyalog gezginin
    // bağlamıyla açılır.
    if (!navigator.mounted) return;
    await DialogUtils.openError(
      navigator.context,
      title: DialogUtils.signOutFailedTitle,
      message: DialogUtils.signOutFailedMessage,
    );
    return;
  }
  loading.close();
  navigator.popUntil((route) => route.isFirst);
}

/// KVKK onayı okunamadığında (çevrimdışı ve cihazda kayıt yok) gösterilir:
/// onay vermiş kullanıcıya yeniden onay sayfası açılmaz, bağlantı gelince
/// tekrar denenir.
class _ConsentCheckFailedPage extends StatelessWidget {
  final VoidCallback onRetry;

  /// Bağlantı gelmese de oturum kapatılabilsin (ör. cihaz başkasına
  /// verilecek).
  final VoidCallback onSignOut;

  const _ConsentCheckFailedPage({
    required this.onRetry,
    required this.onSignOut,
  });

  static const String _title = 'Bağlantı kurulamadı';
  static const String _message =
      'Oturum bilgileriniz kontrol edilemedi. İnternet bağlantınızı kontrol '
      'edip tekrar deneyin.';
  static const String _retryLabel = 'Tekrar Dene';
  static const String _signOutLabel = 'Çıkış Yap';

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.wifi_off_rounded,
                    size: 56, color: theme.colorScheme.outline),
                const SizedBox(height: 16),
                Text(_title,
                    style: theme.textTheme.titleLarge,
                    textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Text(_message,
                    style: theme.textTheme.bodyMedium,
                    textAlign: TextAlign.center),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: const Text(_retryLabel),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: onSignOut,
                  child: const Text(_signOutLabel),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A widget that handles app lifecycle events for proper resource management
class AppLifecycleManager extends StatefulWidget {
  final Widget child;

  const AppLifecycleManager({super.key, required this.child});

  @override
  State<AppLifecycleManager> createState() => _AppLifecycleManagerState();
}

class _AppLifecycleManagerState extends State<AppLifecycleManager>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    if (state == AppLifecycleState.resumed) {
      // App resumed to foreground - clear the app badge
      // This handles the case when user clears notifications from notification center
      FcmService().clearBadge();
    }
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  /// Cached stream for unread chat count (only for admins)
  /// This prevents the stream from being recreated on every rebuild
  Stream<int>? _unreadChatsStream;

  /// Cached stream that reports whether the current user has any planned
  /// (pending) payment. Drives the red attention indicator on the
  /// "Ödemelerim" tile. Cached so it isn't recreated on every rebuild.
  Stream<bool>? _plannedPaymentAlertStream;

  /// Whether the stream has been initialized
  bool _streamInitialized = false;

  /// Whether the home page shows items as a grid (squares) or a list.
  /// Toggled by the user via a button in the AppBar.
  bool _isGridView = true;

  AdminNotificationsProvider? _adminNotifications;
  MealPhotoNotificationsProvider? _mealPhotoNotifications;
  BloodTestProvider? _bloodTests;

  @override
  void initState() {
    super.initState();
    // Bildirime basınca açılacak sayfa ancak ana sayfa (KVKK onayı geçerli
    // kullanıcıya) açılınca açılır; ilk kareden sonra, çünkü kare çizilirken
    // sayfa açılamaz.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) FcmService().markHomeReady(this);
    });
  }

  @override
  void dispose() {
    FcmService().markHomeGone(this);
    _releaseAdminSession();
    super.dispose();
  }

  void _startAdminSession(String userId) {
    _adminNotifications =
        Provider.of<AdminNotificationsProvider>(context, listen: false)
          ..start(userId, owner: this);
    _mealPhotoNotifications =
        Provider.of<MealPhotoNotificationsProvider>(context, listen: false)
          ..start(userId, owner: this);
    _bloodTests = Provider.of<BloodTestProvider>(context, listen: false)
      ..startDailyScan(userId, owner: this);
  }

  void _releaseAdminSession() {
    _adminNotifications?.release(this);
    _mealPhotoNotifications?.release(this);
    _bloodTests?.releaseDailyScan(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _initUnreadStream();
  }
  
  /// Initialize the chat unread stream for the current user
  /// Called in didChangeDependencies to ensure context is available
  /// - For the chat office: shows count of chats with unread messages
  /// - For everyone else: shows count of unread messages in their chat
  void _initUnreadStream() {
    // Only initialize once
    if (_streamInitialized) return;
    
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) {
      return;
    }
    
    final chatManager = context.read<ChatManager>();

    Provider.of<PhotoUploadSettingsProvider>(context, listen: false)
        .start(seedsDefault: FcmService.isAdmin(userId));

    if (ChatManager.isChatOfficeUid(userId)) {
      // Chat office: count of chats with unread messages
      _unreadChatsStream = chatManager.totalUnreadChatsStream();
    } else {
      // Regular user: count of unread messages in their chat
      _unreadChatsStream = chatManager.userUnreadCountStream();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _restorePendingUploads(userId);
      });
    }

    // Pending-payment indicator for the user-side "Ödemelerim" tile. Applies
    // to the current user's own payments (shown on both the user side and an
    // admin's user-side tab).
    _plannedPaymentAlertStream =
        context.read<PaymentProvider>().hasPlannedPaymentStream(userId);

    if (FcmService.isAdmin(userId)) _startAdminSession(userId);

    _streamInitialized = true;
  }

  /// Danışan: uygulama kapandığında sohbette gönderilmeyi bekleyen öğün
  /// fotoğrafları sıraya geri konur ve yüklenir (bkz.
  /// [ChatManager.restorePendingUploads]); kullanıcıya kısa bir notla
  /// söylenir.
  Future<void> _restorePendingUploads(String userId) async {
    final ChatManager chatManager = context.read<ChatManager>();
    final MealManager mealManager = context.read<MealManager>();
    final PhotoUploadSettingsProvider uploadSettings =
        Provider.of<PhotoUploadSettingsProvider>(context, listen: false);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);

    await uploadSettings.ensureLoaded();
    final ({int restored, int missing}) result =
        await chatManager.restorePendingUploads(
      userId: userId,
      runner: (upload) =>
          mealManager.uploadChatMealPhoto(upload, userId: userId),
    );
    final List<String> notes = [
      if (result.restored > 0)
        'Gönderilemeyen ${result.restored} öğün fotoğrafı yeniden '
            'gönderiliyor; sohbette görebilirsiniz.',
      if (result.missing > 0)
        '${result.missing} öğün fotoğrafı cihazda bulunamadığı için '
            'gönderilemedi; lütfen yeniden seçin.',
    ];
    if (notes.isEmpty || !mounted) return;
    messenger.showSnackBar(SnackBar(content: Text(notes.join('\n'))));
  }

  // Navigation method for "Planım" (example)
  Future<void> _navigateToMeal(BuildContext context, String userId) async {
    // Replace with your actual logic, e.g., fetching subscription ID
    const subscriptionId = 'example-subscription-id'; // Placeholder //TODO
    if (!context.mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MealUploadPage(
          userId: userId,
          subscriptionId: subscriptionId,
          onImageUploaded: () {
            // Refresh the UI if needed
          },
        ),
      ),
    );
  }

  Future<void> _navigateToChat(BuildContext context, String userId, bool isChatOffice) async {
    if (!context.mounted) return;
    if (isChatOffice) {
      Navigator.push(context, AdminChatListPage.route());
    } else {
      Navigator.push(context, ChatPage.route());
    }
  }

  // Navigation method for "Ödemelerim" (example)
  void _navigateToPayments(BuildContext context, String userId) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => UserPaymentsPage(userId: userId),
      ),
    );
  }

  // Navigation method for "Profilim"
  void _navigateToProfile(BuildContext context, String userId) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProfilePage(userId: userId),
      ),
    );
  }

  void _navigateToMeas(BuildContext context, String userId) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MeasurementPage(userId: userId),
      ),
    );
  }

  void _navigateToAppointments(BuildContext context, String userId) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AppointmentsPage(userId: userId),
      ),
    );
  }

  // Admin navigation methods
  void _navigateToAdminAppointments(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const AdminAppointmentsPage(),
      ),
    );
  }

  void _navigateToAdminPayments(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const AdminPaymentsPage(),
      ),
    );
  }

  void _navigateToDocumentControl(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const DocumentControlPage(),
      ),
    );
  }

  void _navigateToMealPhotos(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const AdminMealPhotosPage(),
      ),
    );
  }

  void _navigateToCustomerSummary(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const DanisanlarOzetPage(),
      ),
    );
  }

  void _navigateToAdminUsers(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const CreateUserPage(),
      ),
    );
  }

  void _navigateToAdminImages(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const AdminUsersPage(),
      ),
    );
  }

  void _navigateToAdminTimeslots(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const AdminTimeSlotsPage(),
      ),
    );
  }

  void _navigateToNews(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const NewsListPage(),
      ),
    );
  }

  void _navigateToAdminNews(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const AdminNewsPage(),
      ),
    );
  }

  void _navigateToTesting(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const TestingPage(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) {
      return const Center(child: Text('Kullanıcı bulunamadı'));
    }

    final isAdmin = FcmService.isAdmin(userId);

    // Items shown on the "Kullanıcı Tarafı" (user side)
    final List<Map<String, dynamic>> userItems = [
      {
        'icon': Icons.chat,
        'label': 'Sohbet',
        'onTap': () => _navigateToChat(
            context, userId, ChatManager.isChatOfficeUid(userId)),
        // Only admins get the badge stream (using cached stream)
        'badgeStream': _unreadChatsStream,
      },
      {
        'icon': Icons.food_bank,
        'label': 'Planım',
        'onTap': () => _navigateToMeal(context, userId),
      },
      {
        'icon': Icons.payments,
        'label': 'Ödemelerim',
        'onTap': () => _navigateToPayments(context, userId),
        // Red attention indicator when a pending/planned payment exists.
        'alertStream': _plannedPaymentAlertStream,
      },
      {
        'icon': Icons.calendar_today,
        'label': 'Randevularım',
        'onTap': () => _navigateToAppointments(context, userId),
      },
      {
        'icon': Icons.person,
        'label': 'Profilim',
        'onTap': () => _navigateToProfile(context, userId),
      },
      {
        'icon': Icons.fitness_center,
        'label': 'Ölçümlerim',
        'onTap': () => _navigateToMeas(context, userId),
      },
      {
        'icon': Icons.newspaper,
        'label': 'Duyurular',
        'onTap': () => _navigateToNews(context),
      },
    ];

    // Items shown on the "Yönetici Tarafı" (admin side): from
    // "Kullanıcı Ekle" through "Ayarlar". Only populated for admins.
    final List<Map<String, dynamic>> adminItems = [
        {
          'icon': Icons.admin_panel_settings,
          'label': 'Kullanıcı Ekle',
          'onTap': () => _navigateToAdminUsers(context),
        },
        {
          'icon': Icons.payments,
          'label': 'Ödeme Yönetimi',
          'onTap': () => _navigateToAdminPayments(context),
        },
        {
          'icon': Icons.calendar_today,
          'label': 'Randevu Yönetimi',
          'onTap': () => _navigateToAdminAppointments(context),
        },
        {
          'icon': Icons.table_chart,
          'label': 'Danışanlar Özet',
          'onTap': () => _navigateToCustomerSummary(context),
        },
        {
          'icon': Icons.fact_check,
          'label': DocumentControlPage.title,
          'onTap': () => _navigateToDocumentControl(context),
        },
        {
          'icon': Icons.photo_library,
          'label': 'Öğün Fotoğrafları',
          'onTap': () => _navigateToMealPhotos(context),
        },
        {
          'icon': Icons.image,
          'label': 'Kullanıcı Yönetimi',
          'onTap': () => _navigateToAdminImages(context),
        },
        {
          'icon': Icons.access_time,
          'label': 'Zaman Dilimi Yönetimi',
          'onTap': () => _navigateToAdminTimeslots(context),
        },
        {
          'icon': Icons.campaign,
          'label': 'Duyuru Yönetimi',
          'onTap': () => _navigateToAdminNews(context),
        },
        {
          'icon': Icons.settings,
          'label': 'Ayarlar',
          'onTap': () => _navigateToTesting(context),
        },
    ];

    final appBar = AppBar(
        title: const Text('Ana Sayfa'),
        centerTitle: true,
        elevation: 4.0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            bottom: Radius.circular(10),
          ),
        ),
        bottom: isAdmin
            ? const TabBar(
                indicatorColor: Colors.white,
                labelColor: Colors.white,
                unselectedLabelColor: Colors.white70,
                labelStyle: TextStyle(fontWeight: FontWeight.bold),
                tabs: [
                  Tab(
                    icon: Icon(Icons.people),
                    text: 'Kullanıcı Tarafı',
                  ),
                  Tab(
                    icon: Icon(Icons.admin_panel_settings),
                    text: 'Yönetici Tarafı',
                  ),
                ],
              )
            : null,
        actions: [
          // Version and logout share one horizontally scrollable slot, so a
          // narrow phone scrolls them instead of overflowing the app bar.
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.6,
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              reverse: true,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LabeledActionButton(
                    icon: Icons.logout,
                    label: 'Çıkış Yap',
                    onPressed: () async {
              // Show confirmation dialog before logging out
              final shouldLogout = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Çıkış'),
                  content: const Text('Oturumu kapatmak istediğinize emin misiniz?'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      child: const Text('Hayır'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(true),
                      child: const Text('Evet'),
                    ),
                  ],
                ),
              );

              if (shouldLogout == true && context.mounted) {
                await signOutToRoot(context);
              }
                    },
                  ),
                  if (isAdmin) const AdminNotificationBell(),
                ],
              ),
            ),
          ),
        ],
      );

    if (isAdmin) {
      // Admins get two tabs: user side and admin side.
      return DefaultTabController(
        length: 2,
        initialIndex: 1,
        child: Scaffold(
          appBar: appBar,
          body: Column(
            children: [
              _buildViewToggle(),
              Expanded(
                child: TabBarView(
                  children: [
                    _buildItemsView(userItems),
                    _buildItemsView(adminItems),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Regular users only see their own side.
    return Scaffold(
      appBar: appBar,
      body: Column(
        children: [
          _buildViewToggle(),
          Expanded(child: _buildItemsView(userItems)),
        ],
      ),
    );
  }

  /// Prominent toggle that lets the user switch between grid (squares) and
  /// list layouts on the home page.
  Widget _buildViewToggle() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Align(
        alignment: Alignment.centerRight,
        child: SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment<bool>(
              value: true,
              icon: Icon(Icons.grid_view),
              label: Text('Kareler'),
            ),
            ButtonSegment<bool>(
              value: false,
              icon: Icon(Icons.view_list),
              label: Text('Liste'),
            ),
          ],
          selected: {_isGridView},
          onSelectionChanged: (selection) {
            setState(() => _isGridView = selection.first);
          },
        ),
      ),
    );
  }

  /// Builds either a grid (squares) or a list of the given [items], based on
  /// the currently selected view mode.
  Widget _buildItemsView(List<Map<String, dynamic>> items) {
    if (_isGridView) {
      return LayoutBuilder(
        builder: (context, constraints) {
          // Responsive grid layout based on screen width
          final crossAxisCount = constraints.maxWidth > 600 ? 4 : 2;

          return GridView.builder(
            padding: const EdgeInsets.all(16),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: crossAxisCount,
              childAspectRatio: 1.5,
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
            ),
            itemCount: items.length,
            itemBuilder: (context, index) => _buildGridCard(items[index]),
          );
        },
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      separatorBuilder: (context, index) => const SizedBox(height: 12),
      itemBuilder: (context, index) => _buildListTile(items[index]),
    );
  }

  /// A single square card used in the grid layout.
  Widget _buildGridCard(Map<String, dynamic> item) {
    final badgeStream = item['badgeStream'] as Stream<int>?;

    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: item['onTap'],
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _buildIcon(item, badgeStream, size: 48),
            const SizedBox(height: 8),
            Text(
              item['label'],
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  /// A single row used in the list layout.
  Widget _buildListTile(Map<String, dynamic> item) {
    final badgeStream = item['badgeStream'] as Stream<int>?;

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      child: ListTile(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        leading: _buildIcon(item, badgeStream, size: 32),
        title: Text(
          item['label'],
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: item['onTap'],
      ),
    );
  }

  /// Builds the icon for an item, wrapping it in a count [Badge] when the item
  /// has an unread-count stream and/or a red attention indicator when it has an
  /// [alertStream] (e.g. a pending payment).
  Widget _buildIcon(
    Map<String, dynamic> item,
    Stream<int>? badgeStream, {
    required double size,
  }) {
    final Widget baseIcon = Icon(
      item['icon'],
      size: size,
      color: const Color(0xFFA16AEC),
    );

    Widget iconWidget = baseIcon;

    // Red attention indicator (e.g. a pending/planned payment). Rendered as a
    // prominent "!" badge so it clearly stands out on the tile.
    final alertStream = item['alertStream'] as Stream<bool>?;
    if (alertStream != null) {
      iconWidget = StreamBuilder<bool>(
        stream: alertStream,
        builder: (context, snapshot) {
          final showAlert = snapshot.data ?? false;
          return Badge(
            isLabelVisible: showAlert,
            backgroundColor: Colors.red,
            label: const Text(
              '!',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            child: baseIcon,
          );
        },
      );
    }

    if (badgeStream == null) {
      return iconWidget;
    }

    return StreamBuilder<int>(
      stream: badgeStream,
      builder: (context, snapshot) {
        // Handle stream errors gracefully

        final count = snapshot.data ?? 0;
        return Badge(
          isLabelVisible: count > 0,
          label: Text(
            count > 99 ? '99+' : count.toString(),
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
            ),
          ),
          backgroundColor: Colors.red,
          child: iconWidget,
        );
      },
    );
  }
}
