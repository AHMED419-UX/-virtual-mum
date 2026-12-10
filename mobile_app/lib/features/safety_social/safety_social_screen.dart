import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/theme/app_theme.dart';

class SafetySocialScreen extends StatefulWidget {
  final VirtualMumApiClient apiClient;
  final UserProfile user;
  final void Function(UserProfile updated) onUserUpdated;

  const SafetySocialScreen({
    super.key,
    required this.apiClient,
    required this.user,
    required this.onUserUpdated,
  });

  @override
  State<SafetySocialScreen> createState() => _SafetySocialScreenState();
}

class _SafetySocialScreenState extends State<SafetySocialScreen> {
  List<EmergencyContactModel> _contacts = [];
  List<NearbyUserModel> _nearbyUsers = [];
  List<FriendshipModel> _friendships = [];
  List<SharedGoalModel> _goals = [];
  Map<String, dynamic>? _lastSosResult;
  bool _loading = true;
  bool _sosSending = false;
  bool _radarLoading = false;
  late bool _locationConsent;
  late bool _radarOptIn;
  final _goalCtrl = TextEditingController();

  // Default fallback coordinates (Cairo) used only if device GPS is unavailable in emulator/desktop
  double _lat = 30.0444;
  double _lon = 31.2357;

  @override
  void initState() {
    super.initState();
    _locationConsent = widget.user.locationConsent;
    _radarOptIn = widget.user.radarOptIn;
    _loadAll();
  }

  @override
  void dispose() {
    _goalCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshGps() async {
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
    try {
      final results = await Future.wait([
        widget.apiClient.getEmergencyContacts(widget.user.id),
        widget.apiClient.listFriends(widget.user.id),
        widget.apiClient.listGoals(widget.user.id),
      ]);
      if (mounted) {
        setState(() {
          _contacts = results[0] as List<EmergencyContactModel>;
          _friendships = results[1] as List<FriendshipModel>;
          _goals = results[2] as List<SharedGoalModel>;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleLocationConsent(bool val) async {
    final updated = await widget.apiClient.updateConsents(
      widget.user.id,
      locationConsent: val,
    );
    setState(() => _locationConsent = updated.locationConsent);
    widget.onUserUpdated(updated);
  }

  Future<void> _toggleRadarOptIn(bool val) async {
    final updated = await widget.apiClient.updateConsents(
      widget.user.id,
      radarOptIn: val,
    );
    setState(() => _radarOptIn = updated.radarOptIn);
    widget.onUserUpdated(updated);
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
          SnackBar(content: Text('تعذر إرسال SOS: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _sosSending = false);
    }
  }

  Future<void> _scanRadar() async {
    if (!_radarOptIn) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('فعّل خيار Friend Radar أولاً')),
      );
      return;
    }
    setState(() => _radarLoading = true);
    try {
      await _refreshGps();
      await widget.apiClient.updateRadarPresence(
        userId: widget.user.id,
        latitude: _lat,
        longitude: _lon,
        currentGoal: _goalCtrl.text.trim().isEmpty ? null : _goalCtrl.text.trim(),
        isVisible: true,
      );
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
          SnackBar(content: Text('خطأ في الرادار: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _radarLoading = false);
    }
  }

  Future<void> _addSharedGoal() async {
    final text = _goalCtrl.text.trim();
    if (text.isEmpty) return;
    await widget.apiClient.createGoal(userId: widget.user.id, title: text);
    _goalCtrl.clear();
    await _loadAll();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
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
                        'Emergency SOS System',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'إرسال موقعك لجهات الاتصال الموثوقة + البحث عن أقرب مستشفى. ليس بديلاً عن خدمات الطوارئ الرسمية.',
                    style: TextStyle(color: AppTheme.mutedText, fontSize: 12),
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
                      _sosSending ? 'جارٍ إرسال الاستغاثة...' : 'تفعيل نداء الطوارئ SOS',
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
                            label: const Text('إرسال SMS احتياطي'),
                          ),
                      ],
                    ),
                  ],
                  const Divider(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'جهات اتصال الطوارئ',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      TextButton.icon(
                        onPressed: _addEmergencyContactDialog,
                        icon: const Icon(Icons.person_add_alt_1, size: 18),
                        label: const Text('إضافة'),
                      ),
                    ],
                  ),
                  if (_contacts.isEmpty)
                    const Text(
                      'لم تضف جهات اتصال بعد.',
                      style: TextStyle(color: AppTheme.mutedText, fontSize: 12),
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
                            await widget.apiClient.deleteEmergencyContact(c.id);
                            await _loadAll();
                          },
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // --- Friend Radar Card ---
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.radar_rounded, color: AppTheme.teal),
                      SizedBox(width: 8),
                      Text(
                        'Friend Radar & Goals',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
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
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _goalCtrl,
                          decoration: const InputDecoration(
                            hintText: 'شارك هدفك الحالي (مثال: مذاكرة Flutter)',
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
                      backgroundColor: AppTheme.teal,
                      foregroundColor: AppTheme.midnight,
                    ),
                    icon: const Icon(Icons.wifi_tethering),
                    label: Text(
                      _radarLoading ? 'جارٍ البحث...' : 'البحث عن مستخدمين قريبين',
                    ),
                  ),
                  if (_nearbyUsers.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'مستخدمون قريبون:',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    ..._nearbyUsers.map(
                      (u) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const CircleAvatar(child: Icon(Icons.person)),
                        title: Text('${u.displayName} (${u.distanceLabel})'),
                        subtitle: Text(
                          u.currentGoal ?? 'متصل عبر Virtual Mum',
                        ),
                        trailing: u.friendshipStatus == 'none'
                            ? OutlinedButton(
                                onPressed: () async {
                                  await widget.apiClient.sendFriendRequest(
                                    requesterId: widget.user.id,
                                    addresseeId: u.userId,
                                  );
                                  await _scanRadar();
                                },
                                child: const Text('طلب صداقة'),
                              )
                            : Chip(label: Text(u.friendshipStatus)),
                      ),
                    ),
                  ],
                  if (_friendships.isNotEmpty) ...[
                    const Divider(height: 24),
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
                        subtitle: Text('الحالة: ${f.status}'),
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
                                      await widget.apiClient.respondFriendRequest(
                                        friendshipId: f.id,
                                        userId: widget.user.id,
                                        decision: 'accepted',
                                      );
                                      await _loadAll();
                                    },
                                  ),
                                  IconButton(
                                    icon: const Icon(
                                      Icons.cancel,
                                      color: AppTheme.danger,
                                    ),
                                    onPressed: () async {
                                      await widget.apiClient.respondFriendRequest(
                                        friendshipId: f.id,
                                        userId: widget.user.id,
                                        decision: 'rejected',
                                      );
                                      await _loadAll();
                                    },
                                  ),
                                ],
                              )
                            : f.status == 'accepted'
                                ? Switch(
                                    value: f.shareExactLocation,
                                    onChanged: (v) async {
                                      await widget.apiClient
                                          .updateLocationSharing(
                                        friendshipId: f.id,
                                        userId: widget.user.id,
                                        shareExactLocation: v,
                                      );
                                      await _loadAll();
                                    },
                                  )
                                : null,
                      );
                    }),
                  ],
                  if (_goals.isNotEmpty) ...[
                    const Divider(height: 24),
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
        ],
      ),
    );
  }
}
