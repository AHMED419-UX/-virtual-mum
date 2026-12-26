import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/api/api_client.dart';
import 'core/models/models.dart';
import 'core/services/notification_service.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/google_oauth_helper.dart';
import 'core/utils/push_helper.dart';
import 'core/utils/url_cleaner.dart';
import 'core/widgets/cosmic_backdrop.dart';
import 'core/widgets/focus_start_sheet.dart';
import 'core/widgets/legal_support_sheets.dart';
import 'core/widgets/seasonal_ui.dart';
import 'features/chat/chat_screen.dart';
import 'features/daily/daily_hub_screen.dart';
import 'features/memory_vault/memory_vault_screen.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/reminders/reminders_screen.dart';
import 'features/safety_social/safety_social_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: AppTheme.midnight,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const VirtualMumApp());
}

class VirtualMumApp extends StatefulWidget {
  final VirtualMumApiClient? apiClientOverride;
  final UserProfile? initialUserOverride;
  final bool enableNotifications;
  final bool enableAmbientMotion;

  const VirtualMumApp({
    super.key,
    this.apiClientOverride,
    this.initialUserOverride,
    this.enableNotifications = true,
    this.enableAmbientMotion = true,
  });

  @override
  State<VirtualMumApp> createState() => _VirtualMumAppState();
}

class _VirtualMumAppState extends State<VirtualMumApp> {
  late final VirtualMumApiClient _apiClient;
  late final ThemeModeController _themeController;
  UserProfile? _user;
  String? _initialAuthError;
  bool _bootstrapping = true;

  @override
  void initState() {
    super.initState();
    _themeController = ThemeModeController();
    const envUrl = String.fromEnvironment('API_BASE_URL');
    final isHostedWeb = kIsWeb &&
        Uri.base.host != 'localhost' &&
        Uri.base.host != '127.0.0.1';
    final defaultUrl = envUrl.isNotEmpty
        ? envUrl
        : isHostedWeb
            ? Uri.base.origin
            : ((!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
                  ? 'http://10.0.2.2:8000'
                  : 'http://127.0.0.1:8000');
    _apiClient = widget.apiClientOverride ?? VirtualMumApiClient(baseUrl: defaultUrl);
    _apiClient.onUnauthorized = () {
      if (mounted && _user != null) {
        _logout(expired: true);
      }
    };

    if (widget.initialUserOverride != null) {
      _user = widget.initialUserOverride;
      _bootstrapping = false;
    } else {
      _bootstrap();
    }
  }

  @override
  void dispose() {
    _themeController.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _themeController.loadFromPrefs(prefs);
      // Remove any legacy persisted backend_url override without blocking first frame
      unawaited(prefs.remove('backend_url'));

      if (kIsWeb) {
        final googleToken = Uri.base.queryParameters['google_token'];
        final authError = Uri.base.queryParameters['auth_error'];
        if (googleToken != null && googleToken.isNotEmpty) {
          clearAuthQueryParams();
          try {
            final googleUser = await _apiClient.exchangeGoogleToken(googleToken);
            await prefs.setString('user_id', googleUser.id);
            if (_apiClient.sessionToken != null) {
              await prefs.setString('session_token', _apiClient.sessionToken!);
            }
            if (mounted) {
              setState(() {
                _user = googleUser;
                _bootstrapping = false;
              });
              return;
            }
          } catch (_) {
            // Token expired or invalid on manual reload; fall back to stored user_id
          }
        } else if (authError != null && authError.isNotEmpty) {
          clearAuthQueryParams();
          _initialAuthError = authError == 'google_oauth_not_configured'
              ? 'تسجيل الدخول بحساب Google يحتاج تفعيل GOOGLE_CLIENT_ID في Vercel أولاً.'
              : 'تعذر إتمام تسجيل الدخول بحساب Google ($authError).';
        }
      }

      final savedUserId = prefs.getString('user_id');
      final savedToken = prefs.getString('session_token');
      if (savedUserId != null &&
          savedUserId.isNotEmpty &&
          savedToken != null &&
          savedToken.isNotEmpty) {
        _apiClient.sessionToken = savedToken;
        try {
          final loaded = await _apiClient.getUser(savedUserId);
          if (mounted) {
            setState(() {
              _user = loaded;
              _bootstrapping = false;
            });
            return;
          }
        } catch (_) {
          // Session invalid or expired: clear stale tokens cleanly
          _apiClient.sessionToken = null;
          await prefs.remove('user_id');
          await prefs.remove('session_token');
        }
      } else {
        await prefs.remove('user_id');
        await prefs.remove('session_token');
      }
    } catch (_) {
      // Fall back to onboarding if backend or user not found
    }

    if (mounted) {
      setState(() => _bootstrapping = false);
    }
  }

  Future<void> _handleOnboarded(UserProfile user, String baseUrl) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('user_id', user.id);
      unawaited(prefs.remove('backend_url'));
      if (_apiClient.sessionToken != null) {
        await prefs.setString('session_token', _apiClient.sessionToken!);
      }
    } catch (_) {}
    if (mounted) {
      setState(() => _user = user);
    }
  }

  Future<void> _logout({bool expired = false}) async {
    _apiClient.sessionToken = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('user_id');
      await prefs.remove('session_token');
    } catch (_) {}
    if (mounted) {
      setState(() {
        _user = null;
        if (expired) {
          _initialAuthError = 'انتهت صلاحية الجلسة — سجل دخولك مرة أخرى للمتابعة.';
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final localeStr = _user?.locale ?? 'ar';
    final isRtl = localeStr.startsWith('ar');

    return ThemeModeScope(
      controller: _themeController,
      child: ValueListenableBuilder<ThemeMode>(
        valueListenable: _themeController,
        builder: (context, themeMode, _) {
          return MaterialApp(
            title: 'Virtual Mum',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme(),
            darkTheme: AppTheme.darkTheme(),
            themeMode: themeMode,
            home: AmbientMotionScope(
              enabled: widget.enableAmbientMotion && !kIsWeb,
              child: CosmicAuroraBackdrop(
                roastingMode: _user?.baselineRole == 'roasting_mum',
                child: Directionality(
                  textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
                  child: _bootstrapping
                      ? const Scaffold(
                          backgroundColor: Colors.transparent,
                          body: Center(child: CircularProgressIndicator()),
                        )
                      : _user == null
                          ? OnboardingScreen(
                              apiClient: _apiClient,
                              onCompleted: _handleOnboarded,
                              initialAuthError: _initialAuthError,
                            )
                          : _HomeShell(
                              apiClient: _apiClient,
                              user: _user!,
                              enableBackgroundSync: widget.enableNotifications,
                              onUserUpdated: (u) => setState(() => _user = u),
                              onLogout: () => _logout(),
                            ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _HomeShell extends StatefulWidget {
  final VirtualMumApiClient apiClient;
  final UserProfile user;
  final bool enableBackgroundSync;
  final void Function(UserProfile) onUserUpdated;
  final VoidCallback onLogout;

  const _HomeShell({
    required this.apiClient,
    required this.user,
    this.enableBackgroundSync = true,
    required this.onUserUpdated,
    required this.onLogout,
  });

  @override
  State<_HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<_HomeShell> with WidgetsBindingObserver {
  int _tabIndex = 0;
  final Set<int> _loadedTabs = {0};
  final ValueNotifier<int> _remindersRefresh = ValueNotifier<int>(0);
  final ValueNotifier<int> _dailyRefresh = ValueNotifier<int>(0);
  final ValueNotifier<int> _memoriesRefresh = ValueNotifier<int>(0);
  final ValueNotifier<int> _chatClearSignal = ValueNotifier<int>(0);
  bool _termsPrompted = false;
  bool _showPushNudge = false;
  bool _pushNotificationsReady = false;
  bool _enablingPush = false;
  String _cachedVapidKey = '';
  Timer? _dueCheckTimer;
  Timer? _bootSyncTimer;
  late FocusSessionController _focusController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _focusController = FocusSessionController(
      apiClient: widget.apiClient,
      userId: widget.user.id,
      onConfirmLinkedTaskDone: _completeLinkedTask,
    );
    unawaited(_focusController.restore());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.user.termsAcceptedAt == null && !_termsPrompted) {
        _termsPrompted = true;
        _enforceTermsDialog();
      }
      if (widget.enableBackgroundSync) {
        // Defer non-critical notification plugin init and VAPID/due polling slightly after first paint
        unawaited(
          NotificationService.instance.init(
            onAction: (reminderId, action) async {
              try {
                await widget.apiClient.reminderAction(
                  reminderId: reminderId,
                  action: action,
                );
              } catch (_) {}
            },
          ),
        );
        _bootSyncTimer = Timer(
          const Duration(milliseconds: 200),
          () {
            if (mounted) _syncPushAndCheckDue();
          },
        );
        _dueCheckTimer = Timer.periodic(
          const Duration(seconds: 45),
          (_) => _checkDueOnly(),
        );
      }
    });
  }

  @override
  void didUpdateWidget(covariant _HomeShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.id != widget.user.id) {
      _focusController.dispose();
      _focusController = FocusSessionController(
        apiClient: widget.apiClient,
        userId: widget.user.id,
        onConfirmLinkedTaskDone: _completeLinkedTask,
      );
      unawaited(_focusController.restore());
    }
  }

  Future<void> _completeLinkedTask(String sourceType, String? sourceId) async {
    if (sourceId == null || sourceId.isEmpty) return;
    try {
      if (sourceType == 'reminder') {
        await widget.apiClient.reminderAction(
          reminderId: sourceId,
          action: 'done',
        );
        _remindersRefresh.value++;
      } else if (sourceType == 'daily_plan') {
        await widget.apiClient.toggleDailyPlanItemDone(
          userId: widget.user.id,
          itemId: sourceId,
          isDone: true,
        );
        _dailyRefresh.value++;
        _remindersRefresh.value++;
      }
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_focusController.onAppResumed());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _bootSyncTimer?.cancel();
    _dueCheckTimer?.cancel();
    _focusController.dispose();
    _remindersRefresh.dispose();
    _dailyRefresh.dispose();
    _memoriesRefresh.dispose();
    _chatClearSignal.dispose();
    super.dispose();
  }

  Future<void> _enforceTermsDialog() async {
    bool agreed = false;
    bool guardian = widget.user.guardianConsent;
    final needsGuardian = (widget.user.age ?? 18) < 18;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('تأكيد الشروط والخصوصية'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'لإتمام حماية حسابك والالتزام بالخصوصية (الحد الأدنى 13 عاماً)، يرجى مراجعة الشروط والموافقة للمتابعة.',
                style: TextStyle(fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => showPrivacyPolicySheet(
                      ctx,
                      baseUrl: widget.apiClient.baseUrl,
                    ),
                    child: const Text('سياسة الخصوصية'),
                  ),
                  TextButton(
                    onPressed: () => showTermsOfServiceSheet(
                      ctx,
                      baseUrl: widget.apiClient.baseUrl,
                    ),
                    child: const Text('شروط الاستخدام'),
                  ),
                ],
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: agreed,
                onChanged: (v) => setDialogState(() => agreed = v ?? false),
                title: const Text(
                  'أوافق على شروط الاستخدام وسياسة الخصوصية',
                  style: TextStyle(fontSize: 13),
                ),
              ),
              if (needsGuardian)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: guardian,
                  onChanged: (v) => setDialogState(() => guardian = v ?? false),
                  title: const Text(
                    'أقر بموافقة ولي الأمر (13 – 17 عاماً)',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                widget.onLogout();
              },
              child: const Text('تسجيل خروج'),
            ),
            FilledButton(
              onPressed: (!agreed || (needsGuardian && !guardian))
                  ? null
                  : () async {
                      try {
                        final updated = await widget.apiClient.updateConsents(
                          widget.user.id,
                          termsAccepted: true,
                          guardianConsent: needsGuardian ? guardian : null,
                        );
                        widget.onUserUpdated(updated);
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (_) {}
                    },
              child: const Text('موافق وأتابع'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _syncPushAndCheckDue() async {
    await _checkDueOnly();
    if (!kIsWeb) return;
    try {
      final status = await getBrowserPushStatus();
      final supported = status['supported'] == true;
      final perm = status['permission']?.toString() ?? 'default';
      final subscribed = status['subscribed'] == true;
      if (supported && _cachedVapidKey.isEmpty) {
        try {
          _cachedVapidKey = await widget.apiClient.getVapidPublicKey();
        } catch (_) {}
      }
      if (supported && perm == 'granted' && _cachedVapidKey.isNotEmpty) {
        final subRes = await subscribeBrowserWebPush(_cachedVapidKey);
        if (subRes['ok'] == true && subRes['endpoint'] != null) {
          await widget.apiClient.subscribeWebPush(
            userId: widget.user.id,
            endpoint: subRes['endpoint'] as String,
            p256dh: subRes['p256dh'] as String,
            auth: subRes['auth'] as String,
            userAgent: subRes['userAgent'] as String?,
          );
          if (mounted) {
            setState(() {
              _showPushNudge = false;
              _pushNotificationsReady = true;
            });
          }
          return;
        }
      }
      if (mounted && subscribed) {
        setState(() => _pushNotificationsReady = true);
      }
      if (mounted && supported && !subscribed && perm != 'denied') {
        setState(() => _showPushNudge = true);
      }
    } catch (_) {}
  }

  Future<bool> _enablePushFromNudge() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      // Request permission synchronously on user tap before any async HTTP fetch
      final perm = await requestBrowserNotificationPermission();
      if (perm != 'granted') {
        if (mounted) {
          messenger.showSnackBar(
            SnackBar(content: Text(pushErrorFeedback(perm))),
          );
        }
        return false;
      }
      if (mounted) setState(() => _enablingPush = true);
      final vapidKey = _cachedVapidKey.isNotEmpty
          ? _cachedVapidKey
          : await widget.apiClient.getVapidPublicKey();
      if (vapidKey.isNotEmpty) _cachedVapidKey = vapidKey;
      final subRes = await subscribeBrowserWebPush(vapidKey);
      if (subRes['ok'] == true && subRes['endpoint'] != null) {
        await widget.apiClient.subscribeWebPush(
          userId: widget.user.id,
          endpoint: subRes['endpoint'] as String,
          p256dh: subRes['p256dh'] as String,
          auth: subRes['auth'] as String,
          userAgent: subRes['userAgent'] as String?,
        );
        if (mounted) {
          setState(() {
            _showPushNudge = false;
            _pushNotificationsReady = true;
          });
          messenger.showSnackBar(
            const SnackBar(content: Text('تم تفعيل إشعارات الجهاز بنجاح 🔔✅')),
          );
        }
        return true;
      } else if (mounted) {
        final reason = subRes['reason']?.toString() ?? 'unknown';
        final localReady = (subRes['permission']?.toString() ?? perm) == 'granted';
        if (localReady) {
          setState(() {
            _showPushNudge = false;
            _pushNotificationsReady = true;
          });
        }
        messenger.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 7),
            content: Text(pushErrorFeedback(reason, localReady: localReady)),
          ),
        );
        return localReady;
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر تفعيل الإشعارات.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _enablingPush = false);
    }
    return false;
  }

  Future<void> _checkDueOnly() async {
    try {
      final res = await widget.apiClient.checkDueReminders(widget.user.id);
      final dueList = (res['due_reminders'] as List<dynamic>?) ?? const [];
      if (dueList.isNotEmpty && mounted) {
        final first = Map<String, dynamic>.from(dueList.first as Map);
        _remindersRefresh.value++;
        if (kIsWeb && _pushNotificationsReady) {
          await showBrowserLocalNotification(
            title: '⏰ حان الآن موعد التذكير',
            body: first['title']?.toString() ?? 'لديك تذكير مستحق الآن',
            tag: 'vm-due-${first['id'] ?? 'now'}',
          );
        }
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 6),
            content: Text('⏰ حان الآن موعد التذكير: ${first['title']}'),
            action: SnackBarAction(
              label: 'عرض',
              onPressed: () => _selectTab(1),
            ),
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> _confirmSwitchAccount() async {
    final isGuest = !widget.user.googleLinked;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isGuest ? 'تحذير قبل الخروج من حساب الزائر ⚠️' : 'تبديل الحساب؟',
        ),
        content: Text(
          isGuest
              ? 'أنت تستخدم حساب زائر غير مربوط بـ Google. الخروج الآن قد يضيع وصولك إلى محادثاتك وذكرياتك وتذكيراتك على هذا الحساب!\n\nيمكنك ربط حسابك بـ Google الآن لحفظ كل بياناتك واسترجاعها من أي جهاز.'
              : 'سيتم تسجيل خروجك من ${widget.user.email ?? widget.user.displayName}، ويمكنك الرجوع واسترجاع بياناتك في أي وقت.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              widget.onLogout();
            },
            child: Text(
              isGuest ? 'خروج على أي حال' : 'تبديل الحساب',
              style: TextStyle(color: isGuest ? AppTheme.danger : AppTheme.teal),
            ),
          ),
          if (isGuest)
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                launchGoogleSignIn(
                  context: context,
                  apiClient: widget.apiClient,
                  linkUserId: widget.user.id,
                  locale: widget.user.locale,
                  baselineRole: widget.user.baselineRole,
                  userGender: widget.user.userGender,
                  age: widget.user.age,
                  voiceGender: widget.user.voiceGender,
                  termsAccepted: widget.user.termsAcceptedAt != null,
                );
              },
              icon: const Icon(Icons.link_rounded, size: 18),
              label: const Text('ربط بحساب Google الآن'),
            ),
        ],
      ),
    );
  }

  void _selectTab(int idx) {
    final alreadyLoaded = _loadedTabs.contains(idx);
    setState(() {
      _tabIndex = idx;
      _loadedTabs.add(idx);
    });
    // Quietly refresh already-mounted tabs without destroying widget state
    if (alreadyLoaded) {
      if (idx == 1) _remindersRefresh.value++;
      if (idx == 2) _dailyRefresh.value++;
      if (idx == 3) _memoriesRefresh.value++;
    }
  }

  void _notifyChatUpdatedOthers() {
    if (_loadedTabs.contains(1)) _remindersRefresh.value++;
    if (_loadedTabs.contains(2)) _dailyRefresh.value++;
    if (_loadedTabs.contains(3)) _memoriesRefresh.value++;
  }

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    return PopScope(
      canPop: _tabIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _tabIndex != 0) {
          setState(() => _tabIndex = 0);
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
        title: Row(
          children: [
            const AiCompanionOrb(size: 30),
            const SizedBox(width: 9),
            const Text(
              'Virtual Mum',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            if (widget.user.googleLinked) ...[
              const SizedBox(width: 8),
              Tooltip(
                message: widget.user.email ?? 'مربوط بحساب Google',
                child: Icon(
                  Icons.verified_user_rounded,
                  color: p.teal,
                  size: 18,
                ),
              ),
            ],
          ],
        ),
        actions: [
          if (_showPushNudge && kIsWeb && _tabIndex == 1)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 4),
              child: TextButton.icon(
                onPressed: _enablingPush ? null : _enablePushFromNudge,
                icon: Icon(
                  Icons.notifications_active_rounded,
                  size: 18,
                  color: p.coral,
                ),
                label: Text(
                  _enablingPush ? 'جاري...' : 'تفعيل الإشعارات',
                  style: TextStyle(fontSize: 12, color: p.coral),
                ),
              ),
            ),
          const SeasonToggleButton(compact: true),
          const SizedBox(width: 4),
          const ThemeToggleButton(compact: true),
          IconButton(
            tooltip: 'تبديل الحساب',
            icon: const Icon(Icons.logout_rounded),
            onPressed: _confirmSwitchAccount,
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktop = constraints.maxWidth >= 860;
          final isExtendedRail = constraints.maxWidth >= 1120;

          final stack = IndexedStack(
            index: _tabIndex,
            children: [
              ChatScreen(
                apiClient: widget.apiClient,
                user: widget.user,
                onUserUpdated: widget.onUserUpdated,
                onRemindersOrMemoriesUpdated: _notifyChatUpdatedOthers,
                notificationsEnabled: _pushNotificationsReady,
                onEnableNotificationsRequested: _enablePushFromNudge,
                clearSignal: _chatClearSignal,
                focusController: _focusController,
              ),
              _loadedTabs.contains(1)
                  ? RemindersScreen(
                      apiClient: widget.apiClient,
                      user: widget.user,
                      onUserUpdated: widget.onUserUpdated,
                      refreshTrigger: _remindersRefresh,
                      focusController: _focusController,
                      notificationsEnabled: _pushNotificationsReady,
                      onEnableNotificationsRequested: _enablePushFromNudge,
                    )
                  : const SizedBox.shrink(),
              _loadedTabs.contains(2)
                  ? DailyHubScreen(
                      apiClient: widget.apiClient,
                      user: widget.user,
                      onUserUpdated: widget.onUserUpdated,
                      refreshTrigger: _dailyRefresh,
                      onRemindersUpdated: () => _remindersRefresh.value++,
                      notificationsEnabled: _pushNotificationsReady,
                      onEnableNotificationsRequested: _enablePushFromNudge,
                      focusController: _focusController,
                    )
                  : const SizedBox.shrink(),
              _loadedTabs.contains(3)
                  ? MemoryVaultScreen(
                      apiClient: widget.apiClient,
                      user: widget.user,
                      onUserUpdated: widget.onUserUpdated,
                      refreshTrigger: _memoriesRefresh,
                      onConversationCleared: () => _chatClearSignal.value++,
                    )
                  : const SizedBox.shrink(),
              _loadedTabs.contains(4)
                  ? SafetySocialScreen(
                      apiClient: widget.apiClient,
                      user: widget.user,
                      onUserUpdated: widget.onUserUpdated,
                      onAccountDeleted: widget.onLogout,
                      section: SafetyRadarSection.safety,
                    )
                  : const SizedBox.shrink(),
              _loadedTabs.contains(5)
                  ? SafetySocialScreen(
                      apiClient: widget.apiClient,
                      user: widget.user,
                      onUserUpdated: widget.onUserUpdated,
                      onAccountDeleted: widget.onLogout,
                      section: SafetyRadarSection.radar,
                    )
                  : const SizedBox.shrink(),
            ],
          );

          final bodyContent = Column(
            children: [
              FocusActiveBanner(
                controller: _focusController,
                onOpenSheet: () => showFocusSessionSheet(
                  context: context,
                  focusController: _focusController,
                  apiClient: widget.apiClient,
                  userId: widget.user.id,
                  notificationsEnabled: _pushNotificationsReady,
                  onEnableNotificationsRequested: _enablePushFromNudge,
                ),
              ),
              if (_showPushNudge && kIsWeb && _tabIndex != 1)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(14, 6, 14, 2),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: p.primary.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: p.primary.withValues(alpha: 0.28),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.notifications_active_rounded,
                        color: p.primary,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'فعّل إشعارات المتصفح ليصلك التذكير الفعلي في ميعاده حتى عند إغلاق التطبيق.',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                      TextButton(
                        onPressed: _enablingPush ? null : _enablePushFromNudge,
                        child: Text(_enablingPush ? 'جاري...' : 'تفعيل الآن'),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close, size: 16),
                        onPressed: () => setState(() => _showPushNudge = false),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: isDesktop
                    ? Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1120),
                          child: stack,
                        ),
                      )
                    : stack,
              ),
            ],
          );

          if (!isDesktop) return bodyContent;

          return Row(
            children: [
              Container(
                decoration: BoxDecoration(
                  color: p.surfaceElevated.withValues(alpha: p.isDark ? 0.72 : 0.86),
                  border: Border(
                    right: BorderSide(color: p.borderSubtle),
                    left: BorderSide(color: p.borderSubtle),
                  ),
                ),
                child: NavigationRail(
                  backgroundColor: Colors.transparent,
                  extended: isExtendedRail,
                  selectedIndex: _tabIndex,
                  onDestinationSelected: _selectTab,
                  destinations: const [
                    NavigationRailDestination(
                      icon: Icon(Icons.chat_bubble_outline),
                      selectedIcon: Icon(Icons.chat_bubble),
                      label: Text('المحادثة'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.alarm_outlined),
                      selectedIcon: Icon(Icons.alarm),
                      label: Text('التذكيرات'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.wb_sunny_outlined),
                      selectedIcon: Icon(Icons.wb_sunny),
                      label: Text('يومي'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.psychology_outlined),
                      selectedIcon: Icon(Icons.psychology),
                      label: Text('معلوماتي'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.shield_outlined),
                      selectedIcon: Icon(Icons.shield),
                      label: Text('الأمان'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.radar_outlined),
                      selectedIcon: Icon(Icons.radar),
                      label: Text('الرادار'),
                    ),
                  ],
                ),
              ),
              Expanded(child: bodyContent),
            ],
          );
        },
      ),
      bottomNavigationBar: MediaQuery.sizeOf(context).width >= 860
          ? null
          : NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: _selectTab,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline),
            selectedIcon: Icon(Icons.chat_bubble),
            label: 'المحادثة',
          ),
          NavigationDestination(
            icon: Icon(Icons.alarm_outlined),
            selectedIcon: Icon(Icons.alarm),
            label: 'التذكيرات',
          ),
          NavigationDestination(
            icon: Icon(Icons.wb_sunny_outlined),
            selectedIcon: Icon(Icons.wb_sunny),
            label: 'يومي',
          ),
          NavigationDestination(
            icon: Icon(Icons.psychology_outlined),
            selectedIcon: Icon(Icons.psychology),
            label: 'معلوماتي',
          ),
          NavigationDestination(
            icon: Icon(Icons.shield_outlined),
            selectedIcon: Icon(Icons.shield),
            label: 'الأمان',
          ),
          NavigationDestination(
            icon: Icon(Icons.radar_outlined),
            selectedIcon: Icon(Icons.radar),
            label: 'الرادار',
          ),
        ],
      ),
        ),
      ),
    );
  }
}
