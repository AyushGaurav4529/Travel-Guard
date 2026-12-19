String hhmm(int minutes) {
  final m = minutes % 1440;
  return '${(m ~/ 60).toString().padLeft(2, '0')}:'
      '${(m % 60).toString().padLeft(2, '0')}';
}

String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

class Stop {
  const Stop({
    required this.name,
    required this.startMin,
    required this.durationMin,
    this.indoor = false,
    this.fixed = false,
    this.notes = '',
  });

  factory Stop.fromJson(Map<String, dynamic> j) => Stop(
        name: j['name'] as String,
        startMin: j['start_min'] as int,
        durationMin: j['duration_min'] as int,
        indoor: j['indoor'] as bool? ?? false,
        fixed: j['fixed'] as bool? ?? false,
        notes: j['notes'] as String? ?? '',
      );

  final String name;
  final int startMin;
  final int durationMin;
  final bool indoor;
  final bool fixed;
  final String notes;

  Map<String, dynamic> toJson() => {
        'name': name,
        'start_min': startMin,
        'duration_min': durationMin,
        'indoor': indoor,
        'fixed': fixed,
        'notes': notes,
      };

  String get timeRange => '${hhmm(startMin)} to ${hhmm(startMin + durationMin)}';
}

List<Stop> stopsFrom(dynamic list) => (list as List)
    .map((e) => Stop.fromJson(e as Map<String, dynamic>))
    .toList();

class Trip {
  const Trip({
    required this.id,
    required this.title,
    required this.city,
    required this.date,
    required this.stops,
    required this.version,
    this.groupName = '',
  });

  factory Trip.fromJson(Map<String, dynamic> j) => Trip(
        id: j['id'] as int,
        title: j['title'] as String,
        city: j['city'] as String,
        date: j['trip_date'] as String,
        stops: stopsFrom(j['stops']),
        version: j['version'] as int,
        groupName: j['group_name'] as String? ?? '',
      );

  final int id;
  final String title;
  final String city;
  final String date;
  final List<Stop> stops;
  final int version;
  final String groupName;
}
