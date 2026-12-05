import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:ngy_app/services/meal_reminder_service.dart';
import '../providers/chat_notification_settings_provider.dart';
import '../providers/login_manager.dart';
import '../providers/user_provider.dart';
import '../utils/dialog_utils.dart';
import '../widgets/app_bar_with_back.dart';

class ProfilePage extends StatefulWidget {
  final String userId;

  const ProfilePage({super.key, required this.userId});

  @override
  createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  static const String _chatNotificationsTitle =
      'Sohbet Bildirimleri (Bu Cihaz)';
  static const String _chatNotificationsSubtitle =
      'Yeni mesajlar ve ifadeler için bu cihazda bildirim al. Kapatınca '
      'mesajlar sohbete yine gelir; yalnızca bu cihaza bildirim gelmez.';
  static const String _chatNotificationsOffMessage =
      'Bu cihazda sohbet bildirimleri kapatıldı. Mesajlar sohbete gelmeye '
      'devam eder; diğer cihazlarınızın bildirimleri değişmez.';
  static const String _chatNotificationsOnMessage =
      'Bu cihazda sohbet bildirimleri açıldı.';
  static const String _chatNotificationsPendingNote =
      '\n\nAyar bu cihaza kaydedildi ancak sunucuya henüz iletilemedi; '
      'internet bağlantısı gelince geçerli olacak.';
  static const String _chatNotificationsErrorMessage =
      'Ayar kaydedilemedi. Lütfen tekrar deneyiniz.';

  final _nameController = TextEditingController();
  final _surnameController = TextEditingController();
  final _ageController = TextEditingController();
  bool _isLoading = true;
  bool _isResettingPassword = false;
  bool _mealNotificationsEnabled = true;
  bool _announcementNotificationsEnabled = true; // Default to true
  bool? _chatNotificationsEnabled;
  late final ChatNotificationSettingsProvider _chatSettings;
  DateTime? _createDate;

  String _formatTimestamp(Timestamp timestamp) {
    final date = timestamp.toDate();
    return DateFormat('dd.MM.yyyy HH:mm').format(date);
  }

  @override
  void initState() {
    super.initState();
    _chatSettings = Provider.of<ChatNotificationSettingsProvider>(context,
        listen: false);
    _loadUserData();
  }

  Future<void> _loadUserData() async {
    try {
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(widget.userId)
          .get();
      final data = userDoc.data();
      if (data != null) {
        _nameController.text = data['name'] ?? '';
        _surnameController.text = data['surname'] ?? '';
        _ageController.text = data['age']?.toString() ?? '';
        _createDate = data['createDate'] != null 
          ? (data['createDate'] as Timestamp).toDate() 
          : (data['createdAt'] != null 
              ? (data['createdAt'] as Timestamp).toDate() 
              : null);
        setState(() {
          _mealNotificationsEnabled = data['mealNotificationsEnabled'] ?? true;
          _announcementNotificationsEnabled = data['announcementNotificationsEnabled'] ?? true;
        });
      }
    } catch (e) {
    }
    final bool? chatNotificationsEnabled =
        await _loadChatNotificationsEnabled();
    if (!mounted) return;
    setState(() {
      _chatNotificationsEnabled = chatNotificationsEnabled;
      _isLoading = false;
    });
  }

  Future<bool?> _loadChatNotificationsEnabled() async {
    if (!_chatSettings.canMuteOnThisDevice(widget.userId)) return null;
    try {
      return !await _chatSettings.isMutedOnThisDevice();
    } catch (e) {
      return null;
    }
  }

  Future<void> _setChatNotificationsEnabled(bool enabled) async {
    LoadingDialog? loading;
    if (mounted) {
      loading = DialogUtils.openLoading(context, message: 'Kaydediliyor...');
    }
    try {
      final bool applied = await _chatSettings.setMutedOnThisDevice(!enabled);
      loading?.close();
      if (!mounted) return;
      setState(() => _chatNotificationsEnabled = enabled);
      await DialogUtils.openInfo(
        context,
        title: _chatNotificationsTitle,
        message: (enabled
                ? _chatNotificationsOnMessage
                : _chatNotificationsOffMessage) +
            (applied ? '' : _chatNotificationsPendingNote),
      );
    } catch (e) {
      loading?.close();
      if (!mounted) return;
      await DialogUtils.openError(
        context,
        title: 'Hata',
        message: _chatNotificationsErrorMessage,
      );
    } finally {
      loading?.close();
    }
  }

  Future<void> _saveUserData() async {
    if (_ageController.text.isEmpty) {
      _showInfoDialog('Lütfen tüm alanları doldurun.');
      return;
    }
    setState(() => _isLoading = true);
    try {
      int? age = int.tryParse(_ageController.text);
      if (age == null) {
        _showInfoDialog('Lütfen Yaş alanına geçerli bir sayı giriniz.');
        setState(() {
          _isLoading = false;
        });
        return;
      }
      await FirebaseFirestore.instance
          .collection('users')
          .doc(widget.userId)
          .set({
        'age': age,
        'mealNotificationsEnabled': _mealNotificationsEnabled,
        'announcementNotificationsEnabled': _announcementNotificationsEnabled,
      }, SetOptions(merge: true));
    } catch (e) {
    }
    setState(() {
      _isLoading = false;
    });
    _showInfoDialog('Bilgiler güncellendi!');
  }


  Future<void> _requestAccountDeletion() async {
    if (!mounted) return;

    final firstConfirm = await DialogUtils.openConfirm(
      context,
      title: 'Hesap Silme Talebi',
      message:
          'Hesabınız ve ilişkili tüm verileriniz silinmek üzere işaretlenecektir. '
          'Bu işlemden sonra hesabınıza giriş yapamayacaksınız. '
          'Devam etmek istediğinize emin misiniz?',
      confirmText: 'Evet, devam et',
      cancelText: 'Vazgeç',
    );

    if (!firstConfirm) return;
    if (!mounted) return;

    final secondConfirm = await DialogUtils.openConfirm(
      context,
      title: 'Son Onay',
      message:
          'Bu işlem geri alınamaz. Hesabınız kalıcı olarak silinmek üzere '
          'işaretlenecek ve bir daha giriş yapamayacaksınız. '
          'Gerçekten emin misiniz?',
      confirmText: 'Evet, hesabımı sil',
      cancelText: 'Vazgeç',
    );

    if (!secondConfirm) return;
    if (!mounted) return;

    final UserProvider userProvider =
        Provider.of<UserProvider>(context, listen: false);
    final LoginProvider loginProvider =
        Provider.of<LoginProvider>(context, listen: false);
    LoadingDialog? loading;
    try {
      if (mounted) {
        loading = DialogUtils.openLoading(context, message: 'İşlem yapılıyor...');
      }

      await userProvider.requestAccountRemoval(userId: widget.userId);
      // Talep sunucuda: bu cihazın bildirimleri ve hatırlatmaları da kapanır.
      await loginProvider.signOut();

      loading?.close();

      if (mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (e) {
      loading?.close();
      if (mounted) {
        DialogUtils.openError(
          context,
          title: 'Hata',
          message: 'İşlem sırasında bir hata oluştu. İnternet bağlantınızı '
              'kontrol edip tekrar deneyiniz.',
        );
      }
    }
  }

  /// Sends a password reset link to the signed-in user's own email address.
  ///
  /// The email is never asked for; it is taken from the authenticated account
  /// inside [UserProvider.sendPasswordResetEmailToCurrentUser].
  Future<void> _resetPassword() async {
    if (!mounted) return;

    final confirmed = await DialogUtils.openConfirm(
      context,
      title: 'Şifre Sıfırla',
      message:
          'Şifre sıfırlama bağlantısı hesabınıza kayıtlı e-posta adresinize gönderilecek. Onaylıyor musunuz?',
      confirmText: 'Gönder',
      cancelText: 'Vazgeç',
    );

    if (!confirmed) return;
    if (!mounted) return;

    setState(() => _isResettingPassword = true);

    final userProvider = Provider.of<UserProvider>(context, listen: false);

    LoadingDialog? loading;
    try {
      if (mounted) {
        loading = DialogUtils.openLoading(context, message: 'İşlem yapılıyor...');
      }

      await userProvider.sendPasswordResetEmailToCurrentUser();

      loading?.close();

      if (mounted) {
        await DialogUtils.openInfo(
          context,
          title: 'Başarılı',
          message:
              'Şifre sıfırlama bağlantısı e-posta adresinize başarıyla gönderilmiştir.',
        );
      }
    } catch (e) {
      loading?.close();
      if (mounted) {
        await DialogUtils.openError(
          context,
          title: 'Hata',
          message: e is Exception
              ? e.toString().replaceFirst('Exception: ', '')
              : 'Şifre sıfırlama işlemi başarısız oldu. Lütfen tekrar deneyiniz.',
        );
      }
    } finally {
      if (mounted) setState(() => _isResettingPassword = false);
    }
  }

  void _showInfoDialog(String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Tamam'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final buttonWidth = MediaQuery.of(context).size.width * 0.33;
    final bool? chatNotificationsEnabled = _chatNotificationsEnabled;

    return Scaffold(
      appBar: AppBarWithBack(
        title: 'Profilim',
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Kişisel Bilgiler',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _nameController,
                    readOnly: true,
                    enabled: false,
                    decoration: const InputDecoration(
                      labelText: 'Ad',
                      helperText: 'Ad bilgisi değiştirilemez',
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _surnameController,
                    readOnly: true,
                    enabled: false,
                    decoration: const InputDecoration(
                      labelText: 'Soyad',
                      helperText: 'Soyad bilgisi değiştirilemez',
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _ageController,
                    decoration: const InputDecoration(labelText: 'Yaş'),
                    keyboardType: TextInputType.number,
                  ),
                  if (_createDate != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      'Hesap Oluşturma Tarihi: ${_formatTimestamp(Timestamp.fromDate(_createDate!))}',
                      style: const TextStyle(
                        color: Colors.grey,
                        fontSize: 14,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  const Text(
                    'Bildirim Ayarları',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  SwitchListTile(
                    title: const Text('Öğün Hatırlatmaları'),
                    subtitle: const Text('Öğün zamanı geçtiğinde bildirim al'),
                    value: _mealNotificationsEnabled,
                    onChanged: (bool value) async {
                      setState(() {
                        _mealNotificationsEnabled = value;
                      });
                      
                      // Save preference immediately
                      await FirebaseFirestore.instance
                          .collection('users')
                          .doc(widget.userId)
                          .set({
                        'mealNotificationsEnabled': value,
                      }, SetOptions(merge: true));
                      
                      // Schedule or cancel meal reminders based on toggle
                      final reminderService = MealReminderService();
                      if (value) {
                        // User enabled notifications - schedule reminders
                        await reminderService.scheduleMealReminders(widget.userId);
                        if (!mounted) return;
                        _showInfoDialog('Öğün hatırlatmaları etkinleştirildi.');
                      } else {
                        // User disabled notifications - cancel all reminders
                        await reminderService.cancelAllMealReminders();
                        if (!mounted) return;
                        _showInfoDialog('Öğün hatırlatmaları devre dışı bırakıldı.');
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    title: const Text('Duyuru Bildirimleri'),
                    subtitle: const Text('Yeni duyurular için bildirim al'),
                    value: _announcementNotificationsEnabled,
                    onChanged: (bool value) async {
                      setState(() {
                        _announcementNotificationsEnabled = value;
                      });
                      
                      // Save preference immediately
                      await FirebaseFirestore.instance
                          .collection('users')
                          .doc(widget.userId)
                          .set({
                        'announcementNotificationsEnabled': value,
                      }, SetOptions(merge: true));
                      
                      if (!mounted) return;
                      if (value) {
                        _showInfoDialog('Duyuru bildirimleri etkinleştirildi.');
                      } else {
                        _showInfoDialog('Duyuru bildirimleri devre dışı bırakıldı.');
                      }
                    },
                  ),
                  if (chatNotificationsEnabled != null) ...[
                    const SizedBox(height: 8),
                    SwitchListTile(
                      title: const Text(_chatNotificationsTitle),
                      subtitle: const Text(_chatNotificationsSubtitle),
                      value: chatNotificationsEnabled,
                      onChanged: _setChatNotificationsEnabled,
                    ),
                  ],
                  const SizedBox(height: 24),
                  Column(
                    children: [
                      Align(
                        alignment: Alignment.center,
                        child: SizedBox(
                          width: buttonWidth,
                          child: ElevatedButton.icon(
                            onPressed: _saveUserData,
                            icon: const Icon(Icons.save),
                            label: const Text('Kaydet'),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.center,
                        child: SizedBox(
                          width: buttonWidth,
                          child: ElevatedButton.icon(
                            onPressed:
                                _isResettingPassword ? null : _resetPassword,
                            icon: const Icon(Icons.lock_reset),
                            label: const Text('Şifre Sıfırla'),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 48),
                  const Divider(),
                  const SizedBox(height: 16),
                  Align(
                    alignment: Alignment.center,
                    child: TextButton.icon(
                      onPressed: _requestAccountDeletion,
                      icon: const Icon(Icons.delete_forever, color: Colors.red),
                      label: const Text(
                        'Hesabımı ve ilişkili tüm verileri sil',
                        style: TextStyle(color: Colors.red),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
