class QuickTag {
  final String id;
  final String name;
  final int colorValue;
  final int lastActiveAt;

  const QuickTag({
    required this.id,
    required this.name,
    required this.colorValue,
    this.lastActiveAt = 0,
  });

  factory QuickTag.fromJson(Map<String, dynamic> json) {
    return QuickTag(
      id: json['id'] as String,
      name: json['name'] as String,
      colorValue: json['colorValue'] as int,
      lastActiveAt: (json['lastActiveAt'] as int?) ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'colorValue': colorValue,
        'lastActiveAt': lastActiveAt,
      };

  QuickTag copyWith({
    String? id,
    String? name,
    int? colorValue,
    int? lastActiveAt,
  }) {
    return QuickTag(
      id: id ?? this.id,
      name: name ?? this.name,
      colorValue: colorValue ?? this.colorValue,
      lastActiveAt: lastActiveAt ?? this.lastActiveAt,
    );
  }
}

class DayTagEntry {
  final String id;
  final String dateKey; // YYYY-MM-DD
  final String title;
  final String note;
  final String? tagId;
  final int colorValue;
  final bool reminderEnabled;
  final DateTime? reminderAt;
  final int notificationId;

  const DayTagEntry({
    required this.id,
    required this.dateKey,
    required this.title,
    this.note = '',
    this.tagId,
    this.colorValue = 0xFF1E3A8A,
    this.reminderEnabled = false,
    this.reminderAt,
    required this.notificationId,
  });

  factory DayTagEntry.fromJson(Map<String, dynamic> json) {
    return DayTagEntry(
      id: json['id'] as String,
      dateKey: json['dateKey'] as String,
      title: json['title'] as String,
      note: (json['note'] as String?) ?? '',
      tagId: json['tagId'] as String?,
      colorValue: (json['colorValue'] as int?) ?? 0xFF1E3A8A,
      reminderEnabled: (json['reminderEnabled'] as bool?) ?? false,
      reminderAt: json['reminderAt'] != null
          ? DateTime.tryParse(json['reminderAt'] as String)
          : null,
      notificationId: (json['notificationId'] as int?) ?? 1000,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'dateKey': dateKey,
        'title': title,
        'note': note,
        'tagId': tagId,
        'colorValue': colorValue,
        'reminderEnabled': reminderEnabled,
        'reminderAt': reminderAt?.toIso8601String(),
        'notificationId': notificationId,
      };

  DayTagEntry copyWith({
    String? id,
    String? dateKey,
    String? title,
    String? note,
    String? tagId,
    int? colorValue,
    bool? reminderEnabled,
    DateTime? reminderAt,
    int? notificationId,
  }) {
    return DayTagEntry(
      id: id ?? this.id,
      dateKey: dateKey ?? this.dateKey,
      title: title ?? this.title,
      note: note ?? this.note,
      tagId: tagId ?? this.tagId,
      colorValue: colorValue ?? this.colorValue,
      reminderEnabled: reminderEnabled ?? this.reminderEnabled,
      reminderAt: reminderAt ?? this.reminderAt,
      notificationId: notificationId ?? this.notificationId,
    );
  }
}
