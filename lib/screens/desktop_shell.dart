import 'dart:io';

import 'package:flutter/material.dart';
import 'package:hive_ce/hive.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';

import '../models/student.dart';
import '../services/activity_service.dart';
import '../services/attendance_service.dart';
import '../services/cloud_sync.dart';
import 'activities_screen.dart';
import 'attendance_screen.dart';
import 'auth_gate.dart';
import 'cloud_sync_screen.dart';
import 'data_transfer_screen.dart';
import 'desktop_checkin_screen.dart';
import 'lock_screen.dart';
import 'programs_screen.dart';
import 'students_screen.dart';

const _cyan = Color(0xFF22D3EE), _green = Color(0xFF34D399), _amber = Color(0xFFFBBF24), _red = Color(0xFFFB7185);

class DesktopShell extends StatefulWidget {
  const DesktopShell({super.key});
  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> {
  int index = 0;
  static const items = [
    (Icons.monitor_heart, 'Monitor'), (Icons.qr_code_scanner, 'Check in'), (Icons.people, 'Students'),
    (Icons.fact_check, 'Attendance'), (Icons.folder_special, 'Programs'), (Icons.event_note, 'Activities'),
    (Icons.cloud_sync, 'Cloud sync'), (Icons.swap_horiz, 'Backup'),
  ];

  @override
  void initState() {
    super.initState();
    CloudSync.start();
  }

  Widget _page() => switch (index) {
        1 => const DesktopCheckinScreen(),
        2 => const Scaffold(body: StudentsScreen()),
        3 => const Scaffold(body: AttendanceScreen()),
        4 => const ProgramsScreen(),
        5 => const ActivitiesScreen(),
        6 => const CloudSyncScreen(),
        7 => const DataTransferScreen(),
        _ => const _Monitor(),
      };

  Future<void> _changePin() async {
    final pin = TextEditingController();
    await showDialog(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('New staff PIN (4 to 8 digits)'),
        content: TextField(controller: pin, obscureText: true, maxLength: 8),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (!RegExp(r'^\d{4,8}$').hasMatch(pin.text)) return;
              Hive.box('settings').put('pin', pin.text);
              Navigator.pop(dialog);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    pin.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Row(children: [
          Container(
            width: 200,
            color: const Color(0xFF060D18),
            child: Material(
              type: MaterialType.transparency,
              child: ListView(padding: const EdgeInsets.all(10), children: [
                const Padding(padding: EdgeInsets.all(12), child: Text('USYEI\nMONITOR', style: TextStyle(color: _cyan, fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 2))),
                for (var i = 0; i < items.length; i++)
                  ListTile(
                    selected: index == i,
                    selectedColor: _cyan,
                    iconColor: Colors.white70,
                    textColor: Colors.white70,
                    selectedTileColor: const Color(0xFF12253D),
                    leading: Icon(items[i].$1),
                    title: Text(items[i].$2),
                    onTap: () => setState(() => index = i),
                  ),
                const Divider(),
                TextButton(onPressed: _changePin, child: const Text('Change PIN')),
                if (firebaseReady) TextButton(onPressed: () => signOutAndRestart(context), child: const Text('Sign out')),
                ValueListenableBuilder<String>(valueListenable: CloudSync.status, builder: (_, s, __) => Padding(padding: const EdgeInsets.all(8), child: Text(s, style: const TextStyle(color: Colors.white54, fontSize: 11)))),
              ]),
            ),
          ),
          Expanded(
            child: ValueListenableBuilder<int>(
              valueListenable: CloudSync.changes,
              builder: (_, version, __) => KeyedSubtree(key: ValueKey(index == 2 || index == 3 ? '$index-$version' : '$index'), child: _page()),
            ),
          ),
        ]),
      );
}

class _Monitor extends StatefulWidget {
  const _Monitor();
  @override
  State<_Monitor> createState() => _MonitorState();
}

class _MonitorState extends State<_Monitor> {
  DateTimeRange range = _last(30);
  static DateTimeRange _last(int days) {
    final today = DateUtils.dateOnly(DateTime.now());
    return DateTimeRange(start: DateTime(today.year, today.month, today.day - days + 1), end: today);
  }

  String _day(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  @override
  Widget build(BuildContext context) {
    final students = AttendanceService.getStudents().where((s) => s.active).toList();
    final ids = {for (final s in students) s.id};
    final from = _day(range.start), to = _day(range.end);
    final sessions = <String, int>{};
    final attended = <String, int>{};
    for (final r in Hive.box('attendance').values.whereType<Map>()) {
      final date = '${r['date']}', id = '${r['studentId']}';
      if (!ids.contains(id) || date.compareTo(from) < 0 || date.compareTo(to) > 0) continue;
      sessions[date] = (sessions[date] ?? 0) + 1;
      attended[id] = (attended[id] ?? 0) + 1;
    }
    final days = sessions.keys.toList()..sort();
    double rate(Iterable<Student> group) => days.isEmpty || group.isEmpty ? 0 : group.fold<int>(0, (t, s) => t + (attended[s.id] ?? 0)) / (group.length * days.length);
    Map<String, double> by(String Function(Student) key) {
      final groups = <String, List<Student>>{};
      for (final s in students) {
        groups.putIfAbsent(key(s).isEmpty ? 'Not set' : key(s), () => []).add(s);
      }
      return {for (final e in groups.entries) '${e.key} (${e.value.length})': rate(e.value)};
    }

    final risk = students.where((s) => days.isNotEmpty && rate([s]) < .5).toList()..sort((a, b) => rate([a]).compareTo(rate([b])));
    final breakdowns = {'By program': by((s) => s.program), 'By cohort': by((s) => s.cohort), 'By sex': by((s) => s.sex)};
    final total = attended.values.fold<int>(0, (a, b) => a + b);
    final kpis = [
      ('Active students', '${students.length}', _cyan),
      ('Attendance rate', '${(rate(students) * 100).round()}%', _green),
      ('Session days', '${days.length}', _amber),
      ('Check-ins', '$total', _cyan),
      ('Below 50%', '${risk.length}', _red),
    ];

    return Scaffold(
      body: ListView(padding: const EdgeInsets.all(24), children: [
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          const Text('COMMAND CENTRE', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: 2)),
          for (final n in [7, 30, 90, 365]) OutlinedButton(onPressed: () => setState(() => range = _last(n)), child: Text('$n days')),
          OutlinedButton.icon(
            icon: const Icon(Icons.date_range),
            label: Text('$from to $to'),
            onPressed: () async {
              final picked = await showDateRangePicker(context: context, firstDate: DateTime(2020), lastDate: DateTime.now(), initialDateRange: range);
              if (picked != null && mounted) setState(() => range = picked);
            },
          ),
          FilledButton.tonalIcon(icon: const Icon(Icons.summarize), label: const Text('Create report'), onPressed: () => _report(students, days.length, attended, kpis, breakdowns)),
        ]),
        const SizedBox(height: 18),
        Wrap(spacing: 12, runSpacing: 12, children: [
          for (final k in kpis)
            Container(
              width: 190,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: LinearGradient(colors: [k.$3.withValues(alpha: .28), k.$3.withValues(alpha: .04)]),
                border: Border.all(color: k.$3.withValues(alpha: .6)),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(k.$2, style: TextStyle(fontSize: 40, fontWeight: FontWeight.w900, color: k.$3)),
                Text(k.$1),
              ]),
            ),
        ]),
        const SizedBox(height: 18),
        _panel('Turnout per session day', days.isEmpty
            ? const Text('No attendance in this period.')
            : SizedBox(
                height: 200,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  for (final d in days)
                    Expanded(
                      child: Tooltip(
                        message: '$d: ${sessions[d]} present',
                        child: FractionallySizedBox(
                          heightFactor: (sessions[d]! / students.length).clamp(0.02, 1.0),
                          child: Container(margin: const EdgeInsets.symmetric(horizontal: 1), color: _cyan),
                        ),
                      ),
                    ),
                ]),
              )),
        Wrap(spacing: 12, children: [
          for (final group in breakdowns.entries)
            SizedBox(
              width: 340,
              child: _panel(group.key, Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final e in group.value.entries) ...[
                  Text('${e.key}: ${(e.value * 100).round()}%'),
                  const SizedBox(height: 4),
                  LinearProgressIndicator(value: e.value, minHeight: 9, color: e.value < .5 ? _red : _green),
                  const SizedBox(height: 10),
                ],
              ])),
            ),
        ]),
        _panel('Needs follow-up', Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (risk.isEmpty) const Text('Nobody is below 50% in this period.'),
          for (final s in risk.take(20)) Text('${s.name}  •  ${s.id}  •  ${attended[s.id] ?? 0} of ${days.length}'),
          if (risk.length > 20) Text('and ${risk.length - 20} more (all are in the report)'),
        ])),
      ]),
    );
  }

  Widget _panel(String title, Widget child) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.5)),
            const SizedBox(height: 14),
            child,
          ]),
        ),
      );

  /// Writes a printable HTML report and a CSV into Documents, then opens the report.
  Future<void> _report(List<Student> students, int days, Map<String, int> attended, List<(String, String, Color)> kpis, Map<String, Map<String, double>> breakdowns) async {
    String h(Object v) => '$v'.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
    String c(Object v) {
      var t = '$v';
      if (t.startsWith(RegExp(r'[=+\-@]'))) t = "'$t";
      return '"${t.replaceAll('"', '""')}"';
    }

    String table(List<List<Object>> rows) => '<table>${rows.map((r) => '<tr>${r.map((v) => '<td>${h(v)}</td>').join()}</tr>').join()}</table>';
    final from = _day(range.start), to = _day(range.end);
    final rows = <List<Object>>[
      ['Student ID', 'Name', 'Program', 'Cohort', 'Sex', 'Attended', 'Session days', 'Rate'],
      for (final s in students) [s.id, s.name, s.program, s.cohort, s.sex, attended[s.id] ?? 0, days, days == 0 ? '-' : '${((attended[s.id] ?? 0) * 100 / days).round()}%'],
    ];
    final activities = ActivityService.getActivities().where((a) => a.date.compareTo(from) >= 0 && a.date.compareTo(to) <= 0);
    final html = '<!doctype html><meta charset="utf-8"><title>USYEI report</title>'
        '<style>body{font:14px Segoe UI,sans-serif;margin:32px}h1{color:#073B69}table{border-collapse:collapse;width:100%}td{border:1px solid #ccc;padding:6px}tr:first-child{font-weight:bold}</style>'
        '<h1>UPSHIFT Youth Empowerment Initiative</h1><p>Attendance and outcomes, $from to $to</p>'
        '<h2>Summary</h2>${table([['Measure', 'Value'], for (final k in kpis) [k.$1, k.$2]])}'
        '${breakdowns.entries.map((g) => '<h2>${g.key}</h2>${table([['Group (students)', 'Rate'], for (final e in g.value.entries) [e.key, '${(e.value * 100).round()}%']])}').join()}'
        '<h2>Activities and outcomes</h2>${table([['Date', 'Program', 'Activity', 'Outcome', 'Challenge'], for (final a in activities) [a.date, a.program, a.title, a.outcome, a.challenge]])}'
        '<h2>Students</h2>${table(rows)}'
        '<p>Rates cover currently active students. A session day is a date with at least one check-in.</p>';
    try {
      final dir = Directory('${(await getApplicationDocumentsDirectory()).path}\\USYEI Reports');
      await dir.create(recursive: true);
      final base = '${dir.path}\\usyei_${from}_to_$to';
      await File('$base.csv').writeAsString('\uFEFF${rows.map((r) => r.map(c).join(',')).join('\r\n')}');
      await File('$base.html').writeAsString(html);
      await Process.run('explorer', ['$base.html']);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved in ${dir.path}')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Report failed: $e')));
    }
  }
}
