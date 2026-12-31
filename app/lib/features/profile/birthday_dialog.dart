import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/theme.dart';

/// Digits only, shown as DD/MM/YYYY: a slash appears by itself after the day and the month.
/// A separator after a single-digit day or month pads it with a zero.
/// Backspacing over a slash removes the digit before it, so deleting never gets stuck.
class DateSlashFormatter extends TextInputFormatter {
  static final _nonDigit = RegExp(r'\D');

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var digits = newValue.text.replaceAll(_nonDigit, '');
    final deleting = newValue.text.length < oldValue.text.length;
    if (deleting && digits.isNotEmpty && digits == oldValue.text.replaceAll(_nonDigit, '')) {
      digits = digits.substring(0, digits.length - 1);
    }
    // "9/" or "09/7-" : a separator typed after a lone digit pads it, so 9/7/2005 works too.
    final sep = newValue.text.isNotEmpty && RegExp(r'[/.\- ]$').hasMatch(newValue.text);
    if (!deleting && sep && (digits.length == 1 || digits.length == 3)) {
      digits = '${digits.substring(0, digits.length - 1)}0${digits[digits.length - 1]}';
    }
    if (digits.length > 8) digits = digits.substring(0, 8);
    final b = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      b.write(digits[i]);
      if ((i == 1 || i == 3) && (i < digits.length - 1 || !deleting)) b.write('/');
    }
    final text = b.toString();
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}

/// DD/MM/YYYY → a real date, or null (31/02, 00/05 and the like are rejected).
DateTime? parseDmy(String s) {
  final m = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(s.trim());
  if (m == null) return null;
  final (d, mo, y) = (int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  final date = DateTime(y, mo, d);
  return date.day == d && date.month == mo && date.year == y ? date : null;
}

/// Type the birthday as DD/MM/YYYY (slashes added automatically) or pick it from a calendar.
Future<DateTime?> pickBirthday(BuildContext context, DateTime? initial) =>
    showDialog<DateTime>(context: context, builder: (_) => _BirthdayDialog(initial));

class _BirthdayDialog extends StatefulWidget {
  final DateTime? initial;
  const _BirthdayDialog(this.initial);
  @override
  State<_BirthdayDialog> createState() => _BirthdayDialogState();
}

class _BirthdayDialogState extends State<_BirthdayDialog> {
  late final _ctrl =
      TextEditingController(text: widget.initial == null ? '' : DateFormat('dd/MM/yyyy').format(widget.initial!));
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _save() {
    final d = parseDmy(_ctrl.text);
    final now = DateTime.now();
    final String? error = d == null
        ? 'Type it as DD/MM/YYYY, e.g. 09/07/2001'
        : d.isAfter(now)
            ? "That's in the future"
            : d.year < 1920
                ? 'That year looks too early'
                : null;
    if (error != null) return setState(() => _error = error);
    Navigator.pop(context, d);
  }

  Future<void> _calendar() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: parseDmy(_ctrl.text) ?? widget.initial ?? DateTime(now.year - 20, now.month, now.day),
      firstDate: DateTime(1920),
      lastDate: now,
      initialEntryMode: DatePickerEntryMode.calendarOnly,
    );
    if (d != null && mounted) Navigator.pop(context, d);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Your birthday'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            controller: _ctrl,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [DateSlashFormatter()],
            decoration: InputDecoration(labelText: 'Date of birth', hintText: 'DD/MM/YYYY', errorText: _error),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _calendar,
              icon: const Icon(Icons.calendar_month_rounded),
              label: const Text('Pick from a calendar'),
              style: TextButton.styleFrom(foregroundColor: Palette.ink),
            ),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: _save, child: const Text('Save')),
        ],
      );
}
