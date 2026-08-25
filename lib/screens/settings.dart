import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:medicine_schedule/screens/login_screen.dart';
import 'package:medicine_schedule/services/alarm_preferences.dart';
import 'package:medicine_schedule/services/alarm_service.dart';
import 'package:medicine_schedule/services/messaging_service.dart';
import 'package:medicine_schedule/themes/app_theme.dart';

typedef AlarmSettingsChanged = Future<void> Function();

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.onAlarmSettingsChanged});

  final AlarmSettingsChanged? onAlarmSettingsChanged;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final AlarmPreferences _preferences = AlarmPreferences.instance;
  bool _isLoading = true;
  bool _snoozeEnabled = false;
  int _snoozeMinutes = 5;
  bool _reminderAsAlarm = false;

  User? get _currentUser => FirebaseAuth.instance.currentUser;

  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    try {
      await _preferences.initialize();
      if (!mounted) return;
      setState(() {
        _snoozeEnabled = _preferences.snoozeEnabled;
        _snoozeMinutes = _preferences.snoozeMinutes;
        _reminderAsAlarm = _preferences.alarmMode == AlarmMode.alarm;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showError('Could not load alarm settings: $error');
    }
  }

  Future<void> _persistChange(Future<void> Function() change) async {
    try {
      await change();
      await _runAlarmSettingsChangedHook();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _snoozeEnabled = _preferences.snoozeEnabled;
        _snoozeMinutes = _preferences.snoozeMinutes;
        _reminderAsAlarm = _preferences.alarmMode == AlarmMode.alarm;
      });
      _showError('Could not save alarm settings: $error');
    }
  }

  Future<void> _runAlarmSettingsChangedHook() async {
    try {
      await widget.onAlarmSettingsChanged?.call();
    } catch (error) {
      _showError('Settings saved, but alarms could not be updated: $error');
    }
  }

  Future<void> _setAlarmMode(bool enabled) async {
    setState(() => _reminderAsAlarm = enabled);
    await _persistChange(
      () => _preferences.setAlarmMode(
        enabled ? AlarmMode.alarm : AlarmMode.notification,
      ),
    );
    if (!enabled) return;
    if (!await AlarmService.instance.canScheduleExactAlarms()) {
      await AlarmService.instance.requestExactAlarmPermission();
    } else if (!await AlarmService.instance.canUseFullScreenIntent()) {
      await AlarmService.instance.requestFullScreenIntentPermission();
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: AppColors.coral),
    );
  }

  Future<void> _logout() async {
    await MessagingService.instance.removeTokenOnSignOut();
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  Widget _buildUserProfile() {
    final user = _currentUser;
    if (user == null) return const SizedBox.shrink();
    final email = user.email ?? 'Guest account';
    final initial = user.isAnonymous || email.isEmpty
        ? 'G'
        : email.characters.first.toUpperCase();

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 27,
            backgroundColor: AppColors.mint,
            child: Text(
              initial,
              style: const TextStyle(
                color: AppColors.tealDark,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 15),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.isAnonymous ? 'Guest profile' : 'Your profile',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: .58),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: _logout,
            tooltip: 'Sign out',
            style: IconButton.styleFrom(
              foregroundColor: Colors.white,
              backgroundColor: Colors.white.withValues(alpha: .1),
            ),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
    );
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
        title: const Text('Settings'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
              children: [
                Text(
                  'Make reminders work\nyour way.',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 22),
                _buildUserProfile(),
                const SizedBox(height: 28),
                const _SettingsHeading(
                  title: 'Reminder behavior',
                  subtitle: 'Control how alerts get your attention.',
                ),
                const SizedBox(height: 12),
                _SettingsCard(
                  children: [
                    _SettingsSwitch(
                      icon: Icons.snooze_rounded,
                      title: 'Snooze reminders',
                      subtitle: 'Get another alert if you need more time.',
                      value: _snoozeEnabled,
                      onChanged: (value) {
                        setState(() => _snoozeEnabled = value);
                        _persistChange(
                          () => _preferences.setSnoozeEnabled(value),
                        );
                      },
                    ),
                    if (_snoozeEnabled) ...[
                      const Divider(height: 1),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 15, 14, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Expanded(
                                  child: Text(
                                    'Snooze duration',
                                    style: TextStyle(
                                      color: AppColors.ink,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.mint,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    '$_snoozeMinutes min',
                                    style: const TextStyle(
                                      color: AppColors.tealDark,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Slider(
                              min: 1,
                              max: 30,
                              divisions: 29,
                              value: _snoozeMinutes.toDouble(),
                              label: '$_snoozeMinutes minutes',
                              onChanged: (value) => setState(
                                () => _snoozeMinutes = value.round(),
                              ),
                              onChangeEnd: (value) => _persistChange(
                                () => _preferences.setSnoozeMinutes(
                                  value.round(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const Divider(height: 1),
                    _SettingsSwitch(
                      icon: Icons.alarm_rounded,
                      title: 'Full-screen alarm',
                      subtitle:
                          'Use a persistent alarm instead of a notification.',
                      value: _reminderAsAlarm,
                      onChanged: _setAlarmMode,
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

class _SettingsHeading extends StatelessWidget {
  const _SettingsHeading({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 3),
      Text(subtitle),
    ],
  );
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Column(children: children),
    ),
  );
}

class _SettingsSwitch extends StatelessWidget {
  const _SettingsSwitch({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile.adaptive(
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    secondary: Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: AppColors.mint,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(icon, color: AppColors.teal, size: 22),
    ),
    title: Text(title, style: Theme.of(context).textTheme.titleMedium),
    subtitle: Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Text(subtitle),
    ),
    value: value,
    onChanged: onChanged,
  );
}
