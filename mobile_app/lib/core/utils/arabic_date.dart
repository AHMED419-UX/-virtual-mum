// Utilities for readable Arabic date/time formatting, timezone-aware ISO strings,
// and Google Calendar event deep-links.

const List<String> _arWeekdays = [
  'الإثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
  'الأحد',
];

const List<String> _arMonths = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

/// Formats [dt] in local time with its explicit UTC offset (e.g. `2026-12-12T20:00:00+02:00`).
String formatLocalIsoWithOffset(DateTime dt) {
  final local = dt.toLocal();
  final y = local.year.toString().padLeft(4, '0');
  final m = local.month.toString().padLeft(2, '0');
  final d = local.day.toString().padLeft(2, '0');
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  final ss = local.second.toString().padLeft(2, '0');
  final offsetMins = local.timeZoneOffset.inMinutes;
  final sign = offsetMins >= 0 ? '+' : '-';
  final absMins = offsetMins.abs();
  final offH = (absMins ~/ 60).toString().padLeft(2, '0');
  final offM = (absMins % 60).toString().padLeft(2, '0');
  return '$y-$m-${d}T$hh:$mm:$ss$sign$offH:$offM';
}

/// Formats an ISO-8601 timestamp into natural RTL-safe Arabic without reversed digits/dates.
String formatArabicDueDate(String rawIso, {DateTime? nowOverride}) {
  final parsed = DateTime.tryParse(rawIso.trim());
  if (parsed == null) return rawIso;

  final local = parsed.toLocal();
  final now = (nowOverride ?? DateTime.now()).toLocal();
  final targetDate = DateTime(local.year, local.month, local.day);
  final todayDate = DateTime(now.year, now.month, now.day);
  final diffDays = targetDate.difference(todayDate).inDays;

  final String dayPart;
  if (diffDays == 0) {
    dayPart = 'اليوم';
  } else if (diffDays == 1) {
    dayPart = 'بكرة';
  } else if (diffDays == -1) {
    dayPart = 'أمس';
  } else {
    final weekday = _arWeekdays[(local.weekday - 1).clamp(0, 6)];
    final month = _arMonths[(local.month - 1).clamp(0, 11)];
    if (local.year == now.year) {
      dayPart = '$weekday ${local.day} $month';
    } else {
      dayPart = '$weekday ${local.day} $month ${local.year}';
    }
  }

  final hour12 = local.hour == 0
      ? 12
      : (local.hour > 12 ? local.hour - 12 : local.hour);
  final mins = local.minute.toString().padLeft(2, '0');
  final period = local.hour >= 12 ? 'م' : 'ص';
  return '$dayPart • $hour12:$mins $period';
}

/// Returns concise Arabic relative time such as `بعد 10 دقائق` or `بعد ساعة`.
String formatArabicRelativeRemaining(String rawIso, {DateTime? nowOverride}) {
  final parsed = DateTime.tryParse(rawIso.trim());
  if (parsed == null) return '';
  final now = (nowOverride ?? DateTime.now()).toLocal();
  final local = parsed.toLocal();
  final diffMins = local.difference(now).inMinutes;

  if (diffMins.abs() < 1) return 'الآن';
  if (diffMins > 0) {
    if (diffMins == 1) return 'بعد دقيقة';
    if (diffMins == 2) return 'بعد دقيقتين';
    if (diffMins <= 10) return 'بعد $diffMins دقائق';
    if (diffMins < 60) return 'بعد $diffMins دقيقة';
    final hours = (diffMins / 60).round();
    if (hours == 1) return 'بعد ساعة';
    if (hours == 2) return 'بعد ساعتين';
    if (hours <= 10) return 'بعد $hours ساعات';
    if (hours < 24) return 'بعد $hours ساعة';
    final days = (diffMins / 1440).round();
    if (days == 1) return 'غداً';
    if (days == 2) return 'بعد يومين';
    return 'بعد $days أيام';
  }
  final pastMins = diffMins.abs();
  if (pastMins < 60) return 'منذ $pastMins دقيقة';
  final pastHours = (pastMins / 60).round();
  if (pastHours < 24) return 'منذ $pastHours ساعة';
  return 'فات موعده';
}

/// Combines readable Arabic clock date + relative hint when helpful.
String formatReminderCardTime(String rawIso, {DateTime? nowOverride}) {
  final base = formatArabicDueDate(rawIso, nowOverride: nowOverride);
  final parsed = DateTime.tryParse(rawIso.trim());
  if (parsed == null) return base;
  final rel = formatArabicRelativeRemaining(rawIso, nowOverride: nowOverride);
  if (rel.isEmpty || rel == 'غداً') return base;
  final now = (nowOverride ?? DateTime.now()).toLocal();
  final diffHours = parsed.toLocal().difference(now).inHours;
  if (diffHours >= -2 && diffHours <= 12) {
    return '$base ($rel)';
  }
  return base;
}

/// Builds a Google Calendar "Add Event" deep-link for a reminder.
Uri buildGoogleCalendarEventUri({
  required String title,
  required String dueAtIso,
  String? notes,
}) {
  final parsed = DateTime.tryParse(dueAtIso.trim())?.toUtc() ?? DateTime.now().toUtc();
  final endUtc = parsed.add(const Duration(minutes: 30));

  String fmtUtc(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');
    return '$y$m${d}T$hh$mm${ss}Z';
  }

  return Uri.https('calendar.google.com', '/calendar/render', {
    'action': 'TEMPLATE',
    'text': title,
    'dates': '${fmtUtc(parsed)}/${fmtUtc(endUtc)}',
    'details': (notes != null && notes.trim().isNotEmpty)
        ? notes.trim()
        : 'تذكير ذكي من تطبيق Virtual Mum ❤️',
  });
}
