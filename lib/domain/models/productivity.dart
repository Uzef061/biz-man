class ReminderItem {
  const ReminderItem({
    required this.id,
    required this.businessId,
    required this.title,
    this.description = '',
    required this.dueAt,
    this.priority = 'medium', // low, medium, high
    this.category = 'General',
    this.linkedType,
    this.linkedId,
    this.linkedName,
    this.repeatFrequency = 'none', // none, daily, weekly, monthly, yearly
    this.isCompleted = false,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String businessId;
  final String title;
  final String description;
  final DateTime dueAt;
  final String priority;
  final String category;
  final String? linkedType;
  final String? linkedId;
  final String? linkedName;
  final String repeatFrequency;
  final bool isCompleted;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isOverdue => !isCompleted && dueAt.isBefore(DateTime.now());
  bool get isRepeating => repeatFrequency != 'none';

  /// Computes the next recurrence preserving wall-clock time and safely
  /// clamping month-end and leap-year dates (e.g. Jan 31 -> Feb 28/29,
  /// Feb 29 2024 + 1 year -> Feb 28 2025).
  static DateTime? nextOccurrence(DateTime from, String frequency) {
    int daysInMonth(int year, int month) {
      final firstNext = month == 12 ? DateTime(year + 1, 1, 1) : DateTime(year, month + 1, 1);
      return firstNext.subtract(const Duration(days: 1)).day;
    }

    switch (frequency.toLowerCase()) {
      case 'daily':
        return DateTime(from.year, from.month, from.day + 1, from.hour, from.minute);
      case 'weekly':
        return DateTime(from.year, from.month, from.day + 7, from.hour, from.minute);
      case 'monthly':
        final nextMonth = from.month == 12 ? 1 : from.month + 1;
        final nextYear = from.month == 12 ? from.year + 1 : from.year;
        final maxDay = daysInMonth(nextYear, nextMonth);
        return DateTime(
          nextYear,
          nextMonth,
          from.day <= maxDay ? from.day : maxDay,
          from.hour,
          from.minute,
        );
      case 'yearly':
        final nextYear = from.year + 1;
        final maxDay = daysInMonth(nextYear, from.month);
        return DateTime(
          nextYear,
          from.month,
          from.day <= maxDay ? from.day : maxDay,
          from.hour,
          from.minute,
        );
      default:
        return null;
    }
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'business_id': businessId,
        'title': title,
        'description': description,
        'due_at': dueAt.toIso8601String(),
        'priority': priority,
        'category': category,
        'linked_type': linkedType,
        'linked_id': linkedId,
        'linked_name': linkedName,
        'repeat_frequency': repeatFrequency,
        'is_completed': isCompleted ? 1 : 0,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory ReminderItem.fromMap(Map<String, dynamic> map) => ReminderItem(
        id: map['id'] as String,
        businessId: map['business_id'] as String,
        title: map['title'] as String,
        description: map['description'] as String? ?? '',
        dueAt: DateTime.parse(map['due_at'] as String),
        priority: map['priority'] as String? ?? 'medium',
        category: map['category'] as String? ?? 'General',
        linkedType: map['linked_type'] as String?,
        linkedId: map['linked_id'] as String?,
        linkedName: map['linked_name'] as String?,
        repeatFrequency: map['repeat_frequency'] as String? ?? 'none',
        isCompleted: (map['is_completed'] as int? ?? 0) == 1,
        createdAt: DateTime.parse(map['created_at'] as String),
        updatedAt: DateTime.parse(map['updated_at'] as String),
      );
}

class NoteItem {
  const NoteItem({
    required this.id,
    required this.businessId,
    required this.title,
    required this.content,
    this.category = 'General',
    this.isPinned = false,
    this.linkedType,
    this.linkedId,
    this.linkedName,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String businessId;
  final String title;
  final String content;
  final String category;
  final bool isPinned;
  final String? linkedType;
  final String? linkedId;
  final String? linkedName;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, dynamic> toMap() => {
        'id': id,
        'business_id': businessId,
        'title': title,
        'content': content,
        'category': category,
        'is_pinned': isPinned ? 1 : 0,
        'linked_type': linkedType,
        'linked_id': linkedId,
        'linked_name': linkedName,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory NoteItem.fromMap(Map<String, dynamic> map) => NoteItem(
        id: map['id'] as String,
        businessId: map['business_id'] as String,
        title: map['title'] as String,
        content: map['content'] as String,
        category: map['category'] as String? ?? 'General',
        isPinned: (map['is_pinned'] as int? ?? 0) == 1,
        linkedType: map['linked_type'] as String?,
        linkedId: map['linked_id'] as String?,
        linkedName: map['linked_name'] as String?,
        createdAt: DateTime.parse(map['created_at'] as String),
        updatedAt: DateTime.parse(map['updated_at'] as String),
      );
}

class TaskItem {
  const TaskItem({
    required this.id,
    required this.businessId,
    required this.title,
    this.isCompleted = false,
    required this.taskDate,
    required this.createdAt,
  });

  final String id;
  final String businessId;
  final String title;
  final bool isCompleted;
  final DateTime taskDate;
  final DateTime createdAt;

  Map<String, dynamic> toMap() => {
        'id': id,
        'business_id': businessId,
        'title': title,
        'is_completed': isCompleted ? 1 : 0,
        'task_date': taskDate.toIso8601String(),
        'created_at': createdAt.toIso8601String(),
      };

  factory TaskItem.fromMap(Map<String, dynamic> map) => TaskItem(
        id: map['id'] as String,
        businessId: map['business_id'] as String,
        title: map['title'] as String,
        isCompleted: (map['is_completed'] as int? ?? 0) == 1,
        taskDate: DateTime.parse(map['task_date'] as String),
        createdAt: DateTime.parse(map['created_at'] as String),
      );
}

class AppNotification {
  const AppNotification({
    required this.id,
    required this.businessId,
    required this.title,
    required this.body,
    required this.type, // low_stock, customer_due, supplier_due, reminder, task, sync
    this.isRead = false,
    this.referenceId,
    required this.createdAt,
  });

  final String id;
  final String businessId;
  final String title;
  final String body;
  final String type;
  final bool isRead;
  final String? referenceId;
  final DateTime createdAt;

  Map<String, dynamic> toMap() => {
        'id': id,
        'business_id': businessId,
        'title': title,
        'body': body,
        'type': type,
        'is_read': isRead ? 1 : 0,
        'reference_id': referenceId,
        'created_at': createdAt.toIso8601String(),
      };

  factory AppNotification.fromMap(Map<String, dynamic> map) => AppNotification(
        id: map['id'] as String,
        businessId: map['business_id'] as String,
        title: map['title'] as String,
        body: map['body'] as String,
        type: map['type'] as String? ?? 'reminder',
        isRead: (map['is_read'] as int? ?? 0) == 1,
        referenceId: map['reference_id'] as String?,
        createdAt: DateTime.parse(map['created_at'] as String),
      );
}
