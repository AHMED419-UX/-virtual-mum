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
                    DropdownMenuItem(value: 'identity', child: Text('هوية / اسم')),
                    DropdownMenuItem(value: 'goal', child: Text('هدف / طموح')),
                    DropdownMenuItem(value: 'habit', child: Text('عادة يومية')),
                    DropdownMenuItem(value: 'preference', child: Text('تفضيل شخصي')),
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
        return 'هوية';
      case 'goal':
        return 'هدف';
      case 'habit':
        return 'عادة';
      case 'preference':
        return 'تفضيل';
      case 'schedule':
        return 'مواعيد';
      case 'wellbeing':
        return 'صحة وراحة';
      default:
        return 'عام';
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _persona == null && _loadError == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final traits = _persona?.traits ?? const {};
    final isWide = MediaQuery.sizeOf(context).width >= 880;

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
                  color: AppTheme.amberGlow.withValues(alpha: 0.14),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'تعذر التحميل',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.amberGlow,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _loadError!,
                          style: const TextStyle(fontSize: 12.5),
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
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'معلوماتي',
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'تفاصيلك وتفضيلاتك التي تساعدنا نفهمك — يمكنك تعديل أو حذف أي عنصر',
                        style: TextStyle(
                          color: AppTheme.mutedText,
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
                      const Row(
                        children: [
                          Icon(Icons.shield_outlined,
                              color: AppTheme.teal, size: 19),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'شفافية الخصوصية: ما يُحفظ و ما لا يُحفظ',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        '• ما يُحفظ: اسمك، تفضيلاتك، أهدافك، والتذكيرات التي تطلبها.',
                        style: TextStyle(fontSize: 12, height: 1.4),
                      ),
                      const Text(
                        '• ما لا يُحفظ: رسائلك في «الوضع المتخفي»، وموقعك الدقيق إلا بموافقتك الصريحة للطوارئ أو الرادار.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.mutedText,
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
                              foregroundColor: AppTheme.danger,
                              side: BorderSide(
                                color: AppTheme.danger.withValues(alpha: 0.4),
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
                              foregroundColor: AppTheme.mutedText,
                              side: BorderSide(
                                color: Colors.white.withValues(alpha: 0.18),
                              ),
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
                          const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.auto_awesome, color: AppTheme.teal),
                              SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'أسلوب المساعد وتفضيلات الرد',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          TextButton(
                            onPressed: _resetPersona,
                            child: const Text('إعادة ضبط أسلوب الرد'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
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
                      style: const TextStyle(color: AppTheme.mutedText, fontSize: 12),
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
                  const Row(
                    children: [
                      Icon(Icons.tune_rounded, color: AppTheme.teal, size: 19),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'تفضيلاتك وإعدادات الرد والمتابعة',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'كل تفضيل مستقل ويمكنك تعديله أو حذفه في أي وقت، وينعكس مباشرة على الردود التالية.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppTheme.mutedText,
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
          const Text(
            'المعلومات المحفوظة عنك',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          if (_memories.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  children: [
                    const Text(
                      'لسه مفيش معلومات محفوظة. تقدر تضيف تفضيلات تساعدنا نفهمك',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppTheme.mutedText, height: 1.5),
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
              itemCount: _memories.length,
              itemBuilder: (ctx, i) {
                final mem = _memories[i];
                return Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: AppTheme.teal.withValues(alpha: 0.16),
                      child: Text(
                        mem.importance.toString(),
                        style: const TextStyle(color: AppTheme.teal),
                      ),
                    ),
                    title: Text(
                      mem.content,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      'التصنيف: ${_arCategoryLabel(mem.category)} ${mem.userVerified ? "• موثق منك" : ""}',
                      style: const TextStyle(color: AppTheme.mutedText, fontSize: 12),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.edit_outlined, size: 20),
                          onPressed: () => _addOrEditMemory(existing: mem),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.delete_outline,
                            size: 20,
                            color: AppTheme.danger,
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
            ..._memories.map(
              (mem) => Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: AppTheme.teal.withValues(alpha: 0.16),
                    child: Text(
                      mem.importance.toString(),
                      style: const TextStyle(color: AppTheme.teal),
                    ),
                  ),
                  title: Text(mem.content),
                  subtitle: Text(
                    'التصنيف: ${_arCategoryLabel(mem.category)} ${mem.userVerified ? "• موثق منك" : ""}',
                    style: const TextStyle(color: AppTheme.mutedText, fontSize: 12),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit_outlined, size: 20),
                        onPressed: () => _addOrEditMemory(existing: mem),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.delete_outline,
                          size: 20,
                          color: AppTheme.danger,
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

class _TraitBar extends StatelessWidget {
  final String label;
  final int value;

  const _TraitBar({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontSize: 13)),
            Text('$value / 5', style: const TextStyle(color: AppTheme.coral)),
          ],
        ),
        const SizedBox(height: 4),
        LinearProgressIndicator(
          value: value.clamp(1, 5) / 5.0,
          minHeight: 7,
          borderRadius: BorderRadius.circular(8),
          backgroundColor: AppTheme.cardElevated,
        ),
      ],
    );
  }
}
