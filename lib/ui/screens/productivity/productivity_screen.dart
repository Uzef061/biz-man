import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/id_generator.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/search_filter_bar.dart';
import '../../../data/services/notification_service.dart';
import '../../../domain/models/productivity.dart';
import '../../providers/business_provider.dart';
import '../../providers/productivity_provider.dart';

class ProductivityScreen extends StatefulWidget {
  const ProductivityScreen({super.key});

  @override
  State<ProductivityScreen> createState() => _ProductivityScreenState();
}

class _ProductivityScreenState extends State<ProductivityScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  final _noteSearchCtrl = TextEditingController();
  final _taskCtrl = TextEditingController();
  bool? _notifPermissionGranted;
  bool? _exactAlarmGranted;
  bool _testingNotif = false;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshNotifStatus());
  }

  Future<void> _refreshNotifStatus() async {
    final prod = context.read<ProductivityProvider>();
    final hasNotif = await prod.hasNotificationPermission();
    final hasExact = hasNotif ? await prod.hasExactAlarmPermission() : false;
    if (mounted) {
      setState(() {
        _notifPermissionGranted = hasNotif;
        _exactAlarmGranted = hasExact;
      });
    }
  }

  void _showScheduleSnackBar(ScheduleResult result, {String? prefix}) {
    if (!mounted) return;
    final text = prefix == null ? result.message : '$prefix ${result.message}';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: result.status == ScheduleStatus.failed
            ? AppColors.error
            : null,
        action: result.needsPermission
            ? SnackBarAction(
                label: 'Settings',
                onPressed: () {
                  context.read<ProductivityProvider>().openNotificationSettings();
                },
              )
            : null,
      ),
    );
  }

  Future<void> _sendTestNotification() async {
    if (_testingNotif) return;
    setState(() => _testingNotif = true);
    try {
      final prod = context.read<ProductivityProvider>();
      final result = await prod.sendTestNotification();
      await _refreshNotifStatus();
      if (!mounted) return;
      if (result.isScheduled && result.scheduledAt != null) {
        _showScheduleSnackBar(
          result,
          prefix: 'Test scheduled for ${AppFormatters.dateTime(result.scheduledAt!)}.',
        );
      } else {
        _showScheduleSnackBar(result);
      }
    } finally {
      if (mounted) setState(() => _testingNotif = false);
    }
  }

  Future<void> _enableNotifications() async {
    final prod = context.read<ProductivityProvider>();
    final granted = await prod.requestNotificationPermission();
    await _refreshNotifStatus();
    if (!mounted) return;
    if (!granted) {
      _showScheduleSnackBar(
        const ScheduleResult(
          status: ScheduleStatus.permissionDenied,
          message: 'Please enable Notifications for BizManager in Android Settings.',
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Notifications enabled.')),
      );
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _noteSearchCtrl.dispose();
    _taskCtrl.dispose();
    super.dispose();
  }

  Future<void> _showReminderDialog({ReminderItem? existing}) async {
    final bizId = context.read<BusinessProvider>().businessId;
    if (bizId == null) return;
    final result = await showDialog<ScheduleResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ReminderFormDialog(businessId: bizId, existing: existing),
    );
    if (result != null && mounted) {
      await _refreshNotifStatus();
      _showScheduleSnackBar(
        result,
        prefix: existing == null ? 'Reminder saved.' : 'Reminder updated.',
      );
    }
  }

  Future<void> _showAddTaskDialog(String bizId) async {
    if (bizId.isEmpty) return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AddTaskDialog(businessId: bizId),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Task added.')),
      );
    }
  }

  Future<void> _showNoteDialog({NoteItem? existing}) async {
    final bizId = context.read<BusinessProvider>().businessId;
    if (bizId == null) return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _NoteFormDialog(businessId: bizId, existing: existing),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(existing == null ? 'Note saved.' : 'Note updated.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bizId = context.watch<BusinessProvider>().businessId ?? '';
    final prod = context.watch<ProductivityProvider>();
    final noteQ = _noteSearchCtrl.text.trim().toLowerCase();
    final filteredNotes = prod.notes.where((n) {
      if (noteQ.isEmpty) return true;
      return n.title.toLowerCase().contains(noteQ) ||
          n.content.toLowerCase().contains(noteQ) ||
          n.category.toLowerCase().contains(noteQ);
    }).toList();

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          TabBar(
            controller: _tabCtrl,
            tabs: const [
              Tab(text: 'Reminders'),
              Tab(text: 'Notes'),
              Tab(text: 'Daily Tasks'),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: _tabCtrl,
              children: [
                // Reminders
                Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                      child: AppCard(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        child: Row(
                          children: [
                            Icon(
                              _notifPermissionGranted == false
                                  ? Icons.notifications_off_outlined
                                  : _exactAlarmGranted == false
                                      ? Icons.schedule_outlined
                                      : Icons.notifications_active_outlined,
                              size: 18,
                              color: _notifPermissionGranted == false
                                  ? AppColors.error
                                  : _exactAlarmGranted == false
                                      ? AppColors.warning
                                      : AppColors.success,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _notifPermissionGranted == false
                                    ? 'Notifications blocked — enable in Settings'
                                    : _exactAlarmGranted == false
                                        ? 'Reminders active (inexact mode)'
                                        : 'Reminder alarms ready',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                            ),
                            if (_notifPermissionGranted == false)
                              TextButton(
                                onPressed: _enableNotifications,
                                child: const Text('Enable'),
                              )
                            else
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  minimumSize: Size.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                onPressed: _testingNotif ? null : _sendTestNotification,
                                icon: _testingNotif
                                    ? const SizedBox(
                                        width: 12,
                                        height: 12,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Icon(Icons.notifications_outlined, size: 15),
                                label: const Text('Test 1m', style: TextStyle(fontSize: 12)),
                              ),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: prod.reminders.isEmpty
                          ? EmptyState(
                              icon: Icons.alarm_add_outlined,
                              title: 'No reminders yet',
                              subtitle:
                                  'Schedule offline reminders for dues, rent, restocking, and follow-ups.',
                              actionLabel: 'Add Reminder',
                              onAction: () => _showReminderDialog(),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
                              itemCount: prod.reminders.length,
                              separatorBuilder: (_, _) => const SizedBox(height: 8),
                              itemBuilder: (_, i) {
                                final r = prod.reminders[i];
                                return AppCard(
                                  child: ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: Checkbox(
                                      value: r.isCompleted,
                                      onChanged: (_) async {
                                        final outcome = await prod.toggleReminder(bizId, r);
                                        if (!context.mounted) return;
                                        if (outcome.nextReminder != null) {
                                          final res = outcome.scheduleResult;
                                          final prefix =
                                              'Completed. Next scheduled for ${AppFormatters.dateTime(outcome.nextReminder!.dueAt)}.';
                                          if (res != null) {
                                            _showScheduleSnackBar(res, prefix: prefix);
                                          } else {
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              SnackBar(content: Text(prefix)),
                                            );
                                          }
                                        }
                                      },
                                    ),
                                    title: Text(
                                      r.title,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        decoration: r.isCompleted
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                    subtitle: Text(
                                      '${AppFormatters.dateTime(r.dueAt)} • ${r.category}'
                                      '${r.isRepeating ? ' • Repeats ${r.repeatFrequency}' : ''}'
                                      '${r.priority == 'high' ? ' • HIGH' : ''}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: r.isOverdue ? AppColors.error : null,
                                      ),
                                    ),
                                    trailing: PopupMenuButton<String>(
                                      onSelected: (v) async {
                                        if (v == 'postpone') {
                                          final nextBase = r.dueAt.isBefore(DateTime.now())
                                              ? DateTime.now()
                                              : r.dueAt;
                                          final res = await prod.postponeReminder(
                                            bizId,
                                            r,
                                            nextBase.add(const Duration(days: 1)),
                                          );
                                          if (mounted) {
                                            _showScheduleSnackBar(res, prefix: 'Postponed.');
                                          }
                                        } else if (v == 'edit') {
                                          _showReminderDialog(existing: r);
                                        } else if (v == 'delete') {
                                          await prod.deleteReminder(bizId, r.id);
                                        }
                                      },
                                      itemBuilder: (_) => const [
                                        PopupMenuItem(value: 'postpone', child: Text('Postpone +1 day')),
                                        PopupMenuItem(value: 'edit', child: Text('Edit')),
                                        PopupMenuItem(value: 'delete', child: Text('Delete')),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),

                // Notes
                Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                      child: SearchFilterBar(
                        controller: _noteSearchCtrl,
                        hintText: 'Search notes...',
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    Expanded(
                      child: filteredNotes.isEmpty
                          ? EmptyState(
                              icon: Icons.note_add_outlined,
                              title: 'No notes yet',
                              subtitle: 'Keep important supplier terms, ideas, or follow-ups.',
                              actionLabel: 'Add Note',
                              onAction: () => _showNoteDialog(),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                              itemCount: filteredNotes.length,
                              separatorBuilder: (_, _) => const SizedBox(height: 8),
                              itemBuilder: (_, i) {
                                final n = filteredNotes[i];
                                return AppCard(
                                  onTap: () => _showNoteDialog(existing: n),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          if (n.isPinned)
                                            const Padding(
                                              padding: EdgeInsets.only(right: 6),
                                              child: Icon(Icons.push_pin_rounded,
                                                  size: 16, color: AppColors.primary),
                                            ),
                                          Expanded(
                                            child: Text(
                                              n.title,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 15,
                                              ),
                                            ),
                                          ),
                                          IconButton(
                                            icon: const Icon(Icons.delete_outline, size: 18),
                                            onPressed: () => prod.deleteNote(bizId, n.id),
                                          ),
                                        ],
                                      ),
                                      Text(n.content, maxLines: 3, overflow: TextOverflow.ellipsis),
                                      const SizedBox(height: 6),
                                      Text(
                                        '${n.category} • ${AppFormatters.date(n.updatedAt)}',
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),

                // Daily Tasks
                Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _taskCtrl,
                              decoration: const InputDecoration(
                                hintText: 'Add a quick daily task...',
                              ),
                              onSubmitted: (val) {
                                if (val.trim().isEmpty) return;
                                prod.addTask(bizId, val);
                                _taskCtrl.clear();
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            onPressed: () {
                              if (_taskCtrl.text.trim().isEmpty) return;
                              prod.addTask(bizId, _taskCtrl.text);
                              _taskCtrl.clear();
                            },
                            child: const Text('Add'),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: prod.tasks.isEmpty
                          ? const EmptyState(
                              icon: Icons.check_circle_outline,
                              title: 'No daily tasks',
                              subtitle: 'Track your daily shop checklist here.',
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                              itemCount: prod.tasks.length,
                              separatorBuilder: (_, _) => const SizedBox(height: 6),
                              itemBuilder: (_, i) {
                                final t = prod.tasks[i];
                                return AppCard(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  child: ListTile(
                                    dense: true,
                                    leading: Checkbox(
                                      value: t.isCompleted,
                                      onChanged: (v) =>
                                          prod.toggleTask(bizId, t.id, v ?? false),
                                    ),
                                    title: Text(
                                      t.title,
                                      style: TextStyle(
                                        decoration: t.isCompleted
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                    trailing: IconButton(
                                      icon: const Icon(Icons.close, size: 18),
                                      onPressed: () => prod.deleteTask(bizId, t.id),
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          if (_tabCtrl.index == 0) {
            _showReminderDialog();
          } else if (_tabCtrl.index == 1) {
            _showNoteDialog();
          } else {
            _showAddTaskDialog(bizId);
          }
        },
        child: const Icon(Icons.add),
      ),
    );
  }
}

class _ReminderFormDialog extends StatefulWidget {
  const _ReminderFormDialog({required this.businessId, this.existing});
  final String businessId;
  final ReminderItem? existing;

  @override
  State<_ReminderFormDialog> createState() => _ReminderFormDialogState();
}

class _ReminderFormDialogState extends State<_ReminderFormDialog> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _descCtrl;
  late String _priority;
  late String _category;
  late String _repeat;
  late DateTime _dueAt;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _titleCtrl = TextEditingController(text: e?.title ?? '');
    _descCtrl = TextEditingController(text: e?.description ?? '');
    _priority = e?.priority ?? 'medium';
    _category = e?.category ?? 'Payment Collection';
    _repeat = e?.repeatFrequency ?? 'none';
    _dueAt = e?.dueAt ?? DateTime.now().add(const Duration(hours: 2));
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (_titleCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Title is required.');
      return;
    }
    if (_repeat == 'none' && !_dueAt.isAfter(DateTime.now())) {
      setState(() => _error = 'Choose a future date and time for a one-time reminder.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final now = DateTime.now();
      final item = ReminderItem(
        id: widget.existing?.id ?? IdGenerator.newId(),
        businessId: widget.businessId,
        title: _titleCtrl.text.trim(),
        description: _descCtrl.text.trim(),
        dueAt: _dueAt,
        priority: _priority,
        category: _category,
        repeatFrequency: _repeat,
        isCompleted: widget.existing?.isCompleted ?? false,
        createdAt: widget.existing?.createdAt ?? now,
        updatedAt: now,
      );
      final result = await context
          .read<ProductivityProvider>()
          .saveReminder(item, isNew: widget.existing == null);
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to save reminder: $e';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? 'New Reminder' : 'Edit Reminder'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: _titleCtrl, enabled: !_saving, decoration: const InputDecoration(labelText: 'Title *')),
            const SizedBox(height: 10),
            TextField(controller: _descCtrl, enabled: !_saving, maxLines: 2, decoration: const InputDecoration(labelText: 'Description')),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _category,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Category'),
              items: const [
                DropdownMenuItem(value: 'Payment Collection', child: Text('Payment Collection')),
                DropdownMenuItem(value: 'Supplier Payment', child: Text('Supplier Payment')),
                DropdownMenuItem(value: 'Rent & Utilities', child: Text('Rent & Utilities')),
                DropdownMenuItem(value: 'Stock Reorder', child: Text('Stock Reorder')),
                DropdownMenuItem(value: 'Follow-up', child: Text('Follow-up')),
                DropdownMenuItem(value: 'Licence Renewal', child: Text('Licence Renewal')),
                DropdownMenuItem(value: 'General', child: Text('General')),
              ],
              onChanged: _saving ? null : (v) { if (v != null) setState(() => _category = v); },
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _priority,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Priority'),
                    items: const [
                      DropdownMenuItem(value: 'low', child: Text('Low')),
                      DropdownMenuItem(value: 'medium', child: Text('Medium')),
                      DropdownMenuItem(value: 'high', child: Text('High')),
                    ],
                    onChanged: _saving ? null : (v) { if (v != null) setState(() => _priority = v); },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _repeat,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Repeat'),
                    items: const [
                      DropdownMenuItem(value: 'none', child: Text('Once')),
                      DropdownMenuItem(value: 'daily', child: Text('Daily')),
                      DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
                      DropdownMenuItem(value: 'monthly', child: Text('Monthly')),
                      DropdownMenuItem(value: 'yearly', child: Text('Yearly')),
                    ],
                    onChanged: _saving ? null : (v) { if (v != null) setState(() => _repeat = v); },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _saving
                  ? null
                  : () async {
                      final firstDate = DateTime.now().subtract(const Duration(days: 1));
                      final safeInitial = _dueAt.isBefore(firstDate) ? DateTime.now() : _dueAt;
                      final d = await showDatePicker(
                        context: context,
                        initialDate: safeInitial,
                        firstDate: firstDate,
                        lastDate: DateTime.now().add(const Duration(days: 730)),
                      );
                      if (d == null || !context.mounted) return;
                      final t = await showTimePicker(
                        context: context,
                        initialTime: TimeOfDay.fromDateTime(_dueAt),
                      );
                      if (t == null || !context.mounted) return;
                      setState(() => _dueAt = DateTime(d.year, d.month, d.day, t.hour, t.minute));
                    },
              icon: const Icon(Icons.schedule, size: 18),
              label: Text(AppFormatters.dateTime(_dueAt)),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: AppColors.error, fontSize: 12)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('Save'),
        ),
      ],
    );
  }
}

class _NoteFormDialog extends StatefulWidget {
  const _NoteFormDialog({required this.businessId, this.existing});
  final String businessId;
  final NoteItem? existing;

  @override
  State<_NoteFormDialog> createState() => _NoteFormDialogState();
}

class _NoteFormDialogState extends State<_NoteFormDialog> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _contentCtrl;
  late final TextEditingController _catCtrl;
  late bool _pinned;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _titleCtrl = TextEditingController(text: e?.title ?? '');
    _contentCtrl = TextEditingController(text: e?.content ?? '');
    _catCtrl = TextEditingController(text: e?.category ?? 'General');
    _pinned = e?.isPinned ?? false;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _contentCtrl.dispose();
    _catCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (_titleCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Title is required.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final now = DateTime.now();
      final note = NoteItem(
        id: widget.existing?.id ?? IdGenerator.newId(),
        businessId: widget.businessId,
        title: _titleCtrl.text.trim(),
        content: _contentCtrl.text.trim(),
        category: _catCtrl.text.trim().isEmpty ? 'General' : _catCtrl.text.trim(),
        isPinned: _pinned,
        createdAt: widget.existing?.createdAt ?? now,
        updatedAt: now,
      );
      await context.read<ProductivityProvider>().saveNote(note, isNew: widget.existing == null);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to save note: $e';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? 'New Note' : 'Edit Note'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: _titleCtrl, enabled: !_saving, decoration: const InputDecoration(labelText: 'Title *')),
            const SizedBox(height: 10),
            TextField(controller: _catCtrl, enabled: !_saving, decoration: const InputDecoration(labelText: 'Category')),
            const SizedBox(height: 10),
            TextField(controller: _contentCtrl, enabled: !_saving, maxLines: 4, decoration: const InputDecoration(labelText: 'Content *')),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _pinned,
              onChanged: _saving ? null : (v) => setState(() => _pinned = v ?? false),
              title: const Text('Pin note'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: AppColors.error, fontSize: 12)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('Save'),
        ),
      ],
    );
  }
}

class _AddTaskDialog extends StatefulWidget {
  const _AddTaskDialog({required this.businessId});
  final String businessId;

  @override
  State<_AddTaskDialog> createState() => _AddTaskDialogState();
}

class _AddTaskDialogState extends State<_AddTaskDialog> {
  final _ctrl = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (_ctrl.text.trim().isEmpty) {
      setState(() => _error = 'Task title is required.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await context.read<ProductivityProvider>().addTask(widget.businessId, _ctrl.text);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to add task: $e';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New Daily Task'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _ctrl,
            enabled: !_saving,
            autofocus: true,
            decoration: const InputDecoration(hintText: 'What needs to be done today?'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: AppColors.error, fontSize: 12)),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('Add'),
        ),
      ],
    );
  }
}
