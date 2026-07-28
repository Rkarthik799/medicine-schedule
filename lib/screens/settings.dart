import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:file_picker/file_picker.dart';
import 'package:medicine_schedule/screens/login_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _snoozeEnabled = false;
  int _snoozeMinutes = 1;
  bool _reminderAsAlarm = false;
  String? _audioFileName;

  final List<int> snoozeOptions = [1, 5, 10];

  User? get _currentUser => FirebaseAuth.instance.currentUser;

  Future<void> _logout() async {
    await FirebaseAuth.instance.signOut();
    if (mounted) {
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
    }
  }

  Future<void> _pickAudio() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.audio);
    if (res != null && res.files.isNotEmpty) {
      setState(() {
        _audioFileName = res.files.single.name;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Selected audio: $_audioFileName')),
      );
    }
  }

  Widget _buildUserProfile() {
    if (_currentUser == null) return const SizedBox.shrink();

    final email = _currentUser!.email ?? "No Email";
    final initial = email.isNotEmpty ? email[0].toUpperCase() : "U";

    return ListTile(
      leading: CircleAvatar(
        backgroundColor: Colors.tealAccent.shade700,
        child: Text(
          initial,
          style: const TextStyle(
            color: Colors.black,
            fontWeight: FontWeight.bold,
            fontSize: 20,
          ),
        ),
      ),
      title: Text(
        email,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w600,
          fontSize: 18,
        ),
      ),
      subtitle: Text(
        _currentUser!.displayName ?? "User",
        style: TextStyle(color: Colors.white.withOpacity(0.7)),
      ),
      contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 0),
    );
  }

  BoxDecoration _glowDecoration(Color color) {
    return BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(12),
      boxShadow: [
        BoxShadow(
          color: color.withOpacity(0.6),
          blurRadius: 12,
          spreadRadius: 3,
          offset: const Offset(0, 0),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    const gradient = LinearGradient(
      colors: [Color(0xFF0F2027), Color(0xFF203A43), Color(0xFF2C5364)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        centerTitle: true,
        flexibleSpace: Container(
          decoration: const BoxDecoration(gradient: gradient),
        ),
      ),
      body: Container(
        decoration: const BoxDecoration(gradient: gradient),
        padding: const EdgeInsets.all(20),
        child: ListView(
          children: [
            _buildUserProfile(),
            const Divider(color: Colors.white38, height: 30),

            GestureDetector(
              onTap: _logout,
              child: Container(
                decoration: _glowDecoration(Colors.redAccent),
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: const [
                    Icon(Icons.logout, color: Colors.white),
                    SizedBox(width: 10),
                    Text(
                      'Logout',
                      style: TextStyle(color: Colors.white, fontSize: 18),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 30),

            SwitchListTile.adaptive(
              title: const Text(
                'Enable Snooze',
                style: TextStyle(color: Colors.white, fontSize: 18),
              ),
              value: _snoozeEnabled,
              activeColor: Colors.tealAccent,
              onChanged: (val) => setState(() => _snoozeEnabled = val),
            ),

            if (_snoozeEnabled)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Snooze Duration (minutes)',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  ...snoozeOptions.map(
                    (m) => RadioListTile<int>(
                      title: Text(
                        '$m minute${m > 1 ? 's' : ''}',
                        style: const TextStyle(color: Colors.white),
                      ),
                      value: m,
                      groupValue: _snoozeMinutes,
                      activeColor: Colors.tealAccent,
                      onChanged: (value) =>
                          setState(() => _snoozeMinutes = value ?? 1),
                    ),
                  ),
                ],
              ),

            const Divider(color: Colors.white38, height: 40),

            SwitchListTile.adaptive(
              title: const Text(
                'Reminders as Alarm',
                style: TextStyle(color: Colors.white, fontSize: 18),
              ),
              value: _reminderAsAlarm,
              activeColor: Colors.tealAccent,
              onChanged: (val) => setState(() => _reminderAsAlarm = val),
            ),

            const SizedBox(height: 30),

            GestureDetector(
              onTap: _pickAudio,
              child: Container(
                decoration: _glowDecoration(Colors.tealAccent.shade700),
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.music_note, color: Colors.white),
                    const SizedBox(width: 10),
                    Text(
                      _audioFileName == null
                          ? 'Select Reminder Audio'
                          : 'Audio: $_audioFileName',
                      style: const TextStyle(color: Colors.white, fontSize: 18),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
