import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../services/api_client.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// First-login profile: baselines used for cold-start predictions (DFD "Account Configuration & Baselines").
class ProfileSetupScreen extends StatefulWidget {
  const ProfileSetupScreen({super.key, this.editing = false});
  final bool editing;

  @override
  State<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends State<ProfileSetupScreen> {
  final _age = TextEditingController();
  late final TextEditingController _name;
  double _cycle = 28;
  double _period = 5;
  DateTime? _lastPeriod;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final u = context.read<AppState>().user;
    _name = TextEditingController(text: u?.name ?? '');
    if (u != null) {
      _cycle = u.avgCycleLength.toDouble().clamp(15, 60).toDouble();
      _period = u.avgPeriodLength.toDouble().clamp(1, 10).toDouble();
      if (u.age != null) _age.text = '${u.age}';
    }
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _lastPeriod ?? today(),
      firstDate: today().subtract(const Duration(days: 120)),
      lastDate: today(),
      helpText: 'First day of your last period',
    );
    if (d != null) setState(() => _lastPeriod = d);
  }

  Future<void> _save() async {
    final age = int.tryParse(_age.text.trim());
    if (_name.text.trim().isEmpty) return showSnack(context, 'Please enter your name', error: true);
    if (_age.text.trim().isNotEmpty && (age == null || age < 8 || age > 65)) {
      return showSnack(context, 'Please enter an age between 8 and 65', error: true);
    }
    if (!widget.editing && _lastPeriod == null) {
      return showSnack(context, 'Please choose the start date of your last period', error: true);
    }
    setState(() => _busy = true);
    try {
      await context.read<AppState>().saveProfile(
            name: _name.text.trim(),
            age: age,
            cycleLength: _cycle.round(),
            periodLength: _period.round(),
            lastPeriod: _lastPeriod,
          );
      if (mounted && widget.editing) Navigator.pop(context);
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.editing ? 'Personal information' : 'Set up your profile')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        if (!widget.editing)
          const Text('A few details help MoonTime make your first predictions. They improve as you log more cycles.',
              style: TextStyle(color: MoonColors.muted)),
        const SizedBox(height: 16),
        TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name')),
        const SizedBox(height: 12),
        TextField(
          controller: _age,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Age (optional)'),
        ),
        const SectionTitle('Usual cycle length'),
        Text('${_cycle.round()} days', style: const TextStyle(fontWeight: FontWeight.w600)),
        Slider(value: _cycle, min: 15, max: 60, divisions: 45, onChanged: (v) => setState(() => _cycle = v)),
        const SectionTitle('Usual period length'),
        Text('${_period.round()} days', style: const TextStyle(fontWeight: FontWeight.w600)),
        Slider(value: _period, min: 1, max: 10, divisions: 9, onChanged: (v) => setState(() => _period = v)),
        if (!widget.editing) ...[
          const SectionTitle('Last period started'),
          OutlinedButton.icon(
            onPressed: _pickDate,
            icon: const Icon(Icons.calendar_today_outlined),
            label: Text(_lastPeriod == null ? 'Choose date' : DateFormat('d MMMM yyyy').format(_lastPeriod!)),
          ),
        ],
        const SizedBox(height: 28),
        FilledButton(onPressed: _busy ? null : _save, child: Text(widget.editing ? 'Save' : 'Continue')),
      ]),
    );
  }
}
