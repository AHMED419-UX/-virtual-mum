import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/api/api_client.dart';
import 'core/models/models.dart';
import 'core/services/notification_service.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/url_cleaner.dart';
import 'core/widgets/cosmic_backdrop.dart';
import 'features/chat/chat_screen.dart';
import 'features/daily/daily_hub_screen.dart';
import 'features/memory_vault/memory_vault_screen.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/reminders/reminders_screen.dart';
import 'features/safety_social/safety_social_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
  UserProfile? _user;
  String? _initialAuthError;
  bool _bootstrapping = true;

  @override
  void initState() {
    super.initState();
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

    if (widget.initialUserOverride != null) {
      _user = widget.initialUserOverride;
      _bootstrapping = false;
    } else {
      _bootstrap();
    }
  }

  Future<void> _bootstrap() async {
    if (widget.enableNotifications) {
      // Initialize notifications in the background so startup & first frame aren't delayed
      unawaited(
        NotificationService.instance.init(
          onAction: (reminderId, action) async {
            try {
              await _apiClient.reminderAction(
                reminderId: reminderId,
                action: action,
              );
            } catch (_) {}
          },
        ),
      );
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final savedUrl = prefs.getString('backend_url');
      if (savedUrl != null && savedUrl.isNotEmpty) {
        _apiClient.baseUrl = savedUrl;
      }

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
      await prefs.setString('backend_url', baseUrl);
      if (_apiClient.sessionToken != null) {
        await prefs.setString('session_token', _apiClient.sessionToken!);
      }
    } catch (_) {}
    if (mounted) {
      setState(() => _user = user);
    }
  }

  Future<void> _logout() async {
    _apiClient.sessionToken = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('user_id');
      await prefs.remove('session_token');
    } catch (_) {}
    if (mounted) {
      setState(() => _user = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final localeStr = _user?.locale ?? 'ar';
    final isRtl = localeStr.startsWith('ar');

    return MaterialApp(
      title: 'Virtual Mum',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme(),
      home: AmbientMotionScope(
        enabled: widget.enableAmbientMotion,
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
                        onUserUpdated: (u) => setState(() => _user = u),
                        onLogout: _logout,
                      ),
          ),
        ),
      ),
    );
  }
}

class _HomeShell extends StatefulWidget {
  final VirtualMumApiClient apiClient;
  final UserProfile user;
  final void Function(UserProfile) onUserUpdated;
  final VoidCallback onLogout;

  const _HomeShell({
    required this.apiClient,
    required this.user,
    required this.onUserUpdated,
    required this.onLogout,
  });

  @override
  State<_HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<_HomeShell> {
  int _tabIndex = 0;
  final Set<int> _loadedTabs = {0};
  final ValueNotifier<int> _remindersRefresh = ValueNotifier<int>(0);
  final ValueNotifier<int> _dailyRefresh = ValueNotifier<int>(0);
  final ValueNotifier<int> _memoriesRefresh = ValueNotifier<int>(0);

  @override
  void dispose() {
    _remindersRefresh.dispose();
    _dailyRefresh.dispose();
    _memoriesRefresh.dispose();
    super.dispose();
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
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: Row(
          children: [
            const Icon(Icons.favorite_rounded, color: AppTheme.coral, size: 22),
            const SizedBox(width: 8),
            const Text(
              'Virtual Mum',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            if (widget.user.googleLinked) ...[
              const SizedBox(width: 8),
              Tooltip(
                message: widget.user.email ?? 'مربوط بحساب Google',
                child: const Icon(
                  Icons.verified_user_rounded,
                  color: AppTheme.teal,
                  size: 18,
                ),
              ),
            ],
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'تبديل الحساب',
            icon: const Icon(Icons.logout_rounded),
            onPressed: widget.onLogout,
          ),
        ],
      ),
      body: IndexedStack(
        index: _tabIndex,
        children: [
          ChatScreen(
            apiClient: widget.apiClient,
            user: widget.user,
            onUserUpdated: widget.onUserUpdated,
            onRemindersOrMemoriesUpdated: _notifyChatUpdatedOthers,
          ),
          _loadedTabs.contains(1)
              ? RemindersScreen(
                  apiClient: widget.apiClient,
                  user: widget.user,
                  onUserUpdated: widget.onUserUpdated,
                  refreshTrigger: _remindersRefresh,
                )
              : const SizedBox.shrink(),
          _loadedTabs.contains(2)
              ? DailyHubScreen(
                  apiClient: widget.apiClient,
                  user: widget.user,
                  refreshTrigger: _dailyRefresh,
                )
              : const SizedBox.shrink(),
          _loadedTabs.contains(3)
              ? MemoryVaultScreen(
                  apiClient: widget.apiClient,
                  user: widget.user,
                  refreshTrigger: _memoriesRefresh,
                )
              : const SizedBox.shrink(),
          _loadedTabs.contains(4)
              ? SafetySocialScreen(
                  apiClient: widget.apiClient,
                  user: widget.user,
                  onUserUpdated: widget.onUserUpdated,
                  onAccountDeleted: widget.onLogout,
                )
              : const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: _selectTab,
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
            label: 'الذاكرة',
          ),
          NavigationDestination(
            icon: Icon(Icons.shield_outlined),
            selectedIcon: Icon(Icons.shield),
            label: 'الأمان والرادار',
          ),
        ],
      ),
    );
  }
}
