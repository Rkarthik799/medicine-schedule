import 'package:flutter/material.dart';

class Medicine {
  final String id;
  final String name;
  final String dosage;
  final List<TimeOfDay> times;
  final bool isDaily;
  final List<int> weekDays;
  final String timeZone;
  final String? audioPath;

  const Medicine({
    required this.id,
    required this.name,
    required this.dosage,
    required this.times,
    required this.timeZone,
    this.isDaily = true,
    this.weekDays = const [],
    this.audioPath,
  });

  Medicine copyWith({
    String? id,
    String? name,
    String? dosage,
    List<TimeOfDay>? times,
    bool? isDaily,
    List<int>? weekDays,
    String? timeZone,
    String? audioPath,
    bool clearAudioPath = false,
  }) {
    return Medicine(
      id: id ?? this.id,
      name: name ?? this.name,
      dosage: dosage ?? this.dosage,
      times: times ?? this.times,
      isDaily: isDaily ?? this.isDaily,
      weekDays: weekDays ?? this.weekDays,
      timeZone: timeZone ?? this.timeZone,
      audioPath: clearAudioPath ? null : audioPath ?? this.audioPath,
    );
  }

  Map<String, dynamic> toLocalMap() => {
    'id': id,
    'name': name,
    'dosage': dosage,
    'times': times.map((t) => {'hour': t.hour, 'minute': t.minute}).toList(),
    'isDaily': isDaily,
    'weekDays': weekDays,
    'timeZone': timeZone,
    if (audioPath != null) 'audioPath': audioPath,
  };

  Map<String, dynamic> toFirestoreMap() => {
    'name': name,
    'dosage': dosage,
    'times': times.map((t) => {'hour': t.hour, 'minute': t.minute}).toList(),
    'isDaily': isDaily,
    'weekDays': weekDays,
    'timeZone': timeZone,
    'notificationSlots': notificationSlots.map((slot) => slot.toMap()).toList(),
  };

  List<MedicineNotificationSlot> get notificationSlots {
    final slots = <MedicineNotificationSlot>[];
    for (final time in times) {
      if (isDaily) {
        slots.add(
          MedicineNotificationSlot(
            notificationId: stableNotificationId(id, time),
            hour: time.hour,
            minute: time.minute,
          ),
        );
      } else {
        for (final weekDay in weekDays.toSet()) {
          slots.add(
            MedicineNotificationSlot(
              notificationId: stableNotificationId(id, time, weekDay),
              hour: time.hour,
              minute: time.minute,
              weekDay: weekDay,
            ),
          );
        }
      }
    }
    return slots;
  }

  Map<String, dynamic> toEditorMap() => {
    'name': name,
    'dosage': dosage,
    'times': List<TimeOfDay>.from(times),
    'isDaily': isDaily,
    'weekDays': List<int>.from(weekDays),
    'audioPath': audioPath,
  };

  factory Medicine.fromMap(
    Map<String, dynamic> map, {
    String? documentId,
    String fallbackTimeZone = 'UTC',
  }) {
    final rawTimes = map['times'] as List? ?? const [];
    final times = rawTimes.map((raw) {
      if (raw is String) {
        final parts = raw.split(':');
        return TimeOfDay(
          hour: int.tryParse(parts.first) ?? 0,
          minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
        );
      }
      final value = Map<String, dynamic>.from(raw as Map);
      return TimeOfDay(
        hour: (value['hour'] as num?)?.toInt() ?? 0,
        minute: (value['minute'] as num?)?.toInt() ?? 0,
      );
    }).toList();

    return Medicine(
      id: documentId ?? map['id'] as String? ?? '',
      name: map['name'] as String? ?? '',
      dosage: map['dosage'] as String? ?? '',
      times: times,
      isDaily: map['isDaily'] as bool? ?? true,
      weekDays: (map['weekDays'] as List? ?? const [])
          .map((day) => (day as num).toInt())
          .toList(),
      timeZone: map['timeZone'] as String? ?? fallbackTimeZone,
      audioPath: _optionalText(map['audioPath']),
    );
  }

  static String? _optionalText(Object? value) {
    final text = value?.toString().trim();
    return text == null || text.isEmpty ? null : text;
  }
}

class MedicineNotificationSlot {
  const MedicineNotificationSlot({
    required this.notificationId,
    required this.hour,
    required this.minute,
    this.weekDay,
  });

  final int notificationId;
  final int hour;
  final int minute;
  final int? weekDay;

  bool get isDaily => weekDay == null;

  Map<String, dynamic> toMap() => {
    'notificationId': notificationId,
    'hour': hour,
    'minute': minute,
    if (weekDay != null) 'weekDay': weekDay,
  };

  factory MedicineNotificationSlot.fromMap(Map<String, dynamic> map) {
    return MedicineNotificationSlot(
      notificationId: (map['notificationId'] as num).toInt(),
      hour: (map['hour'] as num).toInt(),
      minute: (map['minute'] as num).toInt(),
      weekDay: (map['weekDay'] as num?)?.toInt(),
    );
  }
}

int stableNotificationId(String medicineId, TimeOfDay time, [int? weekDay]) {
  final key =
      '$medicineId|${weekDay == null ? 'daily' : 'weekly:$weekDay'}|'
      '${time.hour}:${time.minute}';
  var hash = 0x811c9dc5;
  for (final byte in key.codeUnits) {
    hash ^= byte;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  final id = hash & 0x7fffffff;
  return id == 0 ? 1 : id;
}
