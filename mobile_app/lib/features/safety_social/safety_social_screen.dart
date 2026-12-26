import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/voice_helper.dart';
import '../../core/widgets/cosmic_backdrop.dart';
import '../../core/widgets/legal_support_sheets.dart';

enum SafetyRadarSection { all, safety, radar }

class SafetySocialScreen extends StatefulWidget {
  final VirtualMumApiClient apiClient;
  final UserProfile user;
  final void Function(UserProfile updated) onUserUpdated;
  final VoidCallback? onAccountDeleted;
  final SafetyRadarSection section;
  final bool enableGpsLookup;

  const SafetySocialScreen({
    super.key,
    required this.apiClient,
    required this.user,
    required this.onUserUpdated,
    this.onAccountDeleted,
    this.section = SafetyRadarSection.all,
    this.enableGpsLookup = true,
  });

  @override
  State<SafetySocialScreen> createState() => _SafetySocialScreenState();
}

class _SafetySocialScreenState extends State<SafetySocialScreen> {
  List<EmergencyContactModel> _contacts = [];
  List<NearbyUserModel> _nearbyUsers = [];
  List<FriendshipModel> _friendships = [];
  List<SharedGoalModel> _goals = [];
  List<BlockedUserModel> _blockedUsers = [];
  Map<String, dynamic>? _lastSosResult;
  String? _loadError;
  bool _loading = true;
  bool _sosSending = false;
  bool _radarLoading = false;
  int _allLoadGen = 0;
  late bool _locationConsent;
  late bool _radarOptIn;
  late bool _ageVerified18;
  late bool _radarNightHide;
  late String _userGender;
  late String _voiceGender;
  late int _age;
  final _goalCtrl = TextEditingController();
  final _ageCtrl = TextEditingController();

  // Default fallback coordinates (Cairo) used only if device GPS is unavailable in emulator/desktop
  double _lat = 30.0444;
  double _lon = 31.2357;

  @override
  void initState() {
    super.initState();
    _locationConsent = widget.user.locationConsent;
    _radarOptIn = widget.user.radarOptIn;
    _ageVerified18 = widget.user.ageVerified18;
    _radarNightHide = widget.user.radarNightHide;
    _userGender = widget.user.userGender;
    _voiceGender = widget.user.voiceGender;
    _age = widget.user.age ?? (_ageVerified18 ? 20 : 18);
    _ageCtrl.text = widget.user.age?.toString() ?? '';
    _loadAll();
  }

  @override
  void dispose() {
    _goalCtrl.dispose();
    _ageCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveIdentityProfile() async {
    try {
      final parsedAge = int.tryParse(_ageCtrl.text.trim()) ?? _age;
      final clampedAge = parsedAge.clamp(13, 110);
      final updated = await widget.apiClient.updateConsents(
        widget.user.id,
        userGender: _userGender,
        age: clampedAge,
        voiceGender: _voiceGender,
      );
      if (!mounted) return;
      setState(() {
        _age = updated.age ?? clampedAge;
        _ageCtrl.text = _age.toString();
        _userGender = updated.userGender;
        _voiceGender = updated.voiceGender;
        _ageVerified18 = updated.ageVerified18;
        _radarOptIn = updated.radarOptIn;
      });
      widget.onUserUpdated(updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ بيانات العمر والنوع والصوت ✅')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر حفظ البيانات.'))),
        );
      }
    }
  }

  Future<void> _refreshGps() async {
    if (!widget.enableGpsLookup) return;
    try {
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        await Geolocator.requestPermission();
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 5),
        ),
      );
      _lat = pos.latitude;
      _lon = pos.longitude;
    } catch (_) {
      // Keep fallback coordinates if running on desktop/emulator without GPS hardware
    }
  }

  Future<void> _loadAll() async {
    final gen = ++_allLoadGen;
    if (mounted) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      final showSafety = widget.section != SafetyRadarSection.radar;
      final showRadar = widget.section != SafetyRadarSection.safety;

      final contactsFut = showSafety
          ? widget.apiClient.getEmergencyContacts(widget.user.id)
          : Future.value(_contacts);
      final friendsFut = showRadar
          ? widget.apiClient.listFriends(widget.user.id)
          : Future.value(_friendships);
      final goalsFut = showRadar
          ? widget.apiClient.listGoals(widget.user.id)
          : Future.value(_goals);
      final blockedFut = showRadar
          ? widget.apiClient.listBlockedUsers(widget.user.id)
          : Future.value(_blockedUsers);

      final results = await Future.wait([
        contactsFut,
        friendsFut,
        goalsFut,
        blockedFut,
      ]);
      if (mounted && gen == _allLoadGen) {
        setState(() {
          _contacts = results[0] as List<EmergencyContactModel>;
          _friendships = results[1] as List<FriendshipModel>;
          _goals = results[2] as List<SharedGoalModel>;
          _blockedUsers = results[3] as List<BlockedUserModel>;
          _loading = false;
          _loadError = null;
        });
      }
    } catch (_) {
      if (mounted && gen == _allLoadGen) {
        setState(() {
          _loading = false;
          _loadError =
              'تعذر الاتصال بالخادم — تحقق من الإنترنت أو جرّب مرة أخرى.';
        });
      }
    }
  }

  Future<void> _toggleLocationConsent(bool val) async {
    try {
      final updated = await widget.apiClient.updateConsents(
        widget.user.id,
        locationConsent: val,
      );
      if (!mounted) return;
      setState(() => _locationConsent = updated.locationConsent);
      widget.onUserUpdated(updated);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر تحديث الإذن.'))),
        );
      }
    }
  }

  Future<void> _toggleRadarOptIn(bool val) async {
    if (val && !_ageVerified18) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يرجى تفعيل تأكيد العمر (18+) أولاً لحماية الأمان في الرادار.'),
        ),
      );
      return;
    }
    try {
      final updated = await widget.apiClient.updateConsents(
        widget.user.id,
        radarOptIn: val,
      );
      if (!mounted) return;
      setState(() => _radarOptIn = updated.radarOptIn);
      widget.onUserUpdated(updated);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر تحديث الرادار.'))),
        );
      }
    }
  }

  Future<void> _toggleAgeVerified(bool val) async {
    try {
      final updated = await widget.apiClient.updateConsents(
        widget.user.id,
        ageVerified18: val,
        radarOptIn: val ? _radarOptIn : false,
      );
      if (!mounted) return;
      setState(() {
        _ageVerified18 = updated.ageVerified18;
        _radarOptIn = updated.radarOptIn;
      });
      widget.onUserUpdated(updated);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر تحديث تأكيد العمر.'))),
        );
      }
    }
  }

  Future<void> _toggleNightHide(bool val) async {
    try {
      final updated = await widget.apiClient.updateConsents(
        widget.user.id,
        radarNightHide: val,
      );
      if (!mounted) return;
      setState(() => _radarNightHide = updated.radarNightHide);
      widget.onUserUpdated(updated);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر تحديث الإعداد.'))),
        );
      }
    }
  }

  Future<void> _blockUser(NearbyUserModel u) async {
    try {
      await widget.apiClient.blockRadarUser(
        userId: widget.user.id,
        targetUserId: u.userId,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تم حظر ${u.displayName} وإخفاؤه من الرادار.')),
        );
      }
      await _loadAll();
      await _scanRadar();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر حظر المستخدم.'))),
        );
      }
    }
  }

  Future<void> _reportUser(NearbyUserModel u) async {
    String selectedReason = 'مضايقة أو إزعاج';
    final detailsCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('إبلاغ عن ${u.displayName}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: selectedReason,
                decoration: const InputDecoration(labelText: 'السبب'),
                items: const [
                  DropdownMenuItem(value: 'مضايقة أو إزعاج', child: Text('مضايقة أو إزعاج')),
                  DropdownMenuItem(value: 'انتحال أو حساب مزيف', child: Text('انتحال أو حساب مزيف')),
                  DropdownMenuItem(value: 'انتهاك خصوصية / تتبع', child: Text('انتهاك خصوصية / تتبع')),
                  DropdownMenuItem(value: 'محتوى غير لائق', child: Text('محتوى غير لائق')),
                ],
                onChanged: (v) {
                  if (v != null) setDialogState(() => selectedReason = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: detailsCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'تفاصيل إضافية (اختياري)'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('إرسال البلاغ وحظره'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      try {
        await widget.apiClient.reportRadarUser(
          reporterId: widget.user.id,
          targetUserId: u.userId,
          reason: selectedReason,
          details: detailsCtrl.text.trim().isEmpty ? null : detailsCtrl.text.trim(),
          alsoBlock: true,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تم استلام البلاغ وحظر الحساب لحمايتك ✅')),
          );
        }
        await _loadAll();
        await _scanRadar();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر إرسال البلاغ.'))),
          );
        }
      }
    }
  }

  Future<void> _exportMyData() async {
    try {
      final rawJson = await widget.apiClient.exportUserDataRaw(widget.user.id);
      final downloaded = downloadJsonFile('virtual_mum_data.json', rawJson);
      if (mounted) {
        if (downloaded) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تم تحميل ملف بياناتك (JSON) ✅')),
          );
        } else {
          await showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('نسخة بياناتك (JSON)'),
              content: SingleChildScrollView(
                child: SelectableText(rawJson, style: const TextStyle(fontSize: 11)),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إغلاق'),
                ),
              ],
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر تصدير البيانات.'))),
        );
      }
    }
  }

  Future<void> _deleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف الحساب نهائياً؟'),
        content: const Text(
          'سيتم مسح حسابك، محادثاتك، ذكرياتك، وتذكيراتك نهائياً من قاعدة البيانات ولا يمكن التراجع.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('نعم، احذف كل بياناتي'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.apiClient.deleteUserAccount(widget.user.id);
      if (mounted) {
        widget.onAccountDeleted?.call();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر حذف الحساب.'))),
        );
      }
    }
  }

  Future<void> _addEmergencyContactDialog() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final relationCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إضافة جهة اتصال للطوارئ'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'الاسم'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'رقم الهاتف'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: relationCtrl,
              decoration: const InputDecoration(labelText: 'صلة القرابة (اختياري)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );

    if (ok == true &&
        nameCtrl.text.trim().isNotEmpty &&
        phoneCtrl.text.trim().isNotEmpty) {
      await widget.apiClient.addEmergencyContact(
        userId: widget.user.id,
        contactName: nameCtrl.text.trim(),
        phoneNumber: phoneCtrl.text.trim(),
        relation: relationCtrl.text.trim().isEmpty
            ? null
            : relationCtrl.text.trim(),
      );
      await _loadAll();
    }
  }

  Future<void> _triggerSos() async {
    if (!_locationConsent) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يجب تفعيل موافقة مشاركة الموقع أولاً قبل إرسال الاستغاثة'),
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد إرسال استغاثة SOS'),
        content: const Text(
          'سيتم تسجيل موقعك الحالي وتجهيز رسالة الاستغاثة لجهات الاتصال المحددة وإظهار أقرب المستشفيات. التطبيق لا يغني عن الاتصال بخدمات الطوارئ الرسمية.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('إرسال الاستغاثة الآن'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    setState(() => _sosSending = true);

    try {
      await _refreshGps();
      final result = await widget.apiClient.triggerSos(
        userId: widget.user.id,
        latitude: _lat,
        longitude: _lon,
        locationConsentConfirmed: _locationConsent,
      );
      if (mounted) {
        setState(() => _lastSosResult = result);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر إرسال SOS، اتصل بالطوارئ مباشرة إذا كنت في خطر.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _sosSending = false);
    }
  }

  Future<void> _scanRadar() async {
    if (!_radarOptIn) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'فعّل "الظهور في رادار الأصدقاء" وتأكيد العمر (18+) من إعدادات الأمان أولاً.',
          ),
        ),
      );
      return;
    }
    setState(() => _radarLoading = true);
    try {
      await _refreshGps();
      final presence = await widget.apiClient.updateRadarPresence(
        userId: widget.user.id,
        latitude: _lat,
        longitude: _lon,
        currentGoal: _goalCtrl.text.trim().isEmpty ? null : _goalCtrl.text.trim(),
        isVisible: true,
      );
      if (mounted && presence['hidden_for_night_privacy'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('الإخفاء الليلي التلقائي مفعّل (11م – 6ص) لحماية خصوصيتك 🌙'),
          ),
        );
      }
      final nearby = await widget.apiClient.discoverNearby(
        userId: widget.user.id,
        latitude: _lat,
        longitude: _lon,
      );
      final friends = await widget.apiClient.listFriends(widget.user.id);
      if (mounted) {
        setState(() {
          _nearbyUsers = nearby;
          _friendships = friends;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر تحديث الرادار، حاول مرة أخرى.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _radarLoading = false);
    }
  }

  Future<void> _addSharedGoal() async {
    final text = _goalCtrl.text.trim();
    if (text.isEmpty) return;
    try {
      await widget.apiClient.createGoal(userId: widget.user.id, title: text);
      _goalCtrl.clear();
      await _loadAll();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر إضافة الهدف.'))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final showSafety = widget.section != SafetyRadarSection.radar;
    final showRadar = widget.section != SafetyRadarSection.safety;

    final String? radarRequirementHint = _age < 18
        ? 'رادار الأصدقاء مغلق تلقائياً لمن هم أقل من 18 عاماً حمايةً للخصوصية والأمان.'
        : (!_ageVerified18
            ? 'يتطلب رادار الأصدقاء تأكيد أن عمرك 18+ وتفعيل الظهور والموقع عند الحاجة.'
            : (!_radarOptIn
                ? 'الرادار مغلق حالياً لحماية خصوصيتك — فعّل الظهور من الإعدادات أدناه متى رغبت.'
                : null));

    if (_loading &&
        _contacts.isEmpty &&
        _friendships.isEmpty &&
        _goals.isEmpty &&
        _blockedUsers.isEmpty &&
        _loadError == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: AppTheme.of(context).teal),
              const SizedBox(height: 14),
              const Text(
                'بنجهّز إعدادات الأمان…',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              if (showRadar && !showSafety) ...[
                const SizedBox(height: 4),
                Text(
                  'جاري فحص صلاحيات الرادار والأصدقاء',
                  style: TextStyle(
                    color: AppTheme.of(context).textMuted,
                    fontSize: 12,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 920),
        child: RefreshIndicator(
          onRefresh: _loadAll,
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(16),
            children: [
              if (showSafety && !showRadar)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'الأمان والخصوصية',
                        style: TextStyle(
                            fontSize: 21, fontWeight: FontWeight.w800),
                      ),
                      Text(
                        'النجدة، جهات الاتصال الموثوقة، وتصدير أو حذف بياناتك',
                        style: TextStyle(
                          color: AppTheme.of(context).textMuted,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                )
              else if (showRadar && !showSafety)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'رادار الأصدقاء',
                        style: TextStyle(
                            fontSize: 21, fontWeight: FontWeight.w800),
                      ),
                      Text(
                        'تواصل اختياري مع أصدقاء قريبين ومشاركة أهدافك بأمان',
                        style: TextStyle(
                          color: AppTheme.of(context).textMuted,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
              if (_loading) ...[
                const LinearProgressIndicator(minHeight: 3),
                const SizedBox(height: 6),
                Text(
                  'بنجهّز إعدادات الأمان…',
                  style: TextStyle(
                    color: AppTheme.of(context).textMuted,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (_loadError != null) ...[
                Card(
                  color: AppTheme.of(context).amberGlow.withValues(alpha: 0.14),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.wifi_off_rounded,
                                color: AppTheme.of(context).amberGlow),
                            const SizedBox(width: 8),
                            Text(
                              'تعذر التحميل',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.of(context).amberGlow,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _loadError!,
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        const SizedBox(height: 12),
                        ElevatedButton.icon(
                          onPressed: _loadAll,
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('حاول مرة أخرى'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (showSafety) ...[
                // --- Emergency SOS Card ---
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.emergency_share, color: AppTheme.danger),
                      SizedBox(width: 8),
                      Text(
                        'نظام الطوارئ والنجدة',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'إرسال موقعك لجهات الاتصال الموثوقة + البحث عن أقرب مستشفى. ليس بديلاً عن خدمات الطوارئ الرسمية.',
                    style: TextStyle(
                      color: AppTheme.of(context).textMuted,
                      fontSize: 12,
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('أوافق على مشاركة موقعي GPS عند الطوارئ'),
                    value: _locationConsent,
                    onChanged: _toggleLocationConsent,
                  ),
                  const SizedBox(height: 8),
                  ElevatedButton.icon(
                    onPressed: _sosSending ? null : _triggerSos,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.danger,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    icon: const Icon(Icons.sos_rounded, size: 26),
                    label: Text(
                      _sosSending ? 'جارٍ إرسال الاستغاثة...' : 'تفعيل نداء الطوارئ',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      ActionChip(
                        avatar: const Icon(Icons.local_hospital, size: 16),
                        label: const Text('إسعاف 123'),
                        onPressed: () => launchUrl(Uri.parse('tel:123')),
                      ),
                      ActionChip(
                        avatar: const Icon(Icons.local_police, size: 16),
                        label: const Text('نجدة 122'),
                        onPressed: () => launchUrl(Uri.parse('tel:122')),
                      ),
                      ActionChip(
                        avatar: const Icon(Icons.support_agent, size: 16),
                        label: const Text('دعم نفسي 16328'),
                        onPressed: () => launchUrl(Uri.parse('tel:16328')),
                      ),
                    ],
                  ),
                  if (_lastSosResult != null) ...[
                    const Divider(height: 24),
                    Text(
                      'تم تجهيز تنبيه الاستغاثة بنجاح ✅',
                      style: const TextStyle(
                        color: AppTheme.teal,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () {
                            final url = (_lastSosResult!['nearest_care']
                                as Map<String, dynamic>)['maps_search_url'] as String;
                            launchUrl(Uri.parse(url));
                          },
                          icon: const Icon(Icons.map_outlined),
                          label: const Text('أقرب مستشفى على الخريطة'),
                        ),
                        if (_contacts.isNotEmpty)
                          OutlinedButton.icon(
                            onPressed: () {
                              final body = Uri.encodeComponent(
                                _lastSosResult!['sms_fallback_body'] as String,
                              );
                              final phone = _contacts.first.phoneNumber;
                              launchUrl(Uri.parse('sms:$phone?body=$body'));
                            },
                            icon: const Icon(Icons.sms_outlined),
                            label: const Text('إرسال رسالة نصية احتياطية'),
                          ),
                      ],
                    ),
                  ],
                  const Divider(height: 18),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    shape: const Border(),
                    title: Text(
                      'جهات اتصال الطوارئ (${_contacts.length})',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                    trailing: TextButton.icon(
                      onPressed: _addEmergencyContactDialog,
                      icon: const Icon(Icons.person_add_alt_1, size: 18),
                      label: const Text('إضافة'),
                    ),
                    children: [
                      if (_contacts.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 8),
                          child: Text(
                            'لم تضف جهات اتصال بعد.',
                            style: TextStyle(color: AppTheme.mutedText, fontSize: 12),
                          ),
                        )
                      else
                        ..._contacts.map(
                          (c) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(c.contactName),
                            subtitle: Text(
                              '${c.phoneNumber}${c.relation != null ? " (${c.relation})" : ""}',
                            ),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline, size: 18),
                              onPressed: () async {
                                final messenger = ScaffoldMessenger.of(context);
                                try {
                                  await widget.apiClient
                                      .deleteEmergencyContact(c.id);
                                  await _loadAll();
                                } catch (e) {
                                  if (mounted) {
                                    messenger.showSnackBar(
                                      SnackBar(
                                        content: Text(friendlyUiError(e, fallback: 'تعذر حذف جهة الاتصال.')),
                                      ),
                                    );
                                  }
                                }
                              },
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
              const SizedBox(height: 12),
              ],
              if (showRadar) ...[
                // --- Friend Radar Card ---
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.radar_rounded, color: AppTheme.of(context).teal),
                      const SizedBox(width: 8),
                      const Text(
                        'رادار الأصدقاء والأهداف المشتركة',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (radarRequirementHint != null) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.of(context).teal.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: AppTheme.of(context).teal.withValues(alpha: 0.30),
                        ),
                      ),
                      child: Text(
                        radarRequirementHint,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.of(context).textMuted,
                          height: 1.4,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _goalCtrl,
                          decoration: const InputDecoration(
                            hintText: 'شارك هدفك الحالي (مثال: مذاكرة Flutter)',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        onPressed: _addSharedGoal,
                        icon: const Icon(Icons.flag_outlined),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    onPressed: _radarLoading ? null : _scanRadar,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.of(context).primary,
                      foregroundColor: AppTheme.of(context).onPrimary,
                    ),
                    icon: const Icon(Icons.wifi_tethering),
                    label: Text(
                      _radarLoading ? 'جارٍ البحث...' : 'البحث عن مستخدمين قريبين',
                    ),
                  ),
                  ExpansionTile(
                    initiallyExpanded: showRadar && (!_ageVerified18 || !_radarOptIn),
                    tilePadding: EdgeInsets.zero,
                    shape: const Border(),
                    title: const Text(
                      'إعدادات الأمان والخصوصية للرادار',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('أؤكد أن عمري 18 عاماً فأكثر'),
                        subtitle: const Text('مطلوب لأمان رادار الأصدقاء'),
                        value: _ageVerified18,
                        onChanged: _toggleAgeVerified,
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('تفعيل الظهور في رادار الأصدقاء'),
                        subtitle: const Text(
                          'يُعرض القرب التقريبي فقط (~500m)؛ الموقع الدقيق يتطلب قبول الصداقة وموافقة مزدوجة',
                        ),
                        value: _radarOptIn,
                        onChanged: _toggleRadarOptIn,
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('إخفاء الرادار تلقائياً بالليل (11م – 6ص)'),
                        subtitle: const Text('حماية تلقائية ضد التتبع الليلي'),
                        value: _radarNightHide,
                        onChanged: _toggleNightHide,
                      ),
                    ],
                  ),
                  if (_nearbyUsers.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    const Text(
                      'مستخدمون قريبون:',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    ..._nearbyUsers.map(
                      (u) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const CircleAvatar(
                                  radius: 18,
                                  child: Icon(Icons.person, size: 18),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${u.displayName} (${u.distanceLabel})',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        u.currentGoal ?? 'متصل عبر Virtual Mum',
                                        style: TextStyle(
                                          color: AppTheme.of(context).textMuted,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (u.friendshipStatus == 'none')
                                  OutlinedButton(
                                    onPressed: () async {
                                      final messenger =
                                          ScaffoldMessenger.of(context);
                                      try {
                                        await widget.apiClient.sendFriendRequest(
                                          requesterId: widget.user.id,
                                          addresseeId: u.userId,
                                        );
                                        await _scanRadar();
                                      } catch (e) {
                                        if (mounted) {
                                          messenger.showSnackBar(
                                            SnackBar(
                                              content: Text(friendlyUiError(e, fallback: 'تعذر إرسال الطلب.')),
                                            ),
                                          );
                                        }
                                      }
                                    },
                                    child: const Text('طلب صداقة'),
                                  )
                                else
                                  Chip(
                                    label: Text(
                                      u.friendshipStatus == 'pending'
                                          ? 'طلب مرسل'
                                          : u.friendshipStatus == 'accepted'
                                              ? 'صديق'
                                              : u.friendshipStatus,
                                    ),
                                  ),
                                IconButton(
                                  tooltip: 'حظر',
                                  icon: const Icon(
                                    Icons.block,
                                    size: 18,
                                    color: AppTheme.danger,
                                  ),
                                  onPressed: () => _blockUser(u),
                                ),
                                IconButton(
                                  tooltip: 'إبلاغ',
                                  icon: const Icon(
                                    Icons.flag_outlined,
                                    size: 18,
                                    color: Colors.amber,
                                  ),
                                  onPressed: () => _reportUser(u),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (_blockedUsers.isNotEmpty) ...[
                    const Divider(height: 16),
                    const Text(
                      'المستخدمون المحظورون:',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    ..._blockedUsers.map(
                      (b) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(b.displayName),
                        trailing: TextButton(
                          onPressed: () async {
                            final messenger = ScaffoldMessenger.of(context);
                            try {
                              await widget.apiClient.unblockRadarUser(
                                userId: widget.user.id,
                                targetUserId: b.blockedId,
                              );
                              await _loadAll();
                            } catch (e) {
                              if (mounted) {
                                messenger.showSnackBar(
                                  SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر إلغاء الحظر.'))),
                                );
                              }
                            }
                          },
                          child: const Text('إلغاء الحظر'),
                        ),
                      ),
                    ),
                  ],
                  if (_friendships.isNotEmpty) ...[
                    const Divider(height: 18),
                    const Text(
                      'طلبات الصداقة والأصدقاء:',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    ..._friendships.map((f) {
                      final isPendingIncoming = f.status == 'pending' &&
                          f.addresseeId == widget.user.id;
                      final friendName = f.requesterId == widget.user.id
                          ? f.addresseeName
                          : f.requesterName;
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(friendName.isEmpty ? f.id : friendName),
                        subtitle: Text(
                          'الحالة: ${f.status == 'accepted' ? 'صديق ✅' : f.status == 'pending' ? 'قيد الانتظار' : 'مرفوض'}',
                        ),
                        trailing: isPendingIncoming
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(
                                      Icons.check_circle,
                                      color: AppTheme.teal,
                                    ),
                                    onPressed: () async {
                                      final messenger =
                                          ScaffoldMessenger.of(context);
                                      try {
                                        await widget.apiClient
                                            .respondFriendRequest(
                                          friendshipId: f.id,
                                          userId: widget.user.id,
                                          decision: 'accepted',
                                        );
                                        await _loadAll();
                                      } catch (e) {
                                        if (mounted) {
                                          messenger.showSnackBar(
                                            SnackBar(
                                              content: Text(friendlyUiError(e, fallback: 'تعذر قبول الطلب.')),
                                            ),
                                          );
                                        }
                                      }
                                    },
                                  ),
                                  IconButton(
                                    icon: const Icon(
                                      Icons.cancel,
                                      color: AppTheme.danger,
                                    ),
                                    onPressed: () async {
                                      final messenger =
                                          ScaffoldMessenger.of(context);
                                      try {
                                        await widget.apiClient
                                            .respondFriendRequest(
                                          friendshipId: f.id,
                                          userId: widget.user.id,
                                          decision: 'rejected',
                                        );
                                        await _loadAll();
                                      } catch (e) {
                                        if (mounted) {
                                          messenger.showSnackBar(
                                            SnackBar(
                                              content: Text(friendlyUiError(e, fallback: 'تعذر رفض الطلب.')),
                                            ),
                                          );
                                        }
                                      }
                                    },
                                  ),
                                ],
                              )
                            : f.status == 'accepted'
                                ? Switch(
                                    value: f.shareExactLocation,
                                    onChanged: (v) async {
                                      final messenger =
                                          ScaffoldMessenger.of(context);
                                      try {
                                        await widget.apiClient
                                            .updateLocationSharing(
                                          friendshipId: f.id,
                                          userId: widget.user.id,
                                          shareExactLocation: v,
                                        );
                                        await _loadAll();
                                      } catch (e) {
                                        if (mounted) {
                                          messenger.showSnackBar(
                                            SnackBar(
                                              content: Text(friendlyUiError(e, fallback: 'تعذر تحديث المشاركة.')),
                                            ),
                                          );
                                        }
                                      }
                                    },
                                  )
                                : null,
                      );
                    }),
                  ],
                  if (_goals.isNotEmpty) ...[
                    const Divider(height: 18),
                    const Text(
                      'أهدافك المشتركة:',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    ..._goals.map(
                      (g) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.flag, color: AppTheme.coral),
                        title: Text(g.title),
                        subtitle: Text(g.category),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
              const SizedBox(height: 12),
              ],
              if (showSafety) ...[
                // --- Identity, Age, & AI Voice Settings Card ---
          GlassCard(
            glowColor: AppTheme.violet,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    Icon(Icons.record_voice_over_rounded, color: AppTheme.violet),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'السن، المخاطبة، وصوت المساعد',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'أسلوب الرد يتكيّف تلقائيًا مع كلامك ونبرتك ✨',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.of(context).textMuted,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('أنت: ولد 👨'),
                      selected: _userGender == 'male',
                      onSelected: (_) => setState(() => _userGender = 'male'),
                    ),
                    ChoiceChip(
                      label: const Text('أنتِ: بنت 👩'),
                      selected: _userGender == 'female',
                      onSelected: (_) => setState(() => _userGender = 'female'),
                    ),
                    ChoiceChip(
                      label: const Text('صوت بنت 👩'),
                      selected: _voiceGender == 'female',
                      onSelected: (_) => setState(() => _voiceGender = 'female'),
                    ),
                    ChoiceChip(
                      label: const Text('صوت ولد 👨'),
                      selected: _voiceGender == 'male',
                      onSelected: (_) => setState(() => _voiceGender = 'male'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _ageCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'السن',
                          helperText: 'يُحدّد أسلوب الكلام والأمان',
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 14,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      height: 48,
                      child: FilledButton(
                        onPressed: _saveIdentityProfile,
                        child: const Text('حفظ'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // --- Privacy Rights, Policies & Support Card ---
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.verified_user_outlined,
                        color: AppTheme.of(context).teal,
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'الخصوصية، الشروط، والدعم',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.of(context).cardElevated,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppTheme.of(context).borderSubtle,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'إجابات واضحة حول خصوصيتك وأمان حسابك:',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.of(context).primary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        for (final qa in const [
                          (
                            '• ما البيانات التي يتم حفظها؟',
                            'الاسم، السن وطريقة المخاطبة، التذكيرات، والتفضيلات أو الذكريات التي توافق عليها، وسجل المحادثات (باستثناء «الوضع المتخفي»). الصور والصوت تُعالج للرد في جلستك فقط.',
                          ),
                          (
                            '• كيف يتم استخدامها؟',
                            'لتخصيص أسلوب الرد ومتابعة مهامك والتذكير بها — لا تُباع بياناتك ولا تُستخدم لأي إعلانات.',
                          ),
                          (
                            '• هل يمكن حذفها؟',
                            'نعم بالكامل: يمكنك حذف أي معلومة منفردة من «معلوماتي»، أو مسح المحادثة، أو تصدير بياناتك JSON وحذف الحساب نهائياً من الأزرار بالأسفل.',
                          ),
                          (
                            '• هل مشاركة الموقع اختيارية؟',
                            'نعم 100% ومغلقة افتراضياً؛ لا يُطلب الموقع إلا إذا فعّلتَ «نداء الطوارئ SOS» أو «رادار الأصدقاء» (18+ فقط).',
                          ),
                          (
                            '• كيف يتم تأمين الحساب؟',
                            'اتصال مشفّر بالكامل عبر HTTPS/TLS، توكن مصادقة خاص بكل جلسة، وعزل تام لبيانات كل مستخدم عن غيره مع ربط اختياري بحساب Google.',
                          ),
                        ]) ...[
                          Text(
                            qa.$1,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.of(context).textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            qa.$2,
                            style: TextStyle(
                              fontSize: 12,
                              color: AppTheme.of(context).textMuted,
                              height: 1.45,
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _exportMyData,
                          icon: const Icon(Icons.download_rounded, size: 18),
                          label: const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text('تصدير بياناتي (JSON)'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.of(context).danger,
                          ),
                          onPressed: _deleteAccount,
                          icon: const Icon(Icons.delete_forever_rounded, size: 18),
                          label: const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text('حذف كل البيانات'),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => showPrivacyPolicySheet(
                          context,
                          baseUrl: widget.apiClient.baseUrl,
                        ),
                        icon: const Icon(Icons.privacy_tip_outlined, size: 18),
                        label: const Text('سياسة الخصوصية'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => showTermsOfServiceSheet(
                          context,
                          baseUrl: widget.apiClient.baseUrl,
                        ),
                        icon: const Icon(Icons.gavel_rounded, size: 18),
                        label: const Text('شروط الاستخدام'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => showContactSupportDialog(
                          context,
                          apiClient: widget.apiClient,
                          userId: widget.user.id,
                          defaultName: widget.user.displayName,
                          defaultEmail: widget.user.email,
                        ),
                        icon: const Icon(Icons.support_agent_rounded, size: 18),
                        label: const Text('تواصل معنا'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
