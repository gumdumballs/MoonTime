import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../services/local_predictor.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// "Symptom Patterns" screen (Figure 3.6): daily flow, pain, mood, symptoms and notes.
class LogScreen extends StatefulWidget {
  const LogScreen({super.key});

  @override
  State<LogScreen> createState() => LogScreenState();
}

class LogScreenState extends State<LogScreen> {
  DateTime _date = today();
  String? _flow;
  double? _pain;
  String? _mood;
  final Map<String, int> _symptoms = {};
  final _notes = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void selectDate(DateTime d) {
    setState(() => _date = dateOnly(d));
    _load();
  }

  void _load() {
    final log = context.read<AppState>().logs[ymd(_date)];
    setState(() {
      _flow = log?.flow;
      _pain = log?.pain?.toDouble();
      _mood = log?.mood;
      _symptoms
        ..clear()
        ..addEntries((log?.symptoms ?? []).map((s) => MapEntry(s.name, s.severity)));
      _notes.text = log?.notes ?? '';
    });
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
        context: context, initialDate: _date, firstDate: DateTime(2020), lastDate: today());
    if (d != null) selectDate(d);
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final app = context.read<AppState>();
    final err = await app.saveLog(DailyLog(
      date: _date,
      flow: _flow,
      pain: _pain?.round(),
      mood: _mood,
      notes: _notes.text.trim(),
      symptoms: _symptoms.entries.map((e) => SymptomEntry(e.key, e.value)).toList(),
    ));
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) {
      showSnack(context, err, error: true);
    } else {
      showSnack(context, app.pendingChanges > 0 ? 'Saved on this phone — will sync when online' : 'Symptoms saved');
    }
  }

  ({String phase, String day}) _phaseFor(AppState app) {
    final cycles = app.cycles.where((c) => !c.start.isAfter(_date)).toList();
    if (cycles.isEmpty) return (phase: '—', day: '—');
    final c = cycles.last;
    final day = _date.difference(c.start).inDays + 1;
    final len = c.lengthDays?.toDouble() ??
        ((app.dashboard?.upcoming.isNotEmpty ?? false) ? app.dashboard!.upcoming.first.cycleLength : 28.0);
    final p = LocalPredictor.phaseForDay(day, c.periodDays ?? app.user?.avgPeriodLength ?? 5, len);
    return (phase: phaseLabel(p), day: '$day');
  }

  Widget _chip(String label, bool selected, VoidCallback onTap, {VoidCallback? onLong}) => GestureDetector(
        onLongPress: onLong,
        child: ChoiceChip(
          label: Text(label),
          selected: selected,
          onSelected: (_) => onTap(),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final info = _phaseFor(app);
    final next = (app.dashboard?.upcoming.isNotEmpty ?? false) ? app.dashboard!.upcoming.first : null;
    final isToday = _date == today();

    return Scaffold(
      appBar: AppBar(title: const Text('Symptom Patterns')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
        SizedBox(
          height: 82,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            StatTile(label: 'Phase', value: info.phase),
            const SizedBox(width: 8),
            StatTile(label: 'Cycle day', value: info.day),
            const SizedBox(width: 8),
            StatTile(label: 'Next period', value: next == null ? '—' : DateFormat('d MMM').format(next.start)),
            const SizedBox(width: 8),
            StatTile(
              label: 'Last period',
              value: app.currentCycle == null ? '—' : DateFormat('d MMM').format(app.currentCycle!.start),
            ),
          ]),
        ),
        const SizedBox(height: 14),
        Row(children: [
          IconButton(
              onPressed: () => selectDate(_date.subtract(const Duration(days: 1))), icon: const Icon(Icons.chevron_left)),
          Expanded(
            child: InkWell(
              onTap: _pickDate,
              child: Column(children: [
                Text('${isToday ? 'TODAY, ' : ''}${DateFormat('d MMMM yyyy').format(_date)}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const Text('How are you feeling?', style: TextStyle(color: MoonColors.muted)),
              ]),
            ),
          ),
          IconButton(
              onPressed: isToday ? null : () => selectDate(_date.add(const Duration(days: 1))),
              icon: const Icon(Icons.chevron_right)),
        ]),
        const SectionTitle('Flow'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final f in flowLevels)
            _chip(pretty(f), _flow == f, () => setState(() => _flow = _flow == f ? null : f)),
        ]),
        SectionTitle('Pain level',
            trailing: Text(_pain == null ? 'None' : '${_pain!.round()}/10',
                style: const TextStyle(fontWeight: FontWeight.w700, color: MoonColors.primary))),
        Row(children: [
          Expanded(
            child: Slider(
              value: _pain ?? 1,
              min: 1,
              max: 10,
              divisions: 9,
              onChanged: (v) => setState(() => _pain = v),
            ),
          ),
          TextButton(onPressed: () => setState(() => _pain = null), child: const Text('Clear')),
        ]),
        const SectionTitle('Mood'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final m in moods.entries)
            _chip('${m.value} ${pretty(m.key)}', _mood == m.key,
                () => setState(() => _mood = _mood == m.key ? null : m.key)),
        ]),
        const SectionTitle('Select symptoms',
            trailing: Text('long-press = severity', style: TextStyle(fontSize: 11, color: MoonColors.muted))),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final s in symptomEmoji.entries)
            _chip(
              '${s.value} ${pretty(s.key)}${_symptoms.containsKey(s.key) ? ' ${'•' * _symptoms[s.key]!}' : ''}',
              _symptoms.containsKey(s.key),
              () => setState(() {
                if (_symptoms.remove(s.key) == null) _symptoms[s.key] = 2;
              }),
              onLong: () => setState(() => _symptoms[s.key] = ((_symptoms[s.key] ?? 0) % 3) + 1),
            ),
        ]),
        const SizedBox(height: 16),
        TextField(
          controller: _notes,
          maxLines: 3,
          maxLength: 1000,
          decoration: const InputDecoration(hintText: 'Additional notes'),
        ),
        const SizedBox(height: 8),
        FilledButton(onPressed: _busy ? null : _save, child: const Text('Save Symptoms')),
      ]),
    );
  }
}
