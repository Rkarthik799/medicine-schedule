import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicine_schedule/models/medicine.dart';

void main() {
  group('Medicine scheduling model', () {
    test('stable notification IDs are deterministic and slot-specific', () {
      const time = TimeOfDay(hour: 9, minute: 30);

      expect(stableNotificationId('medicine-a', time), isPositive);
      expect(
        stableNotificationId('medicine-a', time),
        stableNotificationId('medicine-a', time),
      );
      expect(
        stableNotificationId('medicine-a', time),
        isNot(stableNotificationId('medicine-a', time, DateTime.monday)),
      );
    });

    test('weekly medicines create one slot per selected day and time', () {
      const medicine = Medicine(
        id: 'medicine-a',
        name: 'Tablet',
        dosage: '1',
        times: [TimeOfDay(hour: 9, minute: 0), TimeOfDay(hour: 21, minute: 0)],
        timeZone: 'Asia/Kolkata',
        isDaily: false,
        weekDays: [DateTime.monday, DateTime.friday],
      );

      expect(medicine.notificationSlots, hasLength(4));
      expect(
        medicine.notificationSlots.map((slot) => slot.notificationId).toSet(),
        hasLength(4),
      );
    });

    test('local and Firestore maps round-trip time and recurrence data', () {
      const medicine = Medicine(
        id: 'medicine-a',
        name: 'Tablet',
        dosage: '10 mg',
        times: [TimeOfDay(hour: 7, minute: 5)],
        timeZone: 'America/New_York',
        isDaily: false,
        weekDays: [DateTime.sunday],
      );

      final restored = Medicine.fromMap(medicine.toLocalMap());

      expect(restored.id, medicine.id);
      expect(restored.times.single.hour, 7);
      expect(restored.times.single.minute, 5);
      expect(restored.weekDays, [DateTime.sunday]);
      expect(restored.timeZone, 'America/New_York');
      expect(
        medicine.toFirestoreMap()['notificationSlots'],
        isA<List<dynamic>>(),
      );
    });

    test('medicine audio stays local and is returned to the editor', () {
      const medicine = Medicine(
        id: 'dolo-650',
        name: 'Dolo',
        dosage: '1 tablet',
        times: [TimeOfDay(hour: 8, minute: 0)],
        timeZone: 'Asia/Kolkata',
        audioPath: '/app/documents/dolo.m4a',
      );

      final restored = Medicine.fromMap(medicine.toLocalMap());

      expect(restored.audioPath, '/app/documents/dolo.m4a');
      expect(restored.toEditorMap()['audioPath'], restored.audioPath);
      expect(medicine.toFirestoreMap(), isNot(contains('audioPath')));
    });
  });
}
