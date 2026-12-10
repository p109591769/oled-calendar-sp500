class QuickTag {
  final String id;
  final String name;
  final int colorValue;

  const QuickTag({
    required this.id,
    required this.name,
    required this.colorValue,
  });

  factory QuickTag.fromJson(Map<String, dynamic> json) {
    return QuickTag(
      id: json['id'] as String,
      name: json['name'] as String,
      colorValue: json['colorValue'] as int,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'colorValue': colorValue,
      };

  QuickTag copyWith({String? id, String? name, int? colorValue}) {
    return QuickTag(
      id: id ?? this.id,
      name: name ?? this.name,
      colorValue: colorValue ?? this.colorValue,
    );
  }
}

class CalendarEventItem {
  final String id;
  final String dateKey; // YYYY-MM-DD
  final String title;
  final String note;
  final bool reminderEnabled;
  final DateTime? reminderAt;
  final int notificationId;

  const CalendarEventItem({
    required this.id,
    required this.dateKey,
    required this.title,
    required this.note,
    required this.reminderEnabled,
    required this.reminderAt,
    required this.notificationId,
  });

  factory CalendarEventItem.fromJson(Map<String, dynamic> json) {
    return CalendarEventItem(
      id: json['id'] as String,
      dateKey: json['dateKey'] as String,
      title: json['title'] as String,
      note: (json['note'] as String?) ?? '',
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
        'reminderEnabled': reminderEnabled,
        'reminderAt': reminderAt?.toIso8601String(),
        'notificationId': notificationId,
      };

  CalendarEventItem copyWith({
    String? id,
    String? dateKey,
    String? title,
    String? note,
    bool? reminderEnabled,
    DateTime? reminderAt,
    int? notificationId,
  }) {
    return CalendarEventItem(
      id: id ?? this.id,
      dateKey: dateKey ?? this.dateKey,
      title: title ?? this.title,
      note: note ?? this.note,
      reminderEnabled: reminderEnabled ?? this.reminderEnabled,
      reminderAt: reminderAt ?? this.reminderAt,
      notificationId: notificationId ?? this.notificationId,
    );
  }
}
