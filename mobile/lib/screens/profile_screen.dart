import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'insights_screen.dart';
import 'profile_setup_screen.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  Future<void> _confirmDelete(BuildContext context, AppState app) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete account?'),
        content: const Text('This permanently deletes your account and all logged health data. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) await app.deleteAccount();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final u = app.user;
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
        const SizedBox(height: 8),
        Center(
          child: CircleAvatar(
            radius: 44,
            backgroundColor: MoonColors.blushStrong,
            child: Text(u?.name.isNotEmpty == true ? u!.name[0].toUpperCase() : '🌙', style: const TextStyle(fontSize: 34)),
          ),
        ),
        const SizedBox(height: 10),
        Center(
          child: Text(u?.name ?? '',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: MoonColors.primary)),
        ),
        const SizedBox(height: 18),
        const Text('Account', style: TextStyle(fontWeight: FontWeight.w700)),
        _tile(Icons.person_outline, 'Personal information',
            '${u?.age != null ? 'Age ${u!.age} · ' : ''}Cycle ${u?.avgCycleLength ?? '-'} d · Period ${u?.avgPeriodLength ?? '-'} d',
            () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => const ProfileSetupScreen(editing: true)))),
        _tile(Icons.email_outlined, 'Email', u?.email ?? '', null),
        const SizedBox(height: 14),
        const Text('Data', style: TextStyle(fontWeight: FontWeight.w700)),
        _tile(Icons.insights, 'Insights', 'Trends and symptom patterns',
            () => Navigator.push(context, MaterialPageRoute(builder: (_) => const InsightsScreen()))),
        _tile(
          app.pendingChanges == 0 ? Icons.cloud_done_outlined : Icons.cloud_upload_outlined,
          'Sync',
          app.pendingChanges == 0 ? 'All changes saved to the cloud' : '${app.pendingChanges} change(s) waiting to sync',
          app.refresh,
        ),
        _tile(Icons.dns_outlined, 'Server', apiBaseUrl, null),
        const SizedBox(height: 14),
        OutlinedButton(onPressed: app.logout, child: const Text('Sign out')),
        TextButton(
          onPressed: () => _confirmDelete(context, app),
          child: const Text('Delete account and data', style: TextStyle(color: Colors.red)),
        ),
      ]),
    );
  }

  Widget _tile(IconData icon, String title, String subtitle, VoidCallback? onTap) => Card(
        elevation: 0,
        color: MoonColors.card,
        margin: const EdgeInsets.only(top: 8),
        child: ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: onTap == null ? null : const Icon(Icons.chevron_right),
          onTap: onTap,
        ),
      );
}
