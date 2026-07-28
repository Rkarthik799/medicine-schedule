import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:medicine_schedule/services/notification_service.dart';

class MedicineProvider extends ChangeNotifier {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final NotificationService _notificationService = NotificationService();

  List<Map<String, dynamic>> _medicines = [];

  List<Map<String, dynamic>> get medicines => List.unmodifiable(_medicines);

  User? get currentUser => FirebaseAuth.instance.currentUser;

  Future<void> init() async {
    if (currentUser != null) {
      await _loadFromFirebase();
    } else {
      await _loadFromLocal();
    }
  }

  Future<void> _loadFromFirebase() async {
    try {
      final snapshot = await _firestore
          .collection('users')
          .doc(currentUser!.uid)
          .collection('medicines')
          .get();

      final loaded = snapshot.docs.map((doc) {
        final data = doc.data();
        final times = (data['times'] as List)
            .map((t) => TimeOfDay(hour: t['hour'], minute: t['minute']))
            .toList();
        return {
          'id': doc.id,
          'name': data['name'],
          'dosage': data['dosage'] ?? '',
          'times': times,
          'isDaily': data['isDaily'] ?? true,
          'weekDays': List<int>.from(data['weekDays'] ?? []),
          'jobBaseId': data['jobBaseId'],
        };
      }).toList();

      _medicines = loaded;
      await _saveToLocal();
      notifyListeners();
    } catch (e) {
      // ignore
    }
  }

  Future<void> _loadFromLocal() async {
    final prefs = await SharedPreferences.getInstance();
    final jsonList = prefs.getStringList('medicines') ?? [];

    final loaded = jsonList.map((jsonStr) {
      final medMap = jsonDecode(jsonStr);
      final times = (medMap['times'] as List)
          .map((t) => TimeOfDay(hour: t['hour'], minute: t['minute']))
          .toList();
      return {
        'id': medMap['id'],
        'name': medMap['name'],
        'dosage': medMap['dosage'] ?? '',
        'times': times,
        'isDaily': medMap['isDaily'] ?? true,
        'weekDays': (medMap['weekDays'] as List<dynamic>?)?.cast<int>() ?? [],
        'jobBaseId': medMap['jobBaseId'],
      };
    }).toList();

    _medicines = loaded.toList();
    notifyListeners();
  }

  Future<void> _saveToLocal() async {
    final prefs = await SharedPreferences.getInstance();
    final jsonList = _medicines.map((med) {
      return jsonEncode({
        'id': med['id'],
        'name': med['name'],
        'dosage': med['dosage'],
        'times': med['times']
            .map((t) => {'hour': t.hour, 'minute': t.minute})
            .toList(),
        'isDaily': med['isDaily'],
        'weekDays': med['weekDays'],
        'jobBaseId': med['jobBaseId'],
      });
    }).toList();
    await prefs.setStringList('medicines', jsonList);
  }

  Future<void> addMedicine(Map<String, dynamic> med) async {
    if (currentUser != null) {
      try {
        // generate a jobBaseId so Cloud Functions can create deterministic job ids
        final jobBaseId =
            '${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(1 << 31)}';

        final medicineData = {
          'name': med['name'],
          'dosage': med['dosage'],
          'times': med['times']
              .map((t) => {'hour': (t as TimeOfDay).hour, 'minute': t.minute})
              .toList(),
          'isDaily': med['isDaily'],
          'weekDays': med['weekDays'],
          'jobBaseId': jobBaseId,
        };
        final docRef = await _firestore
            .collection('users')
            .doc(currentUser!.uid)
            .collection('medicines')
            .add(medicineData);
        med['id'] = docRef.id;
        med['jobBaseId'] = jobBaseId;
      } catch (e) {
        // ignore firebase error but still keep local
      }
    }

    _medicines.add(med);
    await _saveToLocal();
    await _scheduleForMedicine(med);
    notifyListeners();
  }

  Future<void> updateMedicine(int index, Map<String, dynamic> med) async {
    final existing = _medicines[index];
    final docId = existing['id'];
    if (currentUser != null && docId != null) {
      try {
        // preserve jobBaseId if present
        final jobBaseId = existing['jobBaseId'] ?? med['jobBaseId'];

        final medicineData = {
          'name': med['name'],
          'dosage': med['dosage'],
          'times': med['times']
              .map((t) => {'hour': (t as TimeOfDay).hour, 'minute': t.minute})
              .toList(),
          'isDaily': med['isDaily'],
          'weekDays': med['weekDays'],
          'jobBaseId': jobBaseId,
        };
        await _firestore
            .collection('users')
            .doc(currentUser!.uid)
            .collection('medicines')
            .doc(docId)
            .update(medicineData);
        med['id'] = docId;
        med['jobBaseId'] = jobBaseId;
      } catch (e) {
        // ignore
      }
    }
    await _cancelScheduledNotificationsForMedicine(existing);
    _medicines[index] = med;
    await _saveToLocal();
    await _scheduleForMedicine(med);
    notifyListeners();
  }

  Future<void> deleteMedicine(int index) async {
    final med = _medicines[index];
    final id = med['id'];
    if (currentUser != null && id != null) {
      try {
        await _firestore
            .collection('users')
            .doc(currentUser!.uid)
            .collection('medicines')
            .doc(id)
            .delete();
      } catch (e) {
        // ignore
      }
    }
    await _cancelScheduledNotificationsForMedicine(med);
    _medicines.removeAt(index);
    await _saveToLocal();
    notifyListeners();
  }

  Future<void> _scheduleForMedicine(Map<String, dynamic> med) async {
    final name = med['name'];
    final dosage = med['dosage'];
    final times = med['times'] as List<TimeOfDay>;

    final now = DateTime.now();

    final sortedTimes = List<TimeOfDay>.from(times)
      ..sort((a, b) {
        if (a.hour == b.hour) return a.minute.compareTo(b.minute);
        return a.hour.compareTo(b.hour);
      });

    for (final t in sortedTimes) {
      var scheduledDate = DateTime(
        now.year,
        now.month,
        now.day,
        t.hour,
        t.minute,
      );
      if (scheduledDate.isBefore(now)) {
        scheduledDate = scheduledDate.add(const Duration(days: 1));
      }

      final formatted =
          '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

      // compute deterministic notification id if jobBaseId exists
      int idToUse;
      if (med.containsKey('jobBaseId') && med['jobBaseId'] != null) {
        idToUse = _computeNotificationId(
          med['jobBaseId'] as String,
          scheduledDate,
        );
      } else {
        idToUse = DateTime.now().millisecondsSinceEpoch & 0x7FFFFFFF;
      }
      await _notificationService.clearDeliveredFlag(idToUse);
      await _notificationService.scheduleExactAlarm(
        id: idToUse,
        title: 'Time to take your medicine 💊',
        body: 'Medicine: $name Dosage: $dosage at $formatted',
        scheduledDate: scheduledDate,
      );
    }
  }

  int _computeNotificationId(String baseId, DateTime scheduled) {
    var base = 0;
    for (var i = 0; i < baseId.length; i++) {
      base = (base * 31 + baseId.codeUnitAt(i)) & 0x7fffffff;
    }
    final millis = scheduled.millisecondsSinceEpoch & 0xffffffff;
    return (base ^ millis) & 0x7fffffff;
  }

  Future<void> _cancelScheduledNotificationsForMedicine(
    Map<String, dynamic> med,
  ) async {
    final times = med['times'] as List<TimeOfDay>;
    final now = DateTime.now();

    for (final t in times) {
      var scheduledDate = DateTime(
        now.year,
        now.month,
        now.day,
        t.hour,
        t.minute,
      );

      if (scheduledDate.isBefore(now)) {
        scheduledDate = scheduledDate.add(const Duration(days: 1));
      }

      if (med['jobBaseId'] != null) {
        final id = _computeNotificationId(
          med['jobBaseId'] as String,
          scheduledDate,
        );

        await _notificationService.cancelScheduledAlarm(id);
        await _notificationService.cancelNotification(id);
        await _notificationService.clearDeliveredFlag(id);

        print("🗑️ Cancelled alarm: $id");
      }
    }
  }
}
