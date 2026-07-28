import 'package:flutter/material.dart';

class Medicine {
  final String id;
  final String name;
  final String dosage;
  final List<TimeOfDay> times;
  final bool isDaily;
  final List<int> weekDays;

  Medicine({
    required this.id,
    required this.name,
    required this.dosage,
    required this.times,
    this.isDaily = true,
    this.weekDays = const [],
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'dosage': dosage,
    'times': times.map((t) => '${t.hour}:${t.minute}').toList(),
    'isDaily': isDaily,
    'weekDays': weekDays,
  };

  factory Medicine.fromMap(Map<String, dynamic> m) {
    final timesRaw = (m['times'] as List? ?? []).cast<String>();
    final times = timesRaw.map((s) {
      final parts = s.split(':');
      final hour = int.tryParse(parts[0]) ?? 0;
      final minute = int.tryParse(parts[1]) ?? 0;
      return TimeOfDay(hour: hour, minute: minute);
    }).toList();

    return Medicine(
      id: m['id'] ?? '',
      name: m['name'] ?? '',
      dosage: m['dosage'] ?? '',
      times: times,
      isDaily: m['isDaily'] ?? true,
      weekDays: (m['weekDays'] as List?)?.cast<int>() ?? [],
    );
  }
}
