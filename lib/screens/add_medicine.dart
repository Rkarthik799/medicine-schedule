import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:medicine_schedule/themes/app_theme.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

class AddMedicineScreen extends StatefulWidget {
  const AddMedicineScreen({super.key, this.medicine});

  final Map<String, dynamic>? medicine;

  @override
  State<AddMedicineScreen> createState() => _AddMedicineScreenState();
}

class _AddMedicineScreenState extends State<AddMedicineScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _dosageController;
  final AudioRecorder _recorder = AudioRecorder();
  final AudioPlayer _audioPlayer = AudioPlayer();
  StreamSubscription<PlayerState>? _playerStateSubscription;
  Timer? _recordingTimer;
  List<TimeOfDay> _selectedTimes = [];
  bool _isDaily = true;
  Set<int> _selectedWeekDays = {};
  String? _initialAudioPath;
  String? _audioPath;
  String? _recordingPath;
  bool _isRecording = false;
  bool _isStoppingRecording = false;
  bool _isPreviewing = false;
  bool _didSubmit = false;

  bool get _isEditing => widget.medicine != null;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.medicine?['name'] as String? ?? '',
    );
    _dosageController = TextEditingController(
      text: widget.medicine?['dosage'] as String? ?? '',
    );
    _nameController.addListener(_refreshMedicineName);
    _initialAudioPath = widget.medicine?['audioPath'] as String?;
    _audioPath = _initialAudioPath;
    _playerStateSubscription = _audioPlayer.onPlayerStateChanged.listen((
      state,
    ) {
      if (mounted) setState(() => _isPreviewing = state == PlayerState.playing);
    });
    if (_isEditing) {
      _selectedTimes = List<TimeOfDay>.from(
        widget.medicine!['times'] as List? ?? const [],
      );
      _isDaily = widget.medicine!['isDaily'] as bool? ?? true;
      _selectedWeekDays = Set<int>.from(
        widget.medicine!['weekDays'] as List? ?? const [],
      );
    }
  }

  void _refreshMedicineName() {
    if (mounted) setState(() {});
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _selectedTimes.isEmpty
          ? TimeOfDay.now()
          : _selectedTimes.last,
      helpText: 'SELECT REMINDER TIME',
    );
    if (picked == null) return;
    final alreadyAdded = _selectedTimes.any(
      (time) => time.hour == picked.hour && time.minute == picked.minute,
    );
    if (alreadyAdded) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('That reminder time is already added.')),
        );
      }
      return;
    }
    setState(() {
      _selectedTimes.add(picked);
      _selectedTimes.sort(
        (a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute),
      );
    });
  }

  void _toggleDay(int weekday) {
    setState(() {
      if (!_selectedWeekDays.add(weekday)) {
        _selectedWeekDays.remove(weekday);
      }
    });
  }

  Future<void> _startRecording() async {
    if (_isRecording || _isStoppingRecording) return;
    try {
      if (!await _recorder.hasPermission()) {
        _showValidationMessage(
          'Allow microphone access to record the medicine name.',
        );
        return;
      }
      await _audioPlayer.stop();
      final directory = await getTemporaryDirectory();
      final path =
          '${directory.path}${Platform.pathSeparator}'
          'medicine_voice_${DateTime.now().microsecondsSinceEpoch}.m4a';
      await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc),
        path: path,
      );
      if (!mounted) {
        await _recorder.stop();
        return;
      }
      setState(() {
        _recordingPath = path;
        _isRecording = true;
      });
      _recordingTimer = Timer(
        const Duration(seconds: 5),
        () => _stopRecording(autoStopped: true),
      );
    } catch (error) {
      _showValidationMessage('Could not start recording: $error');
    }
  }

  Future<void> _stopRecording({bool autoStopped = false}) async {
    if (!_isRecording || _isStoppingRecording) return;
    _recordingTimer?.cancel();
    setState(() => _isStoppingRecording = true);
    try {
      final recordedPath = await _recorder.stop() ?? _recordingPath;
      if (recordedPath == null || !await File(recordedPath).exists()) {
        throw const FileSystemException('The recording was not created.');
      }
      final previousPendingPath = _audioPath != _initialAudioPath
          ? _audioPath
          : null;
      if (!mounted) return;
      setState(() => _audioPath = recordedPath);
      await _deleteFile(previousPendingPath);
      if (autoStopped) {
        _showValidationMessage('Voice reminder saved after 5 seconds.');
      }
    } catch (error) {
      _showValidationMessage('Could not save recording: $error');
    } finally {
      if (mounted) {
        setState(() {
          _recordingPath = null;
          _isRecording = false;
          _isStoppingRecording = false;
        });
      }
    }
  }

  Future<void> _togglePreview() async {
    final path = _audioPath;
    if (path == null) return;
    try {
      if (_isPreviewing) {
        await _audioPlayer.stop();
      } else if (await File(path).exists()) {
        await _audioPlayer.play(DeviceFileSource(path));
      } else {
        _showValidationMessage('This recording is no longer available.');
      }
    } catch (error) {
      _showValidationMessage('Could not preview recording: $error');
    }
  }

  Future<void> _removeAudio() async {
    await _audioPlayer.stop();
    final pendingPath = _audioPath != _initialAudioPath ? _audioPath : null;
    if (mounted) setState(() => _audioPath = null);
    await _deleteFile(pendingPath);
  }

  Future<void> _deleteFile(String? path) async {
    if (path == null) return;
    final file = File(path);
    if (await file.exists()) await file.delete();
  }

  void _save() {
    if (_isRecording || _isStoppingRecording) {
      _showValidationMessage('Stop the recording before saving.');
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_selectedTimes.isEmpty) {
      _showValidationMessage('Add at least one reminder time.');
      return;
    }
    if (!_isDaily && _selectedWeekDays.isEmpty) {
      _showValidationMessage('Choose at least one day of the week.');
      return;
    }

    _didSubmit = true;
    Navigator.pop(context, {
      'name': _nameController.text.trim(),
      'dosage': _dosageController.text.trim(),
      'times': _selectedTimes,
      'isDaily': _isDaily,
      'weekDays': _selectedWeekDays.toList()..sort(),
      'audioPath': _audioPath,
    });
  }

  void _showValidationMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _recordingTimer?.cancel();
    _playerStateSubscription?.cancel();
    unawaited(_releaseAudioResources());
    _nameController.removeListener(_refreshMedicineName);
    _nameController.dispose();
    _dosageController.dispose();
    super.dispose();
  }

  Future<void> _releaseAudioResources() async {
    try {
      if (_isRecording) {
        final path = await _recorder.stop() ?? _recordingPath;
        if (!_didSubmit) await _deleteFile(path);
      }
      if (!_didSubmit && _audioPath != _initialAudioPath) {
        await _deleteFile(_audioPath);
      }
    } catch (_) {
      // The route is already closing; resource disposal still needs to finish.
    } finally {
      await _audioPlayer.dispose();
      await _recorder.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: Padding(
          padding: const EdgeInsets.only(left: 8),
          child: IconButton.filledTonal(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
        title: Text(_isEditing ? 'Edit medicine' : 'New medicine'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
          children: [
            Text(
              _isEditing
                  ? 'Keep the details up to date.'
                  : 'Let’s build a reminder that fits your routine.',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 26),
            const _SectionLabel(
              number: '01',
              title: 'Medicine details',
              subtitle: 'What are you taking?',
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _nameController,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Medicine name',
                hintText: 'e.g. Vitamin D',
                prefixIcon: Icon(Icons.medication_outlined),
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Enter a medicine name'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _dosageController,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Dosage',
                hintText: 'e.g. 1 tablet after food',
                prefixIcon: Icon(Icons.science_outlined),
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Enter the dosage instructions'
                  : null,
            ),
            const SizedBox(height: 30),
            const _SectionLabel(
              number: '02',
              title: 'Reminder times',
              subtitle: 'Add one or more times.',
            ),
            const SizedBox(height: 14),
            if (_selectedTimes.isEmpty)
              _EmptyTimes(onAdd: _pickTime)
            else ...[
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: _selectedTimes
                    .map(
                      (time) => InputChip(
                        avatar: const Icon(
                          Icons.schedule_rounded,
                          size: 18,
                          color: AppColors.teal,
                        ),
                        label: Text(time.format(context)),
                        deleteIcon: const Icon(Icons.close_rounded, size: 17),
                        onDeleted: () =>
                            setState(() => _selectedTimes.remove(time)),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _pickTime,
                icon: const Icon(Icons.add_alarm_rounded),
                label: const Text('Add another time'),
              ),
            ],
            const SizedBox(height: 30),
            const _SectionLabel(
              number: '03',
              title: 'Repeat schedule',
              subtitle: 'How often do you take it?',
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: AppColors.outline.withValues(alpha: .65),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _RepeatOption(
                      label: 'Every day',
                      selected: _isDaily,
                      onTap: () => setState(() => _isDaily = true),
                    ),
                  ),
                  Expanded(
                    child: _RepeatOption(
                      label: 'Selected days',
                      selected: !_isDaily,
                      onTap: () => setState(() => _isDaily = false),
                    ),
                  ),
                ],
              ),
            ),
            if (!_isDaily) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: List.generate(7, (index) {
                  const labels = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
                  final day = index + 1;
                  final selected = _selectedWeekDays.contains(day);
                  return Semantics(
                    label: const [
                      'Monday',
                      'Tuesday',
                      'Wednesday',
                      'Thursday',
                      'Friday',
                      'Saturday',
                      'Sunday',
                    ][index],
                    selected: selected,
                    child: ChoiceChip(
                      label: SizedBox(
                        width: 21,
                        child: Text(labels[index], textAlign: TextAlign.center),
                      ),
                      selected: selected,
                      onSelected: (_) => _toggleDay(day),
                    ),
                  );
                }),
              ),
            ],
            const SizedBox(height: 30),
            const _SectionLabel(
              number: '04',
              title: 'Voice reminder',
              subtitle: 'Record this medicine’s name.',
            ),
            const SizedBox(height: 14),
            _MedicineAudioCard(
              medicineName: _nameController.text.trim(),
              hasAudio: _audioPath != null,
              isRecording: _isRecording,
              isStopping: _isStoppingRecording,
              isPreviewing: _isPreviewing,
              onRecord: _startRecording,
              onStop: _stopRecording,
              onPreview: _togglePreview,
              onRemove: _removeAudio,
            ),
            const SizedBox(height: 34),
            FilledButton.icon(
              onPressed: _save,
              icon: Icon(_isEditing ? Icons.check_rounded : Icons.alarm_add),
              label: Text(_isEditing ? 'Save changes' : 'Create reminder'),
            ),
          ],
        ),
      ),
    );
  }
}

class _MedicineAudioCard extends StatelessWidget {
  const _MedicineAudioCard({
    required this.medicineName,
    required this.hasAudio,
    required this.isRecording,
    required this.isStopping,
    required this.isPreviewing,
    required this.onRecord,
    required this.onStop,
    required this.onPreview,
    required this.onRemove,
  });

  final String medicineName;
  final bool hasAudio;
  final bool isRecording;
  final bool isStopping;
  final bool isPreviewing;
  final VoidCallback onRecord;
  final VoidCallback onStop;
  final VoidCallback onPreview;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final label = medicineName.isEmpty ? 'this medicine' : medicineName;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: isRecording
                        ? AppColors.coral.withValues(alpha: .14)
                        : AppColors.mint,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(
                    isRecording ? Icons.graphic_eq_rounded : Icons.mic_rounded,
                    color: isRecording ? AppColors.coral : AppColors.teal,
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isRecording
                            ? 'Recording $label…'
                            : hasAudio
                            ? 'Voice reminder ready'
                            : 'Use the default alarm sound',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        isRecording
                            ? 'Stops automatically at 5 seconds'
                            : hasAudio
                            ? 'This recording plays only for $label.'
                            : 'Optional · available with full-screen alarms',
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: isStopping
                        ? null
                        : isRecording
                        ? onStop
                        : onRecord,
                    style: isRecording
                        ? FilledButton.styleFrom(
                            backgroundColor: AppColors.coral,
                          )
                        : null,
                    icon: Icon(
                      isRecording ? Icons.stop_rounded : Icons.mic_rounded,
                    ),
                    label: Text(
                      isRecording
                          ? 'Stop'
                          : hasAudio
                          ? 'Record again'
                          : 'Record name',
                    ),
                  ),
                ),
                if (hasAudio && !isRecording) ...[
                  const SizedBox(width: 9),
                  IconButton.outlined(
                    onPressed: onPreview,
                    tooltip: isPreviewing ? 'Stop preview' : 'Preview',
                    icon: Icon(
                      isPreviewing
                          ? Icons.stop_rounded
                          : Icons.play_arrow_rounded,
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton.outlined(
                    onPressed: onRemove,
                    tooltip: 'Remove recording',
                    style: IconButton.styleFrom(
                      foregroundColor: AppColors.coral,
                    ),
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({
    required this.number,
    required this.title,
    required this.subtitle,
  });

  final String number;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        width: 35,
        height: 35,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          color: AppColors.mint,
          shape: BoxShape.circle,
        ),
        child: Text(
          number,
          style: const TextStyle(
            color: AppColors.teal,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      const SizedBox(width: 12),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          Text(subtitle),
        ],
      ),
    ],
  );
}

class _EmptyTimes extends StatelessWidget {
  const _EmptyTimes({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onAdd,
    borderRadius: BorderRadius.circular(20),
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.outline),
      ),
      child: const Row(
        children: [
          Icon(Icons.add_alarm_rounded, color: AppColors.teal),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              'Tap to add a reminder time',
              style: TextStyle(
                color: AppColors.ink,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: AppColors.muted),
        ],
      ),
    ),
  );
}

class _RepeatOption extends StatelessWidget {
  const _RepeatOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(14),
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: const EdgeInsets.symmetric(vertical: 13),
      decoration: BoxDecoration(
        color: selected ? AppColors.surface : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        boxShadow: selected
            ? [
                BoxShadow(
                  color: AppColors.ink.withValues(alpha: .08),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ]
            : null,
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: selected ? AppColors.ink : AppColors.muted,
          fontWeight: FontWeight.w700,
          fontSize: 13,
        ),
      ),
    ),
  );
}
