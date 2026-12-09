const _monthNames = <String>[
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

const _shortMonthNames = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Formats a `YYYY-MM` string as `December 2026` (or `Dec 2026` when short).
String formatYearMonthLabel(String yearMonth, {bool short = false}) {
  final parts = yearMonth.split('-');
  if (parts.length < 2) return yearMonth;
  final year = int.tryParse(parts[0]);
  final month = int.tryParse(parts[1]);
  if (year == null || month == null || month < 1 || month > 12) {
    return yearMonth;
  }
  final names = short ? _shortMonthNames : _monthNames;
  return '${names[month - 1]} $year';
}

String formatEditionLabel(String edition) =>
    edition == 'online' ? 'Online' : 'Offline';

String formatPlanTypeLabel(String planType) => switch (planType) {
  'annual' => 'Annual',
  'multi_year' => 'Multi-year',
  _ => 'Lifetime',
};
