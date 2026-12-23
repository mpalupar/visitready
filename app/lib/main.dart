import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

// Android emulator: use http://10.0.2.2:8000
const api = 'http://localhost:8000';

void main() => runApp(MaterialApp(
      title: 'VisitReady',
      theme: ThemeData(colorSchemeSeed: const Color(0xFF1F5C73)),
      home: const Home(),
    ));

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final symptom = TextEditingController();
  final notes = TextEditingController();
  double severity = 5;
  DateTime day = DateTime.now();
  List entries = [];
  final summary = TextEditingController();
  bool busy = false;

  @override
  void initState() {
    super.initState();
    run(load);
  }

  Future<void> run(Future<void> Function() task) async {
    setState(() => busy = true);
    try {
      await task();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not finish: $e')));
      }
    }
    if (mounted) setState(() => busy = false);
  }

  dynamic read(http.Response r) {
    if (r.statusCode != 200) throw Exception(r.body);
    return jsonDecode(utf8.decode(r.bodyBytes));
  }

  Future<void> load() async {
    entries = read(await http.get(Uri.parse('$api/entries')));
  }

  Future<void> save() async {
    if (symptom.text.trim().isEmpty) throw Exception('Enter a symptom');
    final result = read(await http.post(Uri.parse('$api/entries'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'symptom': symptom.text.trim(),
          'day': day.toIso8601String().substring(0, 10),
          'severity': severity.round(),
          'notes': notes.text,
        })));
    symptom.clear();
    notes.clear();
    summary.clear();
    if (result['urgent'] && mounted) {
      showDialog(
          context: context,
          builder: (_) => const AlertDialog(
              title: Text('This may be urgent'),
              content: Text(
                  'Call your local emergency number or get emergency care now. Do not wait for an appointment.')));
    }
    await load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('VisitReady')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Not medical advice. In an emergency, call your local emergency number.'),
        TextField(controller: symptom, decoration: const InputDecoration(labelText: 'Symptom')),
        TextField(controller: notes, decoration: const InputDecoration(labelText: 'Notes')),
        TextButton(
          onPressed: () async {
            final picked = await showDatePicker(
                context: context,
                initialDate: day,
                firstDate: DateTime(2020),
                lastDate: DateTime.now());
            if (picked != null) setState(() => day = picked);
          },
          child: Text('Date: ${day.toIso8601String().substring(0, 10)}'),
        ),
        Text('Severity: ${severity.round()} of 10'),
        Slider(value: severity, min: 1, max: 10, divisions: 9,
            onChanged: (v) => setState(() => severity = v)),
        FilledButton(onPressed: busy ? null : () => run(save), child: const Text('Save symptom')),
        const SizedBox(height: 16),
        if (entries.isEmpty) const Text('No symptoms logged yet.'),
        if (entries.length > 1) ...[
          const Text('Severity of all entries, oldest to newest (scale 1 to 10)'),
          SizedBox(
              height: 120,
              width: double.infinity,
              child: CustomPaint(
                  painter: Trend([for (final e in entries) (e['severity'] as num).toDouble()]))),
        ],
        for (final e in entries)
          ListTile(
            title: Text('${e['symptom']} (${e['severity']}/10)'),
            subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${e['day']}  ${e['notes']}'),
              LinearProgressIndicator(value: e['severity'] / 10),
            ]),
            trailing: IconButton(
              icon: const Icon(Icons.delete),
              tooltip: 'Delete entry',
              onPressed: busy
                  ? null
                  : () => run(() async {
                        read(await http.delete(Uri.parse('$api/entries/${e['id']}')));
                        summary.clear();
                        await load();
                      }),
            ),
          ),
        OutlinedButton(
          onPressed: busy
              ? null
              : () => run(() async {
                    summary.text = read(await http.post(Uri.parse('$api/summary')))['summary'];
                  }),
          child: const Text('Create visit summary'),
        ),
        if (busy) const LinearProgressIndicator(),
        TextField(
            controller: summary,
            maxLines: null,
            decoration: const InputDecoration(labelText: 'Visit summary (you can edit it)')),
      ]),
    );
  }
}

class Trend extends CustomPainter {
  Trend(this.values);
  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = const Color(0xFF1F5C73)
      ..strokeWidth = 3;
    Offset point(int i) => Offset(
        6 + i * (size.width - 12) / (values.length - 1),
        size.height - 6 - (values[i] - 1) / 9 * (size.height - 12));
    for (var i = 0; i < values.length; i++) {
      if (i > 0) canvas.drawLine(point(i - 1), point(i), line);
      canvas.drawCircle(point(i), 5, line);
    }
  }

  @override
  bool shouldRepaint(Trend old) => true;
}
