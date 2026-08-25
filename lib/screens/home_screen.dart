import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:medicine_schedule/models/medicine.dart';
import 'package:medicine_schedule/providers/medicine_provider.dart';
import 'package:medicine_schedule/screens/add_medicine.dart';
import 'package:medicine_schedule/screens/settings.dart';
import 'package:medicine_schedule/services/alarm_preferences.dart';
import 'package:medicine_schedule/services/alarm_service.dart';
import 'package:medicine_schedule/services/notification_service.dart';
import 'package:medicine_schedule/themes/app_theme.dart';
import 'package:medicine_schedule/widgets/app_logo.dart';
import 'package:provider/provider.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  void initState() {
    super.initState();
    _requestPermissions();
  }

  Future<void> _requestPermissions() async {
    final allowed = await NotificationService.instance.requestPermissions();
    if (AlarmPreferences.instance.alarmMode == AlarmMode.alarm) {
      if (!await AlarmService.instance.canScheduleExactAlarms()) {
        await AlarmService.instance.requestExactAlarmPermission();
      }
      if (!await AlarmService.instance.canUseFullScreenIntent()) {
        await AlarmService.instance.requestFullScreenIntentPermission();
      }
    }
    if (!allowed && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Allow notifications so your reminders arrive on time.',
          ),
        ),
      );
    }
  }

  String _formatTimes(List<TimeOfDay> times) =>
      times.map((time) => time.format(context)).join('  •  ');

  String _scheduleLabel(Medicine medicine) {
    if (medicine.isDaily) return 'Every day';
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final selected = medicine.weekDays
        .where((day) => day >= 1 && day <= 7)
        .map((day) => days[day - 1]);
    return selected.join(', ');
  }

  _NextDose? _nextDose(List<Medicine> medicines) {
    final now = DateTime.now();
    _NextDose? closest;
    for (final medicine in medicines) {
      for (var offset = 0; offset <= 7; offset++) {
        final date = now.add(Duration(days: offset));
        if (!medicine.isDaily && !medicine.weekDays.contains(date.weekday)) {
          continue;
        }
        for (final time in medicine.times) {
          final candidate = DateTime(
            date.year,
            date.month,
            date.day,
            time.hour,
            time.minute,
          );
          if (candidate.isBefore(now)) continue;
          if (closest == null || candidate.isBefore(closest.at)) {
            closest = _NextDose(medicine: medicine, at: candidate);
          }
        }
        if (closest?.medicine == medicine) break;
      }
    }
    return closest;
  }

  Future<void> _navigateToAddMedicine({
    Medicine? existingMedicine,
    int? indexToUpdate,
  }) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            AddMedicineScreen(medicine: existingMedicine?.toEditorMap()),
      ),
    );

    if (result is Map<String, dynamic>) {
      if (!mounted) return;
      final provider = context.read<MedicineProvider>();
      if (indexToUpdate != null) {
        await provider.updateMedicine(indexToUpdate, result);
      } else {
        await provider.addMedicine(result);
      }
      _showSyncMessage(provider);
    }
  }

  Future<void> _confirmDelete(Medicine medicine, int index) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.delete_outline_rounded, color: AppColors.coral),
        title: Text('Remove ${medicine.name}?'),
        content: const Text(
          'This will also cancel every reminder scheduled for this medicine.',
          textAlign: TextAlign.center,
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.coral),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final provider = context.read<MedicineProvider>();
    await provider.deleteMedicine(index);
    _showSyncMessage(provider);
  }

  void _showSyncMessage(MedicineProvider provider) {
    final error = provider.lastError;
    if (error != null && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  void _openSettings() {
    final provider = context.read<MedicineProvider>();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          onAlarmSettingsChanged: provider.rescheduleAllForPreferences,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final medicines = context.watch<MedicineProvider>().medicines;
    final nextDose = _nextDose(medicines);
    final today = DateFormat('EEEE, d MMMM').format(DateTime.now());

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        title: const Row(
          children: [AppLogo(size: 40), SizedBox(width: 12), Text('MediCue')],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: IconButton.filledTonal(
              icon: const Icon(Icons.tune_rounded),
              tooltip: 'Settings',
              onPressed: _openSettings,
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: medicines.isEmpty
            ? _EmptyHome(onAdd: () => _navigateToAddMedicine())
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 116),
                children: [
                  Text(today.toUpperCase(), style: _eyebrowStyle),
                  const SizedBox(height: 7),
                  Text(
                    'Your day, at a glance',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 22),
                  _NextDoseCard(nextDose: nextDose),
                  const SizedBox(height: 28),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Your medicines',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.mint,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '${medicines.length} active',
                          style: const TextStyle(
                            color: AppColors.tealDark,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  ...List.generate(medicines.length, (index) {
                    final medicine = medicines[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _MedicineCard(
                        medicine: medicine,
                        timeLabel: _formatTimes(medicine.times),
                        scheduleLabel: _scheduleLabel(medicine),
                        onTap: () => _navigateToAddMedicine(
                          existingMedicine: medicine,
                          indexToUpdate: index,
                        ),
                        onDelete: () => _confirmDelete(medicine, index),
                      ),
                    );
                  }),
                ],
              ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _navigateToAddMedicine(),
        backgroundColor: AppColors.ink,
        foregroundColor: Colors.white,
        elevation: 3,
        icon: const Icon(Icons.add_rounded),
        label: const Text(
          'Add medicine',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

const _eyebrowStyle = TextStyle(
  color: AppColors.teal,
  fontSize: 11,
  fontWeight: FontWeight.w800,
  letterSpacing: 1.5,
);

class _NextDose {
  const _NextDose({required this.medicine, required this.at});

  final Medicine medicine;
  final DateTime at;
}

class _NextDoseCard extends StatelessWidget {
  const _NextDoseCard({required this.nextDose});

  final _NextDose? nextDose;

  @override
  Widget build(BuildContext context) {
    final at = nextDose?.at;
    final isToday =
        at != null &&
        at.year == DateTime.now().year &&
        at.month == DateTime.now().month &&
        at.day == DateTime.now().day;
    final dateLabel = at == null
        ? 'No upcoming reminder'
        : isToday
        ? 'TODAY  •  ${DateFormat.jm().format(at)}'
        : '${DateFormat('EEE').format(at).toUpperCase()}  •  ${DateFormat.jm().format(at)}';

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: AppColors.ink.withValues(alpha: .14),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .1),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.notifications_active_outlined,
              color: AppColors.coral,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dateLabel,
                  style: const TextStyle(
                    color: AppColors.coral,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  nextDose?.medicine.name ?? 'You are all caught up',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (nextDose != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    nextDose!.medicine.dosage,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: .68),
                      fontSize: 14,
                    ),
                  ),
                  if (nextDose!.medicine.audioPath != null) ...[
                    const SizedBox(height: 9),
                    const Row(
                      children: [
                        Icon(
                          Icons.mic_rounded,
                          size: 16,
                          color: AppColors.coral,
                        ),
                        SizedBox(width: 6),
                        Text(
                          'Personal voice reminder',
                          style: TextStyle(
                            color: AppColors.coral,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MedicineCard extends StatelessWidget {
  const _MedicineCard({
    required this.medicine,
    required this.timeLabel,
    required this.scheduleLabel,
    required this.onTap,
    required this.onDelete,
  });

  final Medicine medicine;
  final String timeLabel;
  final String scheduleLabel;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => Card(
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 8, 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.mint,
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Icon(
                Icons.medication_liquid_rounded,
                color: AppColors.teal,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    medicine.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 3),
                  Text('${medicine.dosage}  •  $scheduleLabel'),
                  const SizedBox(height: 11),
                  Row(
                    children: [
                      const Icon(
                        Icons.schedule_rounded,
                        size: 17,
                        color: AppColors.teal,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          timeLabel,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.ink,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (medicine.audioPath != null) ...[
                    const SizedBox(height: 9),
                    const Row(
                      children: [
                        Icon(
                          Icons.mic_rounded,
                          size: 16,
                          color: AppColors.coral,
                        ),
                        SizedBox(width: 6),
                        Text(
                          'Personal voice reminder',
                          style: TextStyle(
                            color: AppColors.coral,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Medicine options',
              icon: const Icon(Icons.more_horiz_rounded),
              onSelected: (value) {
                if (value == 'edit') onTap();
                if (value == 'delete') onDelete();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'edit',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.edit_outlined),
                    title: Text('Edit'),
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.delete_outline, color: AppColors.coral),
                    title: Text('Remove'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _EmptyHome extends StatelessWidget {
  const _EmptyHome({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(32, 24, 32, 120),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 120,
            height: 120,
            decoration: const BoxDecoration(
              color: AppColors.mint,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.calendar_month_rounded,
              size: 55,
              color: AppColors.teal,
            ),
          ),
          const SizedBox(height: 28),
          Text(
            'A calmer way to\nremember every dose',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 12),
          const Text(
            'Add your first medicine and we’ll keep your schedule close at hand.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 26),
          FilledButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add first medicine'),
          ),
        ],
      ),
    ),
  );
}
