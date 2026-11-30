import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../services/api_client.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Export Report (Figure 3.6 / objective 3): clinical-ready CSV or PDF for medical consultations.
class ExportScreen extends StatefulWidget {
  const ExportScreen({super.key});

  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  int? _cycles = 3; // null = all cycles
  String _format = 'pdf';
  bool _symptoms = true;
  bool _predictions = true;
  bool _busy = false;
  String? _lastFile;

  Future<void> _generate() async {
    setState(() => _busy = true);
    try {
      final app = context.read<AppState>();
      final file = await app.exportReport(
        format: _format,
        lastNCycles: _cycles,
        includeSymptoms: _symptoms,
        includePredictions: _predictions,
      );
      final dir = await getApplicationDocumentsDirectory();
      final f = File('${dir.path}/${file.filename}');
      await f.writeAsBytes(file.bytes);
      setState(() => _lastFile = f.path);
      await Share.shareXFiles([XFile(f.path)], subject: 'MoonTime health report', text: 'My MoonTime cycle report');
    } on ApiException catch (e) {
      if (mounted) {
        showSnack(context, e.isNetwork ? 'Reports need an internet connection' : e.message, error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _choice(String label, int? value) => ChoiceChip(
        label: Text(label),
        selected: _cycles == value,
        onSelected: (_) => setState(() => _cycles = value),
        selectedColor: MoonColors.primary,
        labelStyle: TextStyle(color: _cycles == value ? Colors.white : MoonColors.ink),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Export Report')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
        const Text('Share an organised history of your cycles and symptoms with your doctor.',
            style: TextStyle(color: MoonColors.muted)),
        const SectionTitle('Choose cycles'),
        Wrap(spacing: 10, runSpacing: 10, children: [
          _choice('Last 3 cycles', 3),
          _choice('Last 6 cycles', 6),
          _choice('Last 9 cycles', 9),
          _choice('Last 12 cycles', 12),
          _choice('All cycles', null),
        ]),
        const SectionTitle('Format'),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'pdf', label: Text('PDF'), icon: Icon(Icons.picture_as_pdf_outlined)),
            ButtonSegment(value: 'csv', label: Text('CSV'), icon: Icon(Icons.table_chart_outlined)),
          ],
          selected: {_format},
          onSelectionChanged: (s) => setState(() => _format = s.first),
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Include symptoms'),
          value: _symptoms,
          onChanged: (v) => setState(() => _symptoms = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Include predictions'),
          value: _predictions,
          onChanged: (v) => setState(() => _predictions = v),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _busy ? null : _generate,
          icon: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.download),
          label: const Text('Generate'),
        ),
        if (_lastFile != null) ...[
          const SizedBox(height: 12),
          Text('Saved to ${_lastFile!.split('/').last}', style: const TextStyle(color: MoonColors.muted)),
        ],
      ]),
    );
  }
}
