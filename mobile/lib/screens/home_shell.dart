import 'package:flutter/material.dart';

import 'community_screen.dart';
import 'export_screen.dart';
import 'home_screen.dart';
import 'log_screen.dart';
import 'profile_screen.dart';

/// Bottom navigation matching the prototype (Figure 3.6): Home, Log, Export, Community, Profile.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  final _logKey = GlobalKey<LogScreenState>();

  void openLog(DateTime day) {
    setState(() => _index = 1);
    WidgetsBinding.instance.addPostFrameCallback((_) => _logKey.currentState?.selectDate(day));
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomeScreen(onLogDay: openLog),
      LogScreen(key: _logKey),
      const ExportScreen(),
      const CommunityScreen(),
      const ProfileScreen(),
    ];
    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
          NavigationDestination(
              icon: Icon(Icons.edit_calendar_outlined), selectedIcon: Icon(Icons.edit_calendar), label: 'Log'),
          NavigationDestination(icon: Icon(Icons.download_outlined), selectedIcon: Icon(Icons.download), label: 'Export'),
          NavigationDestination(
              icon: Icon(Icons.forum_outlined), selectedIcon: Icon(Icons.forum), label: 'Community'),
          NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Profile'),
        ],
      ),
    );
  }
}
