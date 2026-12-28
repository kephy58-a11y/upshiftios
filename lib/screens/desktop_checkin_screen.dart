import 'package:flutter/material.dart';

import '../services/attendance_service.dart';

/// Windows check-in: a USB QR scanner types the ID and presses Enter.
/// Staff can also type the ID by hand.
class DesktopCheckinScreen extends StatefulWidget {
  const DesktopCheckinScreen({super.key});
  @override
  State<DesktopCheckinScreen> createState() => _DesktopCheckinScreenState();
}

class _DesktopCheckinScreenState extends State<DesktopCheckinScreen> {
  final _id = TextEditingController();
  final _focus = FocusNode();
  String _message = 'Scan a student QR code, or type the ID and press Enter';

  Future<void> _submit(String raw) async {
    final id = raw.trim();
    _id.clear();
    _focus.requestFocus();
    if (id.isEmpty) return;
    String result;
    try {
      final student = AttendanceService.findStudent(id);
      if (student == null) {
        result = 'Student ID $id was not found';
      } else if (!student.active) {
        result = '${student.name} is inactive';
      } else {
        final added = await AttendanceService.markPresent(student.id);
        result = '${student.name}: ${added ? 'attendance recorded' : 'already marked present today'}';
      }
    } catch (_) {
      result = 'Could not save attendance. Please try again.';
    }
    if (mounted) setState(() => _message = result);
  }

  @override
  void dispose() {
    _id.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Check in student')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(controller: _id, focusNode: _focus, autofocus: true, onSubmitted: _submit, decoration: const InputDecoration(labelText: 'Student ID')),
                const SizedBox(height: 16),
                Text(_message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
        ),
      );
}
