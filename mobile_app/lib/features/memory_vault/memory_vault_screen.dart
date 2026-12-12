import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/theme/app_theme.dart';

class MemoryVaultScreen extends StatefulWidget {
  final VirtualMumApiClient apiClient;
  final UserProfile user;
  final Listenable? refreshTrigger;

  const MemoryVaultScreen({
    super.key,
    required this.apiClient,
    required this.user,
    this.refreshTrigger,
  });

  @override
  State<MemoryVaultScreen> createState() => _MemoryVaultScreenState();
}

class _MemoryVaultScreenState extends State<MemoryVaultScreen> {
  PersonaProfile? _persona;
  List<MemoryModel> _memories = [];
  bool _loading = true;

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

  Future<void> _loadData() async {
    try {
      final results = await Future.wait([
        widget.apiClient.getPersona(widget.user.id),
        widget.apiClient.getMemories(widget.user.id),
      ]);
      if (mounted) {
        setState(() {
          _persona = results[0] as PersonaProfile;
          _memories = results[1] as List<MemoryModel>;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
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
            SnackBar(content: Text('تعذر حفظ المعلومة: $e')),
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
          SnackBar(content: Text('تعذر حذف المعلومة: $e')),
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
            content: Text('تمت إعادة ضبط الشخصية المتكيفة إلى نقطة البداية'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر إعادة الضبط: $e')),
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
    if (_loading && _persona == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final traits = _persona?.traits ?? const {};
    final isWide = MediaQuery.sizeOf(context).width >= 880;

    return RefreshIndicator(
      onRefresh: _loadData,
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.auto_awesome, color: AppTheme.coral),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'الشخصية المتكيفة',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _resetPersona,
                        child: const Text('إعادة ضبط'),
                      ),
                    ],
                  ),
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
                                  SnackBar(content: Text('تعذر تغيير النمط: $e')),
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
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'خزينة الذاكرة الشخصية',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                    Text(
                      'تحكم كامل: يمكنك تعديل أو حذف أي معلومة محفوظة',
                      style: TextStyle(color: AppTheme.mutedText, fontSize: 12),
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                onPressed: () => _addOrEditMemory(),
                icon: const Icon(Icons.add),
                label: const Text('إضافة'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_memories.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  'لا توجد ذكريات محفوظة بعد.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.mutedText),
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
