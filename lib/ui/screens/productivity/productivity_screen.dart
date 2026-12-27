import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/id_generator.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/search_filter_bar.dart';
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

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _noteSearchCtrl.dispose();
    _taskCtrl.dispose();
    super.dispose();
  }

  Future<void> _showReminderDialog({ReminderItem? existing}) async {
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    String priority = existing?.priority ?? 'medium';
    String category = existing?.category ?? 'Payment Collection';
    String repeat = existing?.repeatFrequency ?? 'none';
    DateTime dueAt = existing?.dueAt ?? DateTime.now().add(const Duration(hours: 2));

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null ? 'New Reminder' : 'Edit Reminder'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Title *'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Description'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: category,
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
                  onChanged: (v) {
                    if (v != null) setD(() => category = v);
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: priority,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Priority'),
                        items: const [
                          DropdownMenuItem(value: 'low', child: Text('Low')),
                          DropdownMenuItem(value: 'medium', child: Text('Medium')),
                          DropdownMenuItem(value: 'high', child: Text('High')),
                        ],
                        onChanged: (v) {
                          if (v != null) setD(() => priority = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: repeat,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Repeat'),
                        items: const [
                          DropdownMenuItem(value: 'none', child: Text('Once')),
                          DropdownMenuItem(value: 'daily', child: Text('Daily')),
                          DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
                          DropdownMenuItem(value: 'monthly', child: Text('Monthly')),
                        ],
                        onChanged: (v) {
                          if (v != null) setD(() => repeat = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: ctx,
                      initialDate: dueAt,
                      firstDate: DateTime.now().subtract(const Duration(days: 1)),
                      lastDate: DateTime.now().add(const Duration(days: 730)),
                    );
                    if (d == null || !ctx.mounted) return;
                    final t = await showTimePicker(
                      context: ctx,
                      initialTime: TimeOfDay.fromDateTime(dueAt),
                    );
                    if (t == null) return;
                    setD(() => dueAt = DateTime(d.year, d.month, d.day, t.hour, t.minute));
                  },
                  icon: const Icon(Icons.schedule, size: 18),
                  label: Text(AppFormatters.dateTime(dueAt)),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );

    if (ok != true || !mounted || titleCtrl.text.trim().isEmpty) return;
    final bizId = context.read<BusinessProvider>().businessId;
    if (bizId == null) return;
    final now = DateTime.now();

    final item = ReminderItem(
      id: existing?.id ?? IdGenerator.newId(),
      businessId: bizId,
      title: titleCtrl.text.trim(),
      description: descCtrl.text.trim(),
      dueAt: dueAt,
      priority: priority,
      category: category,
      repeatFrequency: repeat,
      isCompleted: existing?.isCompleted ?? false,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
    await context
        .read<ProductivityProvider>()
        .saveReminder(item, isNew: existing == null);
  }

  Future<void> _showAddTaskDialog(String bizId) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Daily Task'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'What needs to be done today?'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    if (ok == true && mounted && ctrl.text.trim().isNotEmpty && bizId.isNotEmpty) {
      await context.read<ProductivityProvider>().addTask(bizId, ctrl.text);
    }
  }

  Future<void> _showNoteDialog({NoteItem? existing}) async {
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final contentCtrl = TextEditingController(text: existing?.content ?? '');
    final catCtrl = TextEditingController(text: existing?.category ?? 'General');
    bool pinned = existing?.isPinned ?? false;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null ? 'New Note' : 'Edit Note'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Title *'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: catCtrl,
                  decoration: const InputDecoration(labelText: 'Category'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: contentCtrl,
                  maxLines: 4,
                  decoration: const InputDecoration(labelText: 'Content *'),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: pinned,
                  onChanged: (v) => setD(() => pinned = v ?? false),
                  title: const Text('Pin note'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );

    if (ok != true || !mounted || titleCtrl.text.trim().isEmpty) return;
    final bizId = context.read<BusinessProvider>().businessId;
    if (bizId == null) return;
    final now = DateTime.now();

    final note = NoteItem(
      id: existing?.id ?? IdGenerator.newId(),
      businessId: bizId,
      title: titleCtrl.text.trim(),
      content: contentCtrl.text.trim(),
      category: catCtrl.text.trim().isEmpty ? 'General' : catCtrl.text.trim(),
      isPinned: pinned,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
    await context.read<ProductivityProvider>().saveNote(note, isNew: existing == null);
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
                prod.reminders.isEmpty
                    ? EmptyState(
                        icon: Icons.alarm_add_outlined,
                        title: 'No reminders yet',
                        subtitle:
                            'Schedule offline reminders for dues, rent, restocking, and follow-ups.',
                        actionLabel: 'Add Reminder',
                        onAction: () => _showReminderDialog(),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
                        itemCount: prod.reminders.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final r = prod.reminders[i];
                          return AppCard(
                            child: ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Checkbox(
                                value: r.isCompleted,
                                onChanged: (_) => prod.toggleReminder(bizId, r),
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
                                '${r.priority == 'high' ? ' • HIGH' : ''}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: r.isOverdue ? AppColors.error : null,
                                ),
                              ),
                              trailing: PopupMenuButton<String>(
                                onSelected: (v) {
                                  if (v == 'postpone') {
                                    prod.postponeReminder(
                                      bizId,
                                      r,
                                      r.dueAt.add(const Duration(days: 1)),
                                    );
                                  } else if (v == 'edit') {
                                    _showReminderDialog(existing: r);
                                  } else if (v == 'delete') {
                                    prod.deleteReminder(bizId, r.id);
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
