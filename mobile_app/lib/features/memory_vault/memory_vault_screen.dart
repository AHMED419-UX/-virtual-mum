import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/preferences_sheet.dart';

class MemoryVaultScreen extends StatefulWidget {
  final VirtualMumApiClient apiClient;
  final UserProfile user;
  final ValueChanged<UserProfile>? onUserUpdated;
  final Listenable? refreshTrigger;
  final VoidCallback? onConversationCleared;

  const MemoryVaultScreen({
    super.key,
    required this.apiClient,
    required this.user,
    this.onUserUpdated,
    this.refreshTrigger,
    this.onConversationCleared,
  });

  @override
  State<MemoryVaultScreen> createState() => _MemoryVaultScreenState();
}

class _MemoryVaultScreenState extends State<MemoryVaultScreen> {
  PersonaProfile? _persona;
  List<MemoryModel> _memories = [];
  bool _loading = true;
  String? _loadError;
  String _selectedBucket = 'all';

  @override
  void initState() {
    super.initState();
    widget.refreshTrigger?.addListener(_onExternalRefresh);
    _loadData();
  }

  @override
  void didUpdateWidget(covariant MemoryVaultScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTrigger != widget.refreshTrigger) {
      oldWidget.refreshTrigger?.removeListener(_onExternalRefresh);
      widget.refreshTrigger?.addListener(_onExternalRefresh);
    }
  }

  @override
  void dispose() {
    widget.refreshTrigger?.removeListener(_onExternalRefresh);
    super.dispose();
  }

  void _onExternalRefresh() {
    _loadData();
  }

  int _dataLoadGen = 0;

  Future<void> _loadData() async {
    final gen = ++_dataLoadGen;
    if (mounted) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      final results = await Future.wait([
        widget.apiClient.getPersona(widget.user.id),
        widget.apiClient.getMemories(widget.user.id),
      ]);
      if (mounted && gen == _dataLoadGen) {
        setState(() {
          _persona = results[0] as PersonaProfile;
          _memories = results[1] as List<MemoryModel>;
          _loading = false;
          _loadError = null;
        });
      }
    } catch (_) {
      if (mounted && gen == _dataLoadGen) {
        setState(() {
          _loading = false;
          _loadError = 'تعذر تحميل معلوماتك المحفوظة حالياً — تحقق من الاتصال.';
        });
      }
    }
  }

  Future<void> _addOrEditMemory({MemoryModel? existing}) async {
    final contentCtrl = TextEditingController(text: existing?.content ?? '');
    String category = existing?.category ?? 'goal';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(existing == null ? 'إضافة معلومة للذاكرة' : 'تعديل المعلومة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (existing == null)
                DropdownButtonFormField<String>(
                  initialValue: category,
                  decoration: const InputDecoration(labelText: 'التصنيف'),
                  items: const [
                    DropdownMenuItem(value: 'identity', child: Text('المعلومات الشخصية / الهوية')),
                    DropdownMenuItem(value: 'interest', child: Text('الاهتمامات')),
                    DropdownMenuItem(value: 'goal', child: Text('الأهداف والطموحات')),
                    DropdownMenuItem(value: 'habit', child: Text('عادة يومية')),
                    DropdownMenuItem(value: 'preference', child: Text('التفضيلات')),
                    DropdownMenuItem(value: 'event', child: Text('مناسبات وأحداث مهمة')),
                    DropdownMenuItem(value: 'wellbeing', child: Text('راحة وصحة')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => category = v);
                  },
                ),
              const SizedBox(height: 10),
              TextField(
                controller: contentCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'المعلومة',
                  hintText: 'مثال: أذاكر مشروع التخرج يوميًا بعد المغرب',
                ),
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
      ),
    );

    if (ok == true && contentCtrl.text.trim().isNotEmpty) {
      try {
        if (existing == null) {
          await widget.apiClient.createMemory(
            userId: widget.user.id,
            category: category,
            content: contentCtrl.text.trim(),
          );
        } else {
          await widget.apiClient.updateMemory(
            existing.id,
            contentCtrl.text.trim(),
          );
        }
        await _loadData();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر حفظ المعلومة.'))),
          );
        }
      }
    }
  }

  Future<void> _deleteMemory(String id) async {
    try {
      await widget.apiClient.deleteMemory(id);
      await _loadData();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر حذف المعلومة.'))),
        );
      }
    }
  }

  Future<void> _resetPersona() async {
    try {
      await widget.apiClient.resetPersona(widget.user.id);
      await _loadData();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تمت إعادة ضبط أسلوب الرد إلى نقطة البداية'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر إعادة الضبط.'))),
        );
      }
    }
  }

  Future<void> _clearAllMemories() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف كل المعلومات المحفوظة'),
        content: const Text(
          'سيتم مسح جميع المعلومات والتفضيلات المحفوظة عنك نهائياً. لن تتأثر تذكيراتك أو حسابك.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف الكل'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      await widget.apiClient.clearMemories(widget.user.id);
      await _loadData();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حذف كل المعلومات المحفوظة.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر حذف المعلومات.'))),
        );
      }
    }
  }

  Future<void> _clearChatHistory() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف المحادثة'),
        content: const Text(
          'سيتم مسح سجل رسائل المحادثة فقط، مع الإبقاء على تذكيراتك ومعلوماتك المحفوظة.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف المحادثة'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      await widget.apiClient.clearMessages(widget.user.id);
      widget.onConversationCleared?.call();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حذف المحادثة بنجاح.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر حذف المحادثة.'))),
        );
      }
    }
  }

  String _arResponseLength(String? val) {
    switch (val) {
      case 'concise':
        return 'مختصر';
      case 'detailed':
        return 'مفصل';
      default:
        return 'متوازن';
    }
  }

  String _arEncouragementStyle(String? val) {
    switch (val) {
      case 'playful_upbeat':
        return 'مرح ومشجع';
      case 'calm_direct':
        return 'هادئ ومباشر';
      case 'tough_love_roast':
        return 'وضع العصبي 🔥';
      default:
        return 'دافئ وعملي';
    }
  }

  String _arLanguageLabel(String? val) {
    switch (val) {
      case 'en':
        return 'الإنجليزية';
      case 'ar':
        return 'العربية الفصحى';
      default:
        return 'المصرية الودودة';
    }
  }

  String _arCategoryLabel(String cat) {
    switch (cat) {
      case 'identity':
        return 'معلومات شخصية';
      case 'interest':
        return 'اهتمامات';
      case 'goal':
        return 'أهداف';
      case 'habit':
        return 'عادات';
      case 'preference':
        return 'تفضيلات';
      case 'event':
      case 'schedule':
        return 'مناسبات ومواعيد';
      case 'wellbeing':
        return 'صحة وراحة';
      default:
        return 'عام';
    }
  }

  String _bucketForCategory(String cat) {
    switch (cat) {
      case 'identity':
      case 'wellbeing':
        return 'personal';
      case 'interest':
        return 'interests';
      case 'goal':
      case 'habit':
        return 'goals';
      case 'preference':
        return 'preferences';
      case 'event':
      case 'schedule':
        return 'events';
      default:
        return 'personal';
    }
  }

  void _openAdaptivePersonalityPage(AppPalette p) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _AdaptivePersonalityGuidePage(
          interactionCount: _persona?.interactionCount ?? 0,
          baselineRole: _persona?.baselineRole ?? widget.user.baselineRole,
          traits: _persona?.traits ?? const {},
          onResetPersona: _resetPersona,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    if (_loading && _persona == null && _loadError == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final traits = _persona?.traits ?? const {};
    final isWide = MediaQuery.sizeOf(context).width >= 880;
    final filteredMemories = _selectedBucket == 'all'
        ? _memories
        : _memories
            .where((m) => _bucketForCategory(m.category) == _selectedBucket)
            .toList();

    final bucketDefs = const [
      ('personal', 'المعلومات الشخصية', Icons.person_outline_rounded),
      ('interests', 'الاهتمامات', Icons.interests_outlined),
      ('goals', 'الأهداف', Icons.flag_outlined),
      ('preferences', 'التفضيلات', Icons.tune_rounded),
      ('events', 'المناسبات المهمة', Icons.event_note_rounded),
    ];

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 940),
        child: RefreshIndicator(
          onRefresh: _loadData,
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(16),
            children: [
              if (_loadError != null) ...[
                Card(
                  color: p.amberGlow.withValues(alpha: 0.14),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'تعذر التحميل',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: p.amberGlow,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _loadError!,
                          style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: _loadData,
                          icon: const Icon(Icons.refresh_rounded, size: 17),
                          label: const Text('حاول مرة أخرى'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 8,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'معلوماتي',
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                          color: p.textPrimary,
                        ),
                      ),
                      Text(
                        'تفاصيلك وتفضيلاتك التي تساعدنا نفهمك — يمكنك تعديل أو حذف أي عنصر',
                        style: TextStyle(
                          color: p.textMuted,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _addOrEditMemory(),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('أضف معلومة'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.shield_outlined, color: p.teal, size: 19),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'شفافية الخصوصية: ما يُحفظ و ما لا يُحفظ',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '• ما يُحفظ: اسمك، تفضيلاتك، أهدافك، والتذكيرات التي تطلبها.',
                        style: TextStyle(
                            fontSize: 12, height: 1.4, color: p.textPrimary),
                      ),
                      Text(
                        '• ما لا يُحفظ: رسائلك في «الوضع المتخفي»، وموقعك الدقيق إلا بموافقتك الصريحة للطوارئ أو الرادار.',
                        style: TextStyle(
                          fontSize: 12,
                          color: p.textMuted,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _memories.isEmpty
                                ? null
                                : _clearAllMemories,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: p.danger,
                              side: BorderSide(
                                color: p.danger.withValues(alpha: 0.4),
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                            icon: const Icon(Icons.delete_sweep_outlined,
                                size: 17),
                            label: const Text('حذف كل المعلومات المحفوظة'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _clearChatHistory,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: p.textMuted,
                              side: BorderSide(color: p.borderSubtle),
                              visualDensity: VisualDensity.compact,
                            ),
                            icon: const Icon(
                                Icons.chat_bubble_outline_rounded,
                                size: 16),
                            label: const Text('حذف المحادثة'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.auto_awesome, color: p.primary),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'أسلوب المساعد وتطور الشخصية (Adaptive Personality)',
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 4,
                            children: [
                              TextButton.icon(
                                onPressed: () => _openAdaptivePersonalityPage(p),
                                icon: const Icon(Icons.route_rounded, size: 16),
                                label: const Text('كيف تتطور؟'),
                              ),
                              TextButton(
                                onPressed: _resetPersona,
                                child: const Text('إعادة ضبط أسلوب الرد'),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final stage in const [
                            ('1. Understand', 'الفهم', 'يتعرف عليك وأسلوبك'),
                            ('2. Learn', 'التعلّم', 'يتعلم من تفضيلاتك'),
                            ('3. Adapt', 'التكيّف', 'يطور نبرة التواصل'),
                            ('4. Improve', 'التحسّن', 'يتحسن مع كل تفاعل'),
                          ])
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: p.cardElevated,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: p.borderSubtle),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '${stage.$2} (${stage.$1})',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: p.primary,
                                    ),
                                  ),
                                  Text(
                                    stage.$3,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: p.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final entry in const [
                        ('warm_companion', 'دافئة ❤️'),
                        ('encouraging_friend', 'صديق مرح 😄'),
                        ('calm_organizer', 'عملي 📋'),
                        ('roasting_mum', 'وضع العصبي 🔥'),
                      ])
                        ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(entry.$2, style: const TextStyle(fontSize: 12)),
                          selected:
                              (_persona?.baselineRole ??
                                  widget.user.baselineRole) ==
                              entry.$1,
                          onSelected: (_) async {
                            try {
                              await widget.apiClient.updateBaselineRole(
                                widget.user.id,
                                entry.$1,
                              );
                              await _loadData();
                            } catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(friendlyUiError(e, fallback: 'تعذر تغيير النمط.'))),
                                );
                              }
                            }
                          },
                        ),
                    ],
                  ),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    shape: const Border(),
                    title: Text(
                      'تفاصيل التكيف (${_persona?.interactionCount ?? 0} تفاعل)',
                      style: TextStyle(color: p.textMuted, fontSize: 12),
                    ),
                    children: [
                      _TraitBar(
                        label: 'روح الدعابة والود',
                        value: (traits['humor_level'] as int?) ?? 2,
                      ),
                      const SizedBox(height: 8),
                      _TraitBar(
                        label: 'درجة الرسمية',
                        value: (traits['formality_level'] as int?) ?? 2,
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          Chip(
                            label: Text(
                              'الطول: ${_arResponseLength(traits['response_length']?.toString())}',
                            ),
                          ),
                          Chip(
                            label: Text(
                              'التشجيع: ${_arEncouragementStyle(traits['encouragement_style']?.toString())}',
                            ),
                          ),
                          Chip(
                            label: Text(
                              'اللهجة: ${_arLanguageLabel((traits['preferred_language'] ?? widget.user.locale).toString())}',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.tune_rounded, color: p.teal, size: 19),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'تفضيلاتك وإعدادات الرد والمتابعة',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'كل تفضيل مستقل ويمكنك تعديله أو حذفه في أي وقت، وينعكس مباشرة على الردود التالية.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: p.textMuted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  PreferencesControlSection(
                    apiClient: widget.apiClient,
                    user: widget.user,
                    onUserUpdated: widget.onUserUpdated,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                'لوحة الذاكرة (Memory Dashboard)',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: p.textPrimary,
                ),
              ),
              Text(
                '${_memories.length} عنصر',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: p.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              FilterChip(
                label: Text('الكل (${_memories.length})'),
                selected: _selectedBucket == 'all',
                onSelected: (_) => setState(() => _selectedBucket = 'all'),
              ),
              for (final b in bucketDefs)
                FilterChip(
                  avatar: Icon(b.$3, size: 15),
                  label: Text(
                    '${b.$2} (${_memories.where((m) => _bucketForCategory(m.category) == b.$1).length})',
                  ),
                  selected: _selectedBucket == b.$1,
                  onSelected: (_) => setState(() {
                    _selectedBucket = _selectedBucket == b.$1 ? 'all' : b.$1;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (_memories.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  children: [
                    Text(
                      'لسه مفيش معلومات محفوظة. تقدر تضيف تفضيلات تساعدنا نفهمك',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.textMuted, height: 1.5),
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: () => _addOrEditMemory(),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('أضف معلومة'),
                    ),
                  ],
                ),
              ),
            )
          else if (filteredMemories.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  children: [
                    Text(
                      'لا توجد عناصر في هذا التصنيف حالياً.',
                      style: TextStyle(color: p.textMuted),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () => _addOrEditMemory(),
                      icon: const Icon(Icons.add_rounded, size: 17),
                      label: const Text('أضف معلومة'),
                    ),
                  ],
                ),
              ),
            )
          else if (isWide)
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 10,
                mainAxisExtent: 98,
              ),
              itemCount: filteredMemories.length,
              itemBuilder: (ctx, i) {
                final mem = filteredMemories[i];
                return Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: p.primary.withValues(alpha: 0.14),
                      child: Text(
                        mem.importance.toString(),
                        style: TextStyle(
                          color: p.primary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    title: Text(
                      mem.content,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: p.textPrimary),
                    ),
                    subtitle: Text(
                      'التصنيف: ${_arCategoryLabel(mem.category)} ${mem.userVerified ? "• موثق منك" : ""}',
                      style: TextStyle(color: p.textMuted, fontSize: 12),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'تعديل',
                          icon: const Icon(Icons.edit_outlined, size: 20),
                          onPressed: () => _addOrEditMemory(existing: mem),
                        ),
                        IconButton(
                          tooltip: 'حذف',
                          icon: Icon(
                            Icons.delete_outline,
                            size: 20,
                            color: p.danger,
                          ),
                          onPressed: () => _deleteMemory(mem.id),
                        ),
                      ],
                    ),
                  ),
                );
              },
            )
          else
            ...filteredMemories.map(
              (mem) => Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: p.primary.withValues(alpha: 0.14),
                    child: Text(
                      mem.importance.toString(),
                      style: TextStyle(
                        color: p.primary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  title: Text(
                    mem.content,
                    style: TextStyle(color: p.textPrimary),
                  ),
                  subtitle: Text(
                    'التصنيف: ${_arCategoryLabel(mem.category)} ${mem.userVerified ? "• موثق منك" : ""}',
                    style: TextStyle(color: p.textMuted, fontSize: 12),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'تعديل',
                        icon: const Icon(Icons.edit_outlined, size: 20),
                        onPressed: () => _addOrEditMemory(existing: mem),
                      ),
                      IconButton(
                        tooltip: 'حذف',
                        icon: Icon(
                          Icons.delete_outline,
                          size: 20,
                          color: p.danger,
                        ),
                        onPressed: () => _deleteMemory(mem.id),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
        ),
      ),
    );
  }
}

class _AdaptivePersonalityGuidePage extends StatelessWidget {
  final int interactionCount;
  final String baselineRole;
  final Map<String, dynamic> traits;
  final Future<void> Function() onResetPersona;

  const _AdaptivePersonalityGuidePage({
    required this.interactionCount,
    required this.baselineRole,
    required this.traits,
    required this.onResetPersona,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    final stages = [
      (
        '1. الفهم (Understand)',
        'يتعرف على المستخدم',
        'يفهم اسمك، طريقة مخاطبتك (مذكر/مؤنث)، عمرك، وظروف يومك من غير تخمين عشوائي، ولا يحتفظ إلا بما يفيد استمرارية المساعدة.',
        Icons.psychology_alt_rounded,
        p.primary,
      ),
      (
        '2. التعلّم (Learn)',
        'يتعلم من تفضيلاتك',
        'يلتقط أسلوب الرد المفضل لديك (مختصر أم مفصل)، وطريقة التشجيع التي تريحك، ويسألك أولًا قبل حفظ أي تفضيل مستنتج.',
        Icons.school_rounded,
        p.teal,
      ),
      (
        '3. التكيّف (Adapt)',
        'يطور أسلوب التواصل',
        'يعدّل نبرته ودرجة الدعابة والرسمية تلقائيًا، ويخفّف النبرة الصارمة إلى دعم دافئ إذا لاحظ أنك مضغوط أو متعب.',
        Icons.tune_rounded,
        p.violet,
      ),
      (
        '4. التحسّن (Improve)',
        'يتحسن مع استمرار التفاعل',
        'يتعلم من استجابتك للخطوات الصغيرة والتذكيرات وجلسات التركيز ليقترح عليك خطوات أدق بمرور الوقت.',
        Icons.auto_graph_rounded,
        p.coral,
      ),
    ];

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: p.canvasBg,
        appBar: AppBar(
          title: const Text(
            'رحلة تطور الشخصية الذكية',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Adaptive Personality — شخصية تتطور معك أنت',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            color: p.primary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'على عكس تطبيقات التذكير الجامدة، لا يفرض Virtual Mum عليك شخصية واحدة ثابتة، بل يبني أسلوب تواصله تدريجيًا عبر 4 مراحل واضحة مع الحفاظ على خصوصيتك وقواعد الأمان.',
                          style: TextStyle(
                            color: p.textMuted,
                            fontSize: 13.5,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            Chip(
                              label: Text('التفاعلات المسجلة: $interactionCount'),
                            ),
                            Chip(
                              label: Text('النمط الحالي: $baselineRole'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                for (final s in stages) ...[
                  Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: s.$5.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(s.$4, color: s.$5),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  s.$1,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: p.textPrimary,
                                  ),
                                ),
                                Text(
                                  s.$2,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: s.$5,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  s.$3,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: p.textMuted,
                                    height: 1.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  onPressed: () async {
                    await onResetPersona();
                    if (context.mounted) Navigator.pop(context);
                  },
                  icon: const Icon(Icons.restart_alt_rounded),
                  label: const Text('إعادة ضبط الشخصية المتكيفة لنقطة البداية'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TraitBar extends StatelessWidget {
  final String label;
  final int value;

  const _TraitBar({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final p = AppTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: TextStyle(fontSize: 13, color: p.textPrimary)),
            Text('$value / 5', style: TextStyle(color: p.coral)),
          ],
        ),
        const SizedBox(height: 4),
        LinearProgressIndicator(
          value: value.clamp(1, 5) / 5.0,
          minHeight: 7,
          borderRadius: BorderRadius.circular(8),
          backgroundColor: p.cardElevated,
        ),
      ],
    );
  }
}
