String _two(int n) => n.toString().padLeft(2, '0');

String formatDuration(Duration time) =>
    '${time.inHours}:${_two(time.inMinutes % 60)}:${_two(time.inSeconds % 60)}';

/// Local date and time, such as `2026-12-27 06:30`.
String formatDate(DateTime time) {
  final t = time.toLocal();
  return '${t.year}-${_two(t.month)}-${_two(t.day)} '
      '${_two(t.hour)}:${_two(t.minute)}';
}
