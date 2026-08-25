import 'package:flutter_test/flutter_test.dart';
import 'package:medicine_schedule/models/medicine.dart';
import 'package:medicine_schedule/services/notification_service.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

void main() {
  setUpAll(() {
    tz_data.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('America/New_York'));
  });

  test('daily recurrence advances to tomorrow after the due time', () {
    const slot = MedicineNotificationSlot(
      notificationId: 1,
      hour: 9,
      minute: 0,
    );
    final after = tz.TZDateTime(tz.local, 2026, 8, 6, 9, 1);

    final result = NotificationService.instance.nextOccurrence(
      slot,
      after: after,
    );

    expect(result, tz.TZDateTime(tz.local, 2026, 8, 7, 9));
  });

  test('weekly recurrence selects the next configured weekday', () {
    const slot = MedicineNotificationSlot(
      notificationId: 2,
      hour: 8,
      minute: 30,
      weekDay: DateTime.monday,
    );
    final after = tz.TZDateTime(tz.local, 2026, 8, 6, 12);

    final result = NotificationService.instance.nextOccurrence(
      slot,
      after: after,
    );

    expect(result.weekday, DateTime.monday);
    expect(result.hour, 8);
    expect(result.minute, 30);
    expect(result.isAfter(after), isTrue);
  });

  test('DST transition preserves the requested wall-clock time', () {
    const slot = MedicineNotificationSlot(
      notificationId: 3,
      hour: 9,
      minute: 0,
    );
    final beforeSpringForward = tz.TZDateTime(
      tz.local,
      2026,
      DateTime.march,
      7,
      10,
    );

    final result = NotificationService.instance.nextOccurrence(
      slot,
      after: beforeSpringForward,
    );

    expect(result.month, DateTime.march);
    expect(result.day, 8);
    expect(result.hour, 9);
  });
}
