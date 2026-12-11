import '../models/patient.dart';

/// Hospital day, post-op day and planned discharge, worked out on calendar
/// days in the phone's time zone.
///
/// Conventions (kept in one place so a unit can change them):
/// * the day of admission is Day 1;
/// * the day of surgery is POD 0.

/// Whole calendar days from [from] to [to] (negative when [to] is earlier).
int calendarDaysBetween(DateTime from, DateTime to) {
  final a = DateTime.utc(from.year, from.month, from.day);
  final b = DateTime.utc(to.year, to.month, to.day);
  return b.difference(a).inDays;
}

/// Day 1 on the day of admission, Day 2 the next calendar day, and so on.
int hospitalDay(DateTime admittedAt, DateTime now) {
  final d = calendarDaysBetween(admittedAt.toLocal(), now) + 1;
  return d < 1 ? 1 : d;
}

/// POD 0 on the day of surgery; null without a surgery date or before it.
int? postOpDay(DateTime? operatedOn, DateTime now) {
  if (operatedOn == null) return null;
  final d = calendarDaysBetween(operatedOn, now);
  return d < 0 ? null : d;
}

/// "Day 5" and, after surgery, "POD 2" — for admitted patients only.
({String day, String? pod})? stayBadges(Patient p, DateTime now) {
  if (!p.isActive) return null;
  final pod = postOpDay(p.operatedOn, now);
  return (day: 'Day ${hospitalDay(p.admittedAt, now)}', pod: pod == null ? null : 'POD $pod');
}

/// Admitted with a planned discharge of today or earlier.
bool isDischargeDue(Patient p, DateTime now) {
  final planned = p.expectedDischargeOn;
  return p.isActive && planned != null && calendarDaysBetween(planned, now) >= 0;
}

/// "Today", "Tomorrow", "Yesterday" or the number of days, for a planned day.
String relativeDayLabel(DateTime day, DateTime now) => switch (calendarDaysBetween(now, day)) {
      0 => 'Today',
      1 => 'Tomorrow',
      -1 => 'Yesterday',
      final n when n > 0 => 'In $n days',
      final n => '${-n} days ago',
    };

/// Age in days for sorting youngest first (birth time when known).
double ageInDays(Patient p, DateTime now) {
  if (p.bornAt != null) return now.difference(p.bornAt!).inMinutes / (60 * 24);
  return switch (p.ageUnit) {
    AgeUnit.days => p.age.toDouble(),
    AgeUnit.months => p.age * 30.4375,
    AgeUnit.years => p.age * 365.25,
  };
}
