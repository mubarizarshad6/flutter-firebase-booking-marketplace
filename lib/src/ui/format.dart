import 'package:intl/intl.dart';
import 'package:timezone/timezone.dart' as tz;

/// Dates and times are shown in the pro's zone: that is where the job happens.
tz.TZDateTime local(DateTime utc, String timeZone) => tz.TZDateTime.from(utc, tz.getLocation(timeZone));

String timeOf(DateTime utc, String timeZone) => DateFormat('h:mm a', 'en_US').format(local(utc, timeZone));

String dayOf(DateTime utc, String timeZone) => DateFormat('EEE, MMM d', 'en_US').format(local(utc, timeZone));

String longDayOf(DateTime utc, String timeZone) => DateFormat('EEEE, MMMM d', 'en_US').format(local(utc, timeZone));

String whenOf(DateTime start, DateTime end, String timeZone) =>
    '${dayOf(start, timeZone)}, ${timeOf(start, timeZone)} – ${timeOf(end, timeZone)}';

/// "CST", "EDT": shown next to times so nobody misreads the zone.
String zoneAbbreviation(DateTime utc, String timeZone) => local(utc, timeZone).timeZoneName;

String duration(int minutes) {
  if (minutes < 60) return '$minutes min';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return m == 0 ? '$h h' : '$h h $m min';
}

String relative(DateTime utc, DateTime now) {
  final diff = now.difference(utc);
  if (diff.inMinutes < 1) return 'now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  return DateFormat('MMM d', 'en_US').format(utc.toLocal());
}
