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
    if (isNew) {
      await db.insert('reminders', item.toMap());
    } else {
      await db.update(
        'reminders',
        item.toMap(),
        where: 'id = ?',
        whereArgs: [item.id],
      );
    }
    return item;
  }

  Future<void> toggleReminderCompleted(String id, bool completed) async {
    final db = await _dbHelper.database;
    await db.update(
      'reminders',
      {
        'is_completed': completed ? 1 : 0,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> postponeReminder(String id, DateTime newDueAt) async {
    final db = await _dbHelper.database;
    await db.update(
      'reminders',
      {
        'due_at': newDueAt.toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteReminder(String id) async {
    final db = await _dbHelper.database;
    await db.delete('reminders', where: 'id = ?', whereArgs: [id]);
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
    if (isNew) {
      await db.insert('notes', note.toMap());
    } else {
      await db.update('notes', note.toMap(), where: 'id = ?', whereArgs: [note.id]);
    }
    return note;
  }

  Future<void> deleteNote(String id) async {
    final db = await _dbHelper.database;
    await db.delete('notes', where: 'id = ?', whereArgs: [id]);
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
    await db.insert('tasks', task.toMap());
    return task;
  }

  Future<void> toggleTask(String id, bool completed) async {
    final db = await _dbHelper.database;
    await db.update(
      'tasks',
      {'is_completed': completed ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteTask(String id) async {
    final db = await _dbHelper.database;
    await db.delete('tasks', where: 'id = ?', whereArgs: [id]);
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
