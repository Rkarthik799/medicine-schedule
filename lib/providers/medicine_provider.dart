import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:medicine_schedule/models/medicine.dart';
import 'package:medicine_schedule/services/alarm_preferences.dart';
import 'package:medicine_schedule/services/alarm_service.dart';
import 'package:medicine_schedule/services/notification_service.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MedicineProvider extends ChangeNotifier {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final AlarmPreferences _alarmPreferences = AlarmPreferences.instance;
  final AlarmService _alarmService = AlarmService.instance;
  final NotificationService _notificationService = NotificationService.instance;

  List<Medicine> _medicines = [];
  StreamSubscription<User?>? _authSubscription;
  String _storageOwner = 'guest';
  String? _lastError;

  List<Medicine> get medicines => List.unmodifiable(_medicines);
  String? get lastError => _lastError;

  User? get currentUser => _auth.currentUser;

  Future<void> init() async {
    _storageOwner = currentUser?.uid ?? 'guest';
    await _loadFromLocal(_storageOwner);
    await _rescheduleAll();
    if (currentUser != null) {
      await _syncWithFirebase(currentUser!);
      await _rescheduleAll();
    }
    _authSubscription = _auth.authStateChanges().listen(_handleAuthChange);
  }

  Future<void> _handleAuthChange(User? user) async {
    if (user == null) return;
    if (_storageOwner != user.uid) {
      final guestMedicines = _storageOwner == 'guest'
          ? List<Medicine>.from(_medicines)
          : <Medicine>[];
      for (final medicine in _medicines) {
        await _cancelMedicineReminders(medicine);
      }
      _storageOwner = user.uid;
      await _loadFromLocal(user.uid);
      final byId = {for (final medicine in _medicines) medicine.id: medicine};
      for (final medicine in guestMedicines) {
        byId[medicine.id] = medicine;
      }
      _medicines = byId.values.toList();
      await _saveToLocal();
    }
    await _syncWithFirebase(user);
    await _rescheduleAll();
    notifyListeners();
  }

  Future<void> _syncWithFirebase(User user) async {
    try {
      final snapshot = await _firestore
          .collection('users')
          .doc(user.uid)
          .collection('medicines')
          .get();
      final timeZone = await _notificationService.currentTimeZone();
      final merged = {for (final medicine in _medicines) medicine.id: medicine};
      for (final doc in snapshot.docs) {
        merged.putIfAbsent(
          doc.id,
          () => Medicine.fromMap(
            doc.data(),
            documentId: doc.id,
            fallbackTimeZone: timeZone,
          ),
        );
      }
      _medicines = merged.values.toList();
      await _saveToLocal();
      for (final medicine in _medicines) {
        await _medicineRef(
          user.uid,
          medicine.id,
        ).set(medicine.toFirestoreMap(), SetOptions(merge: true));
      }
      _lastError = null;
      notifyListeners();
    } catch (error) {
      _lastError = 'Cloud sync failed. Local reminders remain active.';
      debugPrint('Medicine sync failed: $error');
      notifyListeners();
    }
  }

  Future<void> _loadFromLocal(String owner) async {
    final prefs = await SharedPreferences.getInstance();
    var jsonList = prefs.getStringList(_storageKey(owner)) ?? const <String>[];
    if (jsonList.isEmpty && !prefs.containsKey(_storageKey(owner))) {
      jsonList = prefs.getStringList('medicines') ?? const <String>[];
    }
    final timeZone = await _notificationService.currentTimeZone();
    _medicines = jsonList
        .map(
          (value) => Medicine.fromMap(
            Map<String, dynamic>.from(jsonDecode(value) as Map),
            fallbackTimeZone: timeZone,
          ),
        )
        .where((medicine) => medicine.id.isNotEmpty)
        .toList();
    notifyListeners();
  }

  Future<void> _saveToLocal() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _storageKey(_storageOwner),
      _medicines.map((medicine) => jsonEncode(medicine.toLocalMap())).toList(),
    );
  }

  Future<void> addMedicine(Map<String, dynamic> editorValue) async {
    final user = currentUser;
    final id = user == null
        ? '${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(1 << 31)}'
        : _firestore
              .collection('users')
              .doc(user.uid)
              .collection('medicines')
              .doc()
              .id;
    final medicine = await _fromEditor(editorValue, id);
    _medicines.add(medicine);
    await _saveToLocal();
    await _scheduleMedicineReminders(medicine);
    notifyListeners();
    if (user != null) {
      await _writeToFirebase(user.uid, medicine);
    }
  }

  Future<void> updateMedicine(
    int index,
    Map<String, dynamic> editorValue,
  ) async {
    final existing = _medicines[index];
    final medicine = await _fromEditor(
      editorValue,
      existing.id,
      existingAudioPath: existing.audioPath,
    );
    await _cancelMedicineReminders(existing);
    _medicines[index] = medicine;
    await _saveToLocal();
    await _scheduleMedicineReminders(medicine);
    await _deleteAudioIfReplaced(existing.audioPath, medicine.audioPath);
    notifyListeners();
    final user = currentUser;
    if (user != null) {
      await _writeToFirebase(user.uid, medicine);
    }
  }

  Future<void> deleteMedicine(int index) async {
    final medicine = _medicines[index];
    await _cancelMedicineReminders(medicine);
    _medicines.removeAt(index);
    await _saveToLocal();
    await _deleteManagedAudio(medicine.audioPath);
    notifyListeners();
    final user = currentUser;
    if (user != null) {
      try {
        await _medicineRef(user.uid, medicine.id).delete();
        _lastError = null;
      } catch (error) {
        _lastError = 'Medicine deleted locally, but cloud sync is pending.';
        debugPrint('Medicine delete sync failed: $error');
        notifyListeners();
      }
    }
  }

  Future<Medicine> _fromEditor(
    Map<String, dynamic> value,
    String id, {
    String? existingAudioPath,
  }) async {
    final audioPath = await _adoptEditorAudio(
      value['audioPath'],
      id,
      existingAudioPath: existingAudioPath,
    );
    return Medicine(
      id: id,
      name: value['name'] as String,
      dosage: value['dosage'] as String? ?? '',
      times: List<TimeOfDay>.from(value['times'] as List),
      isDaily: value['isDaily'] as bool? ?? true,
      weekDays: List<int>.from(value['weekDays'] as List? ?? const []),
      timeZone: await _notificationService.currentTimeZone(),
      audioPath: audioPath,
    );
  }

  Future<String?> _adoptEditorAudio(
    Object? value,
    String medicineId, {
    String? existingAudioPath,
  }) async {
    final sourcePath = value?.toString().trim();
    if (sourcePath == null || sourcePath.isEmpty) return null;
    if (sourcePath == existingAudioPath) return existingAudioPath;

    final source = File(sourcePath);
    if (!await source.exists()) {
      throw const FileSystemException('The medicine recording is missing.');
    }
    final directory = await getApplicationDocumentsDirectory();
    final safeId = medicineId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final target = File(
      '${directory.path}${Platform.pathSeparator}'
      'medicine_audio_${safeId}_${DateTime.now().microsecondsSinceEpoch}.m4a',
    );
    await source.copy(target.path);
    await _deleteIfTemporary(source);
    return target.path;
  }

  Future<void> _deleteIfTemporary(File file) async {
    final temporaryDirectory = await getTemporaryDirectory();
    if (_isInsideDirectory(file, temporaryDirectory) && await file.exists()) {
      await file.delete();
    }
  }

  Future<void> _deleteAudioIfReplaced(
    String? previousPath,
    String? currentPath,
  ) async {
    if (previousPath == null || previousPath == currentPath) return;
    await _deleteManagedAudio(previousPath);
  }

  Future<void> _deleteManagedAudio(String? path) async {
    if (path == null) return;
    final file = File(path);
    final documentsDirectory = await getApplicationDocumentsDirectory();
    if (_isInsideDirectory(file, documentsDirectory) && await file.exists()) {
      await file.delete();
    }
  }

  bool _isInsideDirectory(File file, Directory directory) {
    final separator = Platform.pathSeparator;
    final root = directory.absolute.path.toLowerCase();
    final target = file.absolute.path.toLowerCase();
    return target.startsWith('$root$separator');
  }

  Future<void> _writeToFirebase(String uid, Medicine medicine) async {
    try {
      await _medicineRef(
        uid,
        medicine.id,
      ).set(medicine.toFirestoreMap(), SetOptions(merge: true));
      _lastError = null;
    } catch (error) {
      _lastError = 'Saved locally. Cloud sync will retry when available.';
      debugPrint('Medicine write sync failed: $error');
      notifyListeners();
    }
  }

  Future<void> rescheduleAllForPreferences() async {
    await _alarmService.updateSettings(_alarmPreferences);
    await _alarmService.cancelAll();
    await _notificationService.cancelAllNotifications();
    await _rescheduleAll();
  }

  Future<void> _rescheduleAll() async {
    for (final medicine in _medicines) {
      await _scheduleMedicineReminders(medicine);
    }
  }

  Future<void> _scheduleMedicineReminders(Medicine medicine) async {
    if (_alarmPreferences.alarmMode == AlarmMode.alarm &&
        _alarmService.isSupported) {
      await _notificationService.cancelMedicine(medicine);
      await _alarmService.scheduleMedicine(medicine);
      return;
    }
    await _alarmService.cancelMedicine(medicine);
    await _notificationService.scheduleMedicine(medicine);
  }

  Future<void> _cancelMedicineReminders(Medicine medicine) async {
    await _alarmService.cancelMedicine(medicine);
    await _notificationService.cancelMedicine(medicine);
  }

  DocumentReference<Map<String, dynamic>> _medicineRef(
    String uid,
    String medicineId,
  ) {
    return _firestore
        .collection('users')
        .doc(uid)
        .collection('medicines')
        .doc(medicineId);
  }

  String _storageKey(String owner) => 'medicines_$owner';

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }
}
