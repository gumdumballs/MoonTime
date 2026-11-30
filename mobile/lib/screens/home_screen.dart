import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:table_calendar/table_calendar.dart';

import '../models.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'insights_screen.dart';

enum DayKind { none, period, predicted, fertile }

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.onLogDay});
  final void Function(DateTime day) onLogDay;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  DateTime _focused = today();

  String get _greeting {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning,';
    if (h < 18) return 'Good afternoon,';
    return 'Good evening,';
  }

  DayKind _kind(AppState app, DateTime day) {
    final d = dateOnly(day);
    final avgPeriod = app.user?.avgPeriodLength ?? 5;
    for (final c in app.cycles) {
      final end = c.end ??
          (() {
            final est = c.start.add(Duration(days: avgPeriod - 1));
            return est.isAfter(today()) ? today() : est;
          })();
      if (!d.isBefore(c.start) && !d.isAfter(end)) return DayKind.period;
    }
    for (final f in app.dashboard?.upcoming ?? <Forecast>[]) {
      if (!d.isBefore(f.start) && !d.isAfter(f.end)) return DayKind.predicted;
      if (!d.isBefore(f.fertileStart) && !d.isAfter(f.fertileEnd)) return DayKind.fertile;
    }
    return DayKind.none;
  }

  Widget _day(AppState app, DateTime day, {bool outside = false, bool isToday = false}) {
    final kind = _kind(app, day);
    final hasLog = app.logs.containsKey(ymd(dateOnly(day)));
    var deco = switch (kind) {
      DayKind.period => const BoxDecoration(color: MoonColors.blushStrong, shape: BoxShape.circle),
      DayKind.predicted =>
        BoxDecoration(shape: BoxShape.circle, border: Border.all(color: MoonColors.primary, width: 1.4)),
      DayKind.fertile => const BoxDecoration(color: MoonColors.fertile, shape: BoxShape.circle),
      DayKind.none => const BoxDecoration(shape: BoxShape.circle),
    };
    if (isToday) {
      deco = deco.copyWith(border: Border.all(color: MoonColors.fertileBorder, width: 2));
    }
    return Opacity(
      opacity: outside ? 0.35 : 1,
      child: Container(
        margin: const EdgeInsets.all(4),
        decoration: deco,
        alignment: Alignment.center,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('${day.day}', style: TextStyle(fontWeight: isToday ? FontWeight.w800 : FontWeight.w500)),
          if (hasLog)
            Container(
                width: 4,
                height: 4,
                margin: const EdgeInsets.only(top: 1),
                decoration: const BoxDecoration(color: MoonColors.primaryDark, shape: BoxShape.circle)),
        ]),
      ),
    );
  }

  Future<void> _dayActions(AppState app, DateTime day) async {
    final d = dateOnly(day);
    if (d.isAfter(today())) {
      showSnack(context, 'You can only log today or past days');
      return;
    }
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(DateFormat('EEEE, d MMMM').format(d), style: const TextStyle(fontWeight: FontWeight.w700)),
          ListTile(leading: const Icon(Icons.edit_note), title: const Text('Log symptoms & mood'),
              onTap: () => Navigator.pop(context, 'log')),
          ListTile(leading: const Icon(Icons.water_drop_outlined), title: const Text('Period started this day'),
              onTap: () => Navigator.pop(context, 'start')),
          if (app.currentCycle != null && !d.isBefore(app.currentCycle!.start))
            ListTile(leading: const Icon(Icons.check_circle_outline), title: const Text('Period ended this day'),
                onTap: () => Navigator.pop(context, 'end')),
        ]),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'log') return widget.onLogDay(d);
    final err = choice == 'start' ? await app.startPeriod(d) : await app.endPeriod(d);
    if (mounted) showSnack(context, err ?? (choice == 'start' ? 'Period start saved' : 'Period end saved'), error: err != null);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final dash = app.dashboard;
    final next = (dash?.upcoming.isNotEmpty ?? false) ? dash!.upcoming.first : null;
    final current = app.currentCycle;

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: app.refresh,
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 32), children: [
            if (app.lastError != null) OfflineBanner(text: app.lastError!),
            Text(_greeting, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
            Text(app.user?.name ?? '',
                style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: MoonColors.primary)),
            const SizedBox(height: 12),
            TableCalendar(
              firstDay: DateTime(2020),
              lastDay: today().add(const Duration(days: 400)),
              focusedDay: _focused,
              startingDayOfWeek: StartingDayOfWeek.sunday,
              availableCalendarFormats: const {CalendarFormat.month: 'Month'},
              headerStyle: const HeaderStyle(formatButtonVisible: false, leftChevronVisible: true),
              rowHeight: 46,
              onPageChanged: (f) => _focused = f,
              onDaySelected: (sel, foc) {
                setState(() => _focused = foc);
                _dayActions(app, sel);
              },
              calendarBuilders: CalendarBuilders(
                defaultBuilder: (_, day, __) => _day(app, day),
                todayBuilder: (_, day, __) => _day(app, day, isToday: true),
                outsideBuilder: (_, day, __) => _day(app, day, outside: true),
              ),
            ),
            const SizedBox(height: 6),
            const Wrap(spacing: 14, children: [
              _Legend(color: MoonColors.blushStrong, label: 'Period'),
              _Legend(border: MoonColors.primary, label: 'Predicted period'),
              _Legend(color: MoonColors.fertile, label: 'Fertile window'),
            ]),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: MoonColors.blush, borderRadius: BorderRadius.circular(16)),
              child: Column(children: [
                Text(dash?.message ?? 'Loading…', textAlign: TextAlign.center, style: const TextStyle(fontSize: 15)),
                if (next != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Confidence ${(next.confidence * 100).round()}% · ${next.method == 'hybrid-ml' ? 'AI model' : 'adaptive statistics'}',
                    style: const TextStyle(fontSize: 12, color: MoonColors.muted),
                  ),
                ],
              ]),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: app.periodOngoing
                    ? FilledButton.icon(
                        onPressed: () async {
                          final err = await app.endPeriod(today());
                          if (context.mounted) showSnack(context, err ?? 'Period end saved', error: err != null);
                        },
                        icon: const Icon(Icons.check),
                        label: const Text('Period ended today'),
                      )
                    : FilledButton.icon(
                        onPressed: () async {
                          final err = await app.startPeriod(today());
                          if (context.mounted) showSnack(context, err ?? 'Period start saved', error: err != null);
                        },
                        icon: const Icon(Icons.water_drop),
                        label: const Text('Period started today'),
                      ),
              ),
            ]),
            if (dash?.irregular ?? false) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: MoonColors.fertile, borderRadius: BorderRadius.circular(14)),
                child: const Text(
                  'Your recent cycles have been irregular. MoonTime adapts its predictions, and a report from the '
                  'Export tab can help when talking to a doctor.',
                  style: TextStyle(fontSize: 13),
                ),
              ),
            ],
            const SectionTitle('Last Menstrual Period'),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(border: Border.all(color: const Color(0xFFEDE3E6)), borderRadius: BorderRadius.circular(16)),
              child: current == null
                  ? const Text('No period logged yet. Tap a day on the calendar to add one.')
                  : Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(DateFormat('d MMM yyyy').format(current.start),
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                          Text(current.end == null
                              ? 'Ongoing'
                              : '${current.end!.difference(current.start).inDays + 1} days'),
                        ]),
                      ),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text('Day ${dash?.cycleDay ?? '-'}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text(phaseLabel(dash?.phase), style: const TextStyle(color: MoonColors.muted)),
                      ]),
                    ]),
            ),
            const SizedBox(height: 12),
            ListTile(
              tileColor: MoonColors.card,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              leading: const Icon(Icons.insights, color: MoonColors.primary),
              title: const Text('Wellness insights'),
              subtitle: const Text('Cycle trends, symptom patterns, mood & pain'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const InsightsScreen())),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({this.color, this.border, required this.label});
  final Color? color;
  final Color? border;
  final String label;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: border == null ? null : Border.all(color: border!, width: 1.4),
          ),
        ),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 12, color: MoonColors.muted)),
      ]);
}
