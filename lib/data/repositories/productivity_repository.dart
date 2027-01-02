import '../../core/utils/id_generator.dart';
import '../../domain/models/productivity.dart';
import '../database/database_helper.dart';

class ProductivityRepository {
  ProductivityRepository({DatabaseHelper? dbHelper})
      : _dbHelper = dbHelper ?? DatabaseHelper.instance;

  final DatabaseHelper _dbHelper;

  // Reminders
  Future<List<ReminderItem>> getReminders(String businessId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'reminders',
      where: 'business_id = ?',
      whereArgs: [businessId],
      orderBy: 'is_completed ASC, due_at ASC',
    );
    return rows.map(ReminderItem.fromMap).toList();
  }

  Future<ReminderItem> saveReminder(ReminderItem item, {bool isNew = true}) async {
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      if (isNew) {
        await txn.insert('reminders', item.toMap());
      } else {
        await txn.update(
          'reminders',
          item.toMap(),
          where: 'id = ?',
          whereArgs: [item.id],
        );
      }
      await _dbHelper.enqueueSync(
        txn,
        businessId: item.businessId,
        entityType: 'reminder',
        entityId: item.id,
        operation: isNew ? 'insert' : 'update',
        payload: item.toMap(),
      );
    });
    _dbHelper.notifySyncCommitted(item.businessId);
    return item;
  }

  Future<void> toggleReminderCompleted(String id, bool completed) async {
    final db = await _dbHelper.database;
    final bizId = await db.transaction<String?>((txn) async {
      final nowIso = DateTime.now().toIso8601String();
      await txn.update(
        'reminders',
        {
          'is_completed': completed ? 1 : 0,
          'updated_at': nowIso,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      final rows = await txn.query(
        'reminders',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final row = Map<String, dynamic>.from(rows.first);
      final businessId = row['business_id'] as String;
      await _dbHelper.enqueueSync(
        txn,
        businessId: businessId,
        entityType: 'reminder',
        entityId: id,
        operation: 'update',
        payload: row,
      );
      return businessId;
    });
    if (bizId != null) _dbHelper.notifySyncCommitted(bizId);
  }

  /// Marks a reminder completed inside a transaction, preserves the completed
  /// row as history, and automatically schedules the next occurrence when the
  /// reminder repeats (preventing duplicate uncompleted recurrences).
  Future<ReminderItem?> completeAndRescheduleReminder(ReminderItem item) async {
    final db = await _dbHelper.database;
    final now = DateTime.now();

    final next = await db.transaction<ReminderItem?>((txn) async {
      await txn.update(
        'reminders',
        {
          'is_completed': 1,
          'updated_at': now.toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [item.id],
      );
      final completedRows = await txn.query(
        'reminders',
        where: 'id = ?',
        whereArgs: [item.id],
        limit: 1,
      );
      if (completedRows.isNotEmpty) {
        await _dbHelper.enqueueSync(
          txn,
          businessId: item.businessId,
          entityType: 'reminder',
          entityId: item.id,
          operation: 'update',
          payload: Map<String, dynamic>.from(completedRows.first),
        );
      }

      if (!item.isRepeating) return null;

      final nextDue = ReminderItem.nextOccurrence(item.dueAt, item.repeatFrequency);
      if (nextDue == null) return null;

      // Guard against duplicate recurrence with the same business, title and due timestamp.
      final existing = await txn.query(
        'reminders',
        columns: ['id'],
        where: 'business_id = ? AND title = ? AND due_at = ? AND is_completed = 0',
        whereArgs: [item.businessId, item.title, nextDue.toIso8601String()],
        limit: 1,
      );
      if (existing.isNotEmpty) return null;

      final nextItem = ReminderItem(
        id: IdGenerator.newId(),
        businessId: item.businessId,
        title: item.title,
        description: item.description,
        dueAt: nextDue,
        priority: item.priority,
        category: item.category,
        linkedType: item.linkedType,
        linkedId: item.linkedId,
        repeatFrequency: item.repeatFrequency,
        isCompleted: false,
        createdAt: now,
        updatedAt: now,
      );
      await txn.insert('reminders', nextItem.toMap());
      await _dbHelper.enqueueSync(
        txn,
        businessId: nextItem.businessId,
        entityType: 'reminder',
        entityId: nextItem.id,
        operation: 'insert',
        payload: nextItem.toMap(),
      );
      return nextItem;
    });
    _dbHelper.notifySyncCommitted(item.businessId);
    return next;
  }

  Future<void> postponeReminder(String id, DateTime newDueAt) async {
    final db = await _dbHelper.database;
    final bizId = await db.transaction<String?>((txn) async {
      await txn.update(
        'reminders',
        {
          'due_at': newDueAt.toIso8601String(),
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      final rows = await txn.query(
        'reminders',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final row = Map<String, dynamic>.from(rows.first);
      final businessId = row['business_id'] as String;
      await _dbHelper.enqueueSync(
        txn,
        businessId: businessId,
        entityType: 'reminder',
        entityId: id,
        operation: 'update',
        payload: row,
      );
      return businessId;
    });
    if (bizId != null) _dbHelper.notifySyncCommitted(bizId);
  }

  Future<void> deleteReminder(String id) async {
    final db = await _dbHelper.database;
    final bizId = await db.transaction<String?>((txn) async {
      final rows = await txn.query(
        'reminders',
        columns: ['business_id'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final businessId = rows.first['business_id'] as String;
      await txn.delete('reminders', where: 'id = ?', whereArgs: [id]);
      await _dbHelper.enqueueSync(
        txn,
        businessId: businessId,
        entityType: 'reminder',
        entityId: id,
        operation: 'delete',
        payload: {'id': id},
      );
      return businessId;
    });
    if (bizId != null) _dbHelper.notifySyncCommitted(bizId);
  }

  // Notes
  Future<List<NoteItem>> getNotes(String businessId, {String? query}) async {
    final db = await _dbHelper.database;
    final where = query != null && query.trim().isNotEmpty
        ? 'business_id = ? AND (title LIKE ? OR content LIKE ? OR category LIKE ?)'
        : 'business_id = ?';
    final args = query != null && query.trim().isNotEmpty
        ? [businessId, '%${query.trim()}%', '%${query.trim()}%', '%${query.trim()}%']
        : [businessId];
    final rows = await db.query(
      'notes',
      where: where,
      whereArgs: args,
      orderBy: 'is_pinned DESC, updated_at DESC',
    );
    return rows.map(NoteItem.fromMap).toList();
  }

  Future<NoteItem> saveNote(NoteItem note, {bool isNew = true}) async {
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      if (isNew) {
        await txn.insert('notes', note.toMap());
      } else {
        await txn.update('notes', note.toMap(), where: 'id = ?', whereArgs: [note.id]);
      }
      await _dbHelper.enqueueSync(
        txn,
        businessId: note.businessId,
        entityType: 'note',
        entityId: note.id,
        operation: isNew ? 'insert' : 'update',
        payload: note.toMap(),
      );
    });
    _dbHelper.notifySyncCommitted(note.businessId);
    return note;
  }

  Future<void> deleteNote(String id) async {
    final db = await _dbHelper.database;
    final bizId = await db.transaction<String?>((txn) async {
      final rows = await txn.query(
        'notes',
        columns: ['business_id'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final businessId = rows.first['business_id'] as String;
      await txn.delete('notes', where: 'id = ?', whereArgs: [id]);
      await _dbHelper.enqueueSync(
        txn,
        businessId: businessId,
        entityType: 'note',
        entityId: id,
        operation: 'delete',
        payload: {'id': id},
      );
      return businessId;
    });
    if (bizId != null) _dbHelper.notifySyncCommitted(bizId);
  }

  // Daily Tasks
  Future<List<TaskItem>> getTasks(String businessId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'tasks',
      where: 'business_id = ?',
      whereArgs: [businessId],
      orderBy: 'is_completed ASC, created_at DESC',
    );
    return rows.map(TaskItem.fromMap).toList();
  }

  Future<TaskItem> addTask(String businessId, String title) async {
    final db = await _dbHelper.database;
    final now = DateTime.now();
    final task = TaskItem(
      id: IdGenerator.newId(),
      businessId: businessId,
      title: title.trim(),
      taskDate: now,
      createdAt: now,
    );
    await db.transaction((txn) async {
      await txn.insert('tasks', task.toMap());
      await _dbHelper.enqueueSync(
        txn,
        businessId: businessId,
        entityType: 'task',
        entityId: task.id,
        operation: 'insert',
        payload: task.toMap(),
      );
    });
    _dbHelper.notifySyncCommitted(businessId);
    return task;
  }

  Future<void> toggleTask(String id, bool completed) async {
    final db = await _dbHelper.database;
    final bizId = await db.transaction<String?>((txn) async {
      await txn.update(
        'tasks',
        {'is_completed': completed ? 1 : 0},
        where: 'id = ?',
        whereArgs: [id],
      );
      final rows = await txn.query(
        'tasks',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final row = Map<String, dynamic>.from(rows.first);
      final businessId = row['business_id'] as String;
      await _dbHelper.enqueueSync(
        txn,
        businessId: businessId,
        entityType: 'task',
        entityId: id,
        operation: 'update',
        payload: row,
      );
      return businessId;
    });
    if (bizId != null) _dbHelper.notifySyncCommitted(bizId);
  }

  Future<void> deleteTask(String id) async {
    final db = await _dbHelper.database;
    final bizId = await db.transaction<String?>((txn) async {
      final rows = await txn.query(
        'tasks',
        columns: ['business_id'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final businessId = rows.first['business_id'] as String;
      await txn.delete('tasks', where: 'id = ?', whereArgs: [id]);
      await _dbHelper.enqueueSync(
        txn,
        businessId: businessId,
        entityType: 'task',
        entityId: id,
        operation: 'delete',
        payload: {'id': id},
      );
      return businessId;
    });
    if (bizId != null) _dbHelper.notifySyncCommitted(bizId);
  }

  // Notifications
  Future<List<AppNotification>> getNotifications(String businessId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'notifications',
      where: 'business_id = ?',
      whereArgs: [businessId],
      orderBy: 'created_at DESC',
      limit: 100,
    );
    return rows.map(AppNotification.fromMap).toList();
  }

  Future<void> addNotification({
    required String businessId,
    required String title,
    required String body,
    required String type,
    String? referenceId,
  }) async {
    final db = await _dbHelper.database;
    // Avoid duplicating unread notifications with same type + reference
    if (referenceId != null) {
      final existing = await db.query(
        'notifications',
        where: 'business_id = ? AND type = ? AND reference_id = ? AND is_read = 0',
        whereArgs: [businessId, type, referenceId],
        limit: 1,
      );
      if (existing.isNotEmpty) return;
    }
    await db.insert('notifications', {
      'id': IdGenerator.newId(),
      'business_id': businessId,
      'title': title,
      'body': body,
      'type': type,
      'is_read': 0,
      'reference_id': referenceId,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> markNotificationRead(String id) async {
    final db = await _dbHelper.database;
    await db.update('notifications', {'is_read': 1}, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> markAllNotificationsRead(String businessId) async {
    final db = await _dbHelper.database;
    await db.update(
      'notifications',
      {'is_read': 1},
      where: 'business_id = ?',
      whereArgs: [businessId],
    );
  }
}
