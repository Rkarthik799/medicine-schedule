import 'package:flutter/material.dart';

class AddMedicineScreen extends StatefulWidget {
  final Map<String, dynamic>? medicine; // Existing medicine for editing

  const AddMedicineScreen({super.key, this.medicine});

  @override
  State<AddMedicineScreen> createState() => _AddMedicineScreenState();
}

class _AddMedicineScreenState extends State<AddMedicineScreen> {
  late TextEditingController _nameController;
  late TextEditingController _dosageController;
  List<TimeOfDay> _selectedTimes = [];
  bool _isDaily = true;
  late Set<int> _selectedWeekDays = {};

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.medicine?['name'] ?? '',
    );
    _dosageController = TextEditingController(
      text: widget.medicine?['dosage'] ?? '',
    );
    if (widget.medicine != null) {
      _selectedTimes = (widget.medicine!['times'] as List)
          .map((t) => t as TimeOfDay)
          .toList();
      _isDaily = widget.medicine!['isDaily'] ?? true;
      _selectedWeekDays = Set<int>.from(widget.medicine!['weekDays'] ?? []);
    } else {
      _selectedTimes = [];
      _isDaily = true;
      _selectedWeekDays.clear();
    }
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.now(),
    );
    if (picked != null &&
        !_selectedTimes.any(
          (t) => t.hour == picked.hour && t.minute == picked.minute,
        )) {
      setState(() {
        _selectedTimes.add(picked);
      });
    }
  }

  void _removeTime(TimeOfDay time) {
    setState(() {
      _selectedTimes.remove(time);
    });
  }

  void _toggleDay(int weekday) {
    setState(() {
      if (_selectedWeekDays.contains(weekday)) {
        _selectedWeekDays.remove(weekday);
      } else {
        _selectedWeekDays.add(weekday);
      }
    });
  }

  bool _validateInputs() {
    if (_nameController.text.trim().isEmpty) return false;
    if (_dosageController.text.trim().isEmpty) return false;
    if (_selectedTimes.isEmpty) return false;
    if (!_isDaily && _selectedWeekDays.isEmpty) return false;
    return true;
  }

  void _onSchedule() {
    if (!_validateInputs()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please fill all fields, add at least one time, and select days if weekly',
          ),
        ),
      );
      return;
    }
    Navigator.pop(context, {
      'name': _nameController.text.trim(),
      'dosage': _dosageController.text.trim(),
      'times': _selectedTimes,
      'isDaily': _isDaily,
      'weekDays': _selectedWeekDays.toList(),
    });
  }

  Widget _buildDayChips() {
    const weekDaysShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return Wrap(
      spacing: 10,
      children: List.generate(7, (index) {
        final dayNum = index + 1;
        final isSelected = _selectedWeekDays.contains(dayNum);
        return ChoiceChip(
          label: Text(weekDaysShort[index]),
          selected: isSelected,
          selectedColor: Colors.teal[700],
          onSelected: (_) => _toggleDay(dayNum),
        );
      }),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _dosageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Add Medicine'),
        centerTitle: true,
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF0F2027), Color(0xFF203A43), Color(0xFF2C5364)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Medicine Name
            TextField(
              controller: _nameController,
              decoration: InputDecoration(
                labelText: 'Medicine Name',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                prefixIcon: const Icon(Icons.medication),
              ),
            ),
            const SizedBox(height: 16),

            // Dosage
            TextField(
              controller: _dosageController,
              decoration: InputDecoration(
                labelText: 'Dosage',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                prefixIcon: const Icon(Icons.local_hospital),
                filled: true,
                fillColor: Colors.teal.shade50,
              ),
            ),
            const SizedBox(height: 16),

            // Time Chips
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: _selectedTimes
                  .map(
                    (t) => Chip(
                      label: Text(t.format(context)),
                      deleteIcon: const Icon(Icons.close),
                      onDeleted: () => _removeTime(t),
                      backgroundColor: Colors.tealAccent.shade100,
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 10),

            ElevatedButton.icon(
              onPressed: _pickTime,
              icon: const Icon(Icons.access_time_outlined),
              label: const Text('Add Time'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2196F3),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 20),

            // Recurrence toggle
            Row(
              children: [
                Expanded(
                  child: ChoiceChip(
                    label: const Text('Daily'),
                    selected: _isDaily,
                    selectedColor: Colors.teal[700],
                    onSelected: (val) {
                      if (val) {
                        setState(() => _isDaily = true);
                      }
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ChoiceChip(
                    label: const Text('Weekly'),
                    selected: !_isDaily,
                    selectedColor: Colors.teal[700],
                    onSelected: (val) {
                      if (val) {
                        setState(() => _isDaily = false);
                      }
                    },
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            // Only show weekdays if weekly
            if (!_isDaily)
              Padding(
                padding: const EdgeInsets.only(top: 8.0),
                child: _buildDayChips(),
              ),

            const Spacer(),

            ElevatedButton.icon(
              onPressed: _onSchedule,
              icon: const Icon(Icons.alarm_add),
              label: const Text('Schedule'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00796B),
                padding: const EdgeInsets.symmetric(vertical: 16),
                textStyle: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
