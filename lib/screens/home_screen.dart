import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:medicine_schedule/providers/medicine_provider.dart';
import 'package:medicine_schedule/screens/add_medicine.dart';
import 'package:medicine_schedule/screens/settings.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    requestPermissions();
    _tabController = TabController(length: 2, vsync: this);
  }

  Future<void> requestPermissions() async {
    final flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();
    final androidPlugin = flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await androidPlugin?.requestNotificationsPermission();

    if (await Permission.scheduleExactAlarm.isDenied) {
      await Permission.scheduleExactAlarm.request();
    }
    await Permission.notification.request();
  }

  // Medicine state is handled by MedicineProvider

  String _formatTimes(List<TimeOfDay> times) {
    return times.map((t) => t.format(context)).join(', ');
  }

  Future<void> _navigateToAddMedicine({
    Map<String, dynamic>? existingMedicine,
    int? indexToUpdate,
  }) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AddMedicineScreen(medicine: existingMedicine),
      ),
    );

    if (result != null && result is Map<String, dynamic>) {
      final provider = Provider.of<MedicineProvider>(context, listen: false);
      if (indexToUpdate != null) {
        await provider.updateMedicine(indexToUpdate, result);
      } else {
        await provider.addMedicine(result);
      }
    }
  }

  Future<void> _deleteMedicine(int index) async {
    final provider = Provider.of<MedicineProvider>(context, listen: false);
    await provider.deleteMedicine(index);
  }

  void _openSettings() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SettingsScreen()),
    );
  }

  Widget _buildHomeTab() {
    final provider = Provider.of<MedicineProvider>(context);
    final meds = provider.medicines;

    return Padding(
      padding: const EdgeInsets.all(20.0),
      child: meds.isEmpty
          ? const Center(
              child: Text(
                'No medicines scheduled yet!',
                style: TextStyle(fontSize: 16, color: Colors.grey),
              ),
            )
          : ListView.builder(
              itemCount: meds.length,
              itemBuilder: (context, index) {
                final med = meds[index];
                return Card(
                  margin: const EdgeInsets.symmetric(vertical: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: ListTile(
                    leading: const Icon(Icons.medication, color: Colors.teal),
                    title: Text(
                      med['name'],
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                      ),
                    ),
                    subtitle: Text(
                      'Dosage: ${med['dosage']}\nTimes: ${_formatTimes(med['times'])}',
                      style: const TextStyle(fontSize: 14),
                    ),
                    isThreeLine: true,
                    trailing: PopupMenuButton<String>(
                      onSelected: (value) {
                        if (value == 'edit') {
                          _navigateToAddMedicine(
                            existingMedicine: med,
                            indexToUpdate: index,
                          );
                        } else if (value == 'delete') {
                          _deleteMedicine(index);
                        }
                      },
                      itemBuilder: (context) => const [
                        PopupMenuItem(value: 'edit', child: Text('Edit')),
                        PopupMenuItem(value: 'delete', child: Text('Delete')),
                      ],
                      icon: const Icon(Icons.more_vert),
                    ),
                  ),
                );
              },
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Medicine Scheduler ðŸ’Š'),
        centerTitle: true,
        backgroundColor: Colors.teal[700],
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Settings',
            onPressed: _openSettings,
          ),
        ],
      ),
      body: _buildHomeTab(),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _navigateToAddMedicine(),
        backgroundColor: Colors.teal[700],
        child: const Icon(Icons.add),
        tooltip: 'Add Medicine',
      ),
    );
  }
}

