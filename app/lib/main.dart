import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

// Android emulator: use http://10.0.2.2:8000
const api = 'http://localhost:8000';

void main() => runApp(MaterialApp(
      title: 'VisitReady',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF0F766E),
        scaffoldBackgroundColor: const Color(0xFFF5F7FA),
        inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: const Color(0xFFF1F4F8),
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none)),
        filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)))),
        outlinedButtonTheme: OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)))),
      ),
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

  Color tone(num v) => v >= 7
      ? const Color(0xFFB3261E)
      : v >= 4
          ? const Color(0xFF9A5B00)
          : const Color(0xFF2E7D62);

  Widget section(String title, List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            boxShadow: const [
              BoxShadow(color: Color(0x0F0F172A), blurRadius: 24, offset: Offset(0, 8))
            ]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          ...children,
        ]),
      );

  Widget hero() => Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF134E4A), Color(0xFF0F766E), Color(0xFF0E7490)])),
        child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('VisitReady',
              style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w800)),
          SizedBox(height: 6),
          Text('Track how you feel before your visit.',
              style: TextStyle(color: Colors.white, fontSize: 16)),
          SizedBox(height: 14),
          Text('Not medical advice. In an emergency, call your local emergency number.',
              style: TextStyle(color: Colors.white70, fontSize: 13)),
        ]),
      );

  Future<void> pickDay() async {
    final picked = await showDatePicker(
        context: context, initialDate: day, firstDate: DateTime(2020), lastDate: DateTime.now());
    if (picked != null) setState(() => day = picked);
  }

  Future<void> remove(String id) async {
    read(await http.delete(Uri.parse('$api/entries/$id')));
    summary.clear();
    await load();
  }

  Future<void> summarize() async {
    summary.text = read(await http.post(Uri.parse('$api/summary')))['summary'];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(padding: const EdgeInsets.all(16), children: [
              if (busy) const LinearProgressIndicator(),
              hero(),
            section('Log a symptom', [
              TextField(controller: symptom, decoration: const InputDecoration(labelText: 'Symptom')),
              const SizedBox(height: 12),
              TextField(controller: notes, maxLines: 2, decoration: const InputDecoration(labelText: 'Notes (optional)')),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                  onPressed: pickDay,
                  icon: const Icon(Icons.calendar_today),
                  label: Text(day.toIso8601String().substring(0, 10))),
              const SizedBox(height: 12),
              Text('Severity: ${severity.round()} of 10',
                  style: TextStyle(color: tone(severity), fontWeight: FontWeight.bold)),
              Slider(
                  value: severity,
                  min: 1,
                  max: 10,
                  divisions: 9,
                  activeColor: tone(severity),
                  onChanged: (v) => setState(() => severity = v)),
              FilledButton.icon(
                  onPressed: busy ? null : () => run(save),
                  icon: const Icon(Icons.add),
                  label: const Text('Save symptom')),
            ]),
            if (entries.length > 1)
              section('Severity over your entries', [
                SizedBox(
                    height: 140,
                    child: CustomPaint(
                        painter: Trend([for (final e in entries) (e['severity'] as num).toDouble()]))),
                const Text('Oldest to newest. Lines mark 1, 5 and 10.'),
              ]),
            section('Your entries', [
              if (entries.isEmpty) const Text('No symptoms yet. Add your first one above.'),
              for (final e in entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Material(
                    color: const Color(0xFFF5F7FA),
                    borderRadius: BorderRadius.circular(16),
                    child: ListTile(
                  leading: CircleAvatar(
                      backgroundColor: tone(e['severity']),
                      foregroundColor: Colors.white,
                      child: Text('${e['severity']}')),
                  title: Text('${e['symptom']}'),
                  subtitle: Text('${e['day']}  ${e['notes']}'),
                  trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'Delete entry',
                      onPressed: busy ? null : () => run(() => remove(e['id']))),
                    ),
                  ),
                ),
            ]),
            section('Visit summary', [
              FilledButton.tonalIcon(
                  onPressed: busy ? null : () => run(summarize),
                  icon: const Icon(Icons.summarize),
                  label: const Text('Create visit summary')),
              const SizedBox(height: 12),
              TextField(
                  controller: summary,
                  minLines: 4,
                  maxLines: null,
                  decoration: const InputDecoration(hintText: 'Your summary appears here. You can edit it.')),
            ]),
          ]),
        ),
      ),
      ),
    );
  }
}

class Trend extends CustomPainter {
  Trend(this.values);
  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = const Color(0xFF0F766E)
      ..strokeWidth = 3;
    final grid = Paint()..color = const Color(0xFFD5E0E3);
    for (final v in [1, 5, 10]) {
      final y = size.height - 6 - (v - 1) / 9 * (size.height - 12);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    Offset point(int i) => Offset(
        6 + i * (size.width - 12) / (values.length - 1),
        size.height - 6 - (values[i] - 1) / 9 * (size.height - 12));
    final area = Path()..moveTo(point(0).dx, size.height);
    for (var i = 0; i < values.length; i++) {
      area.lineTo(point(i).dx, point(i).dy);
    }
    area
      ..lineTo(point(values.length - 1).dx, size.height)
      ..close();
    canvas.drawPath(
        area,
        Paint()
          ..shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x550F766E), Color(0x000F766E)]).createShader(Offset.zero & size));
    for (var i = 0; i < values.length; i++) {
      if (i > 0) canvas.drawLine(point(i - 1), point(i), line);
      canvas.drawCircle(point(i), 5, line);
    }
  }

  @override
  bool shouldRepaint(Trend old) => true;
}
