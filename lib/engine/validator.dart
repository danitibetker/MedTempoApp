/// MedTempo independent schedule validator (Dart port of validator.js).
/// Re-derives every hard constraint from raw input instead of reusing solver
/// internals, so a solver bug cannot validate itself.
library;

int? _pt(dynamic t) {
  if (t is num) return t.round();
  if (t == null) return null;
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(t.toString());
  if (m == null) return null;
  final h = int.parse(m.group(1)!), min = int.parse(m.group(2)!);
  return (h > 23 || min > 59) ? null : h * 60 + min;
}

String _fm(int min) {
  final v = ((min % 1440) + 1440) % 1440;
  return '${(v ~/ 60).toString().padLeft(2, '0')}:${(v % 60).toString().padLeft(2, '0')}';
}

String _dk(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

Map<String, dynamic> validateSchedule(
    Map<String, dynamic> input, List<Map<String, dynamic>> schedule) {
  final violations = <String>[];
  final satisfied = <String>[];
  final dateRaw = input['date'];
  final DateTime date;
  if (dateRaw is DateTime) {
    date = DateTime(dateRaw.year, dateRaw.month, dateRaw.day);
  } else if (dateRaw is String) {
    final p = dateRaw.split('-').map(int.parse).toList();
    date = DateTime(p[0], p[1], p[2]);
  } else {
    final n = DateTime.now();
    date = DateTime(n.year, n.month, n.day);
  }
  final jsDay = date.weekday % 7;
  final routine = <String, dynamic>{
    'wake': '07:00', 'breakfast': '08:00', 'lunch': '13:00',
    'dinner': '19:00', 'sleep': '22:30',
    ...((input['routine'] as Map?) ?? {}),
  };
  final weekendDays = ((input['routine'] as Map?)?['weekendDays'] as List?) ?? [5, 6];
  if (weekendDays.contains(jsDay) && (input['routine'] as Map?)?['weekend'] is Map) {
    routine.addAll(Map<String, dynamic>.from(
        (input['routine'] as Map)['weekend'] as Map));
  }
  final byMed = <String, List<Map<String, dynamic>>>{};
  for (final d in schedule) {
    (byMed[d['medId'].toString()] ??= []).add(d);
  }
  final allMeds = ((input['meds'] as List?) ?? [])
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();
  final active = allMeds.where((m) {
    if (m['enabled'] == false) return false;
    final k = _dk(date);
    if (m['startDate'] != null && k.compareTo(m['startDate'].toString()) < 0) return false;
    if (m['endDate'] != null && k.compareTo(m['endDate'].toString()) > 0) return false;
    final days = m['days'] as List?;
    if (days != null && days.isNotEmpty && !days.contains(jsDay)) return false;
    return true;
  }).toList();
  final wake = _pt(routine['wake']), sleep = _pt(routine['sleep']);

  for (final med in active) {
    final ds = List.of(byMed[med['id'].toString()] ?? [])
      ..sort((a, b) => ((a['index'] as num?) ?? 0).compareTo((b['index'] as num?) ?? 0));
    final times = med['times'] as List?;
    final mealsList = med['meals'] as List?;
    final expected = ((med['dosesPerDay'] as num?) ?? 0) > 0
        ? (med['dosesPerDay'] as num).floor()
        : (times != null && times.isNotEmpty
            ? times.length
            : (mealsList != null && mealsList.isNotEmpty ? mealsList.length : 1));
    if (ds.length != expected) {
      violations.add('״${med['name']}״: נדרשו $expected מנות, בלוח יש ${ds.length}.');
    } else {
      satisfied.add('מספר מנות ״${med['name']}״');
    }
    final meals = (mealsList != null && mealsList.isNotEmpty)
        ? mealsList.map((e) => e.toString()).toList()
        : [(med['meal'] ?? 'breakfast').toString()];
    final off = ((med['foodOffsetMin'] as num?) ?? 0).toInt();
    if (med['foodRelation'] == 'empty' && !(off > 0)) {
      violations.add('״${med['name']}״: ״על קיבה ריקה״ בלי מרווח מאומת — מידע חסר, הלוח לא תקין.');
    }
    for (var i = 0; i < ds.length; i++) {
      final d = ds[i];
      final t = d['minutes'] != null ? (d['minutes'] as num).round() : _pt(d['time']);
      if (t == null || t < 0 || t >= 1440) {
        violations.add('״${med['name']}״: שעה לא תקינה.');
        continue;
      }
      if (times != null && times.length == expected && _pt(times[i]) != t) {
        violations.add('״${med['name']}״ מנה ${i + 1} בשעה ${_fm(t)} במקום השעה הקבועה ${times[i]}.');
      }
      final ws = _pt(med['windowStart']), we = _pt(med['windowEnd']);
      if (ws != null && we != null && (t < ws || t > we)) {
        violations.add('״${med['name']}״ בשעה ${_fm(t)} מחוץ לחלון המותר ${med['windowStart']}–${med['windowEnd']}.');
      }
      if (med['timing'] == 'wake' && i == 0 && wake != null &&
          t != wake + (((med['timingOffsetMin'] as num?) ?? 0).toInt())) {
        violations.add('״${med['name']}״ אמורה להיות לאחר היקיצה, שובצה ב־${_fm(t)}.');
      }
      if (med['timing'] == 'sleep' && i == ds.length - 1 && sleep != null &&
          t != sleep - (((med['timingOffsetMin'] as num?) ?? 0).toInt())) {
        violations.add('״${med['name']}״ אמורה להיות לפני השינה, שובצה ב־${_fm(t)}.');
      }
      if (med['foodRelation'] != null && med['foodRelation'] != 'none' &&
          !(times != null && times.length == expected) &&
          med['timing'] != 'wake' && med['timing'] != 'sleep') {
        final mt = _pt(routine[meals[i < meals.length ? i : meals.length - 1]]);
        if (mt != null) {
          if (med['foodRelation'] == 'with' && t != mt) {
            violations.add('״${med['name']}״ אמורה להיות עם האוכל ב־${_fm(mt)}, שובצה ב־${_fm(t)}.');
          }
          if ((med['foodRelation'] == 'before' || med['foodRelation'] == 'empty') &&
              off > 0 && !(t <= mt - off && t >= mt - off - 60)) {
            violations.add('״${med['name']}״ אמורה להיות $off דקות לפני הארוחה (${_fm(mt)}), שובצה ב־${_fm(t)}.');
          }
          if (med['foodRelation'] == 'after' && !(t >= mt + off && t <= mt + off + 60)) {
            violations.add('״${med['name']}״ אמורה להיות $off דקות אחרי הארוחה (${_fm(mt)}), שובצה ב־${_fm(t)}.');
          }
        }
      }
      if (i > 0) {
        final prevD = ds[i - 1];
        final prev = prevD['minutes'] != null
            ? (prevD['minutes'] as num).round()
            : _pt(prevD['time']);
        if (prev != null) {
          final gap = t - prev;
          if (gap <= 0) violations.add('״${med['name']}״: מנות לא בסדר עולה.');
          final every = (med['everyHours'] as num?)?.toDouble();
          if (every != null && gap != (every * 60).round()) {
            violations.add('״${med['name']}״: מרווח $gap דקות במקום כל ${med['everyHours']} שעות.');
          }
          if (every == null && med['minIntervalMin'] != null &&
              gap < (med['minIntervalMin'] as num)) {
            violations.add('״${med['name']}״: מרווח $gap קטן מהמינימום ${med['minIntervalMin']}.');
          }
          if (every == null && med['maxIntervalMin'] != null &&
              gap > (med['maxIntervalMin'] as num)) {
            violations.add('״${med['name']}״: מרווח $gap גדול מהמקסימום ${med['maxIntervalMin']}.');
          }
        }
      }
    }
  }
  for (final d in schedule) {
    if (!active.any((m) => m['id'].toString() == d['medId'].toString())) {
      violations.add('מנה של תרופה לא פעילה/לא מוכרת: ״${d['name'] ?? d['medId']}״.');
    }
  }
  for (final tdRaw in (input['takenDoses'] as List?) ?? []) {
    final td = Map<String, dynamic>.from(tdRaw as Map);
    final found = schedule.where((d) =>
        d['medId'].toString() == td['medId'].toString() &&
        ((d['index'] as num?) ?? 0) == ((td['index'] as num?) ?? 0));
    final tt = td['minutes'] != null ? (td['minutes'] as num).round() : _pt(td['time']);
    if (found.isEmpty ||
        (found.first['minutes'] != null
                ? (found.first['minutes'] as num).round()
                : _pt(found.first['time'])) !=
            tt) {
      violations.add('מנה שכבר נלקחה שונתה או חסרה בלוח.');
    }
  }
  for (final cRaw in (input['constraints'] as List?) ?? []) {
    final c = Map<String, dynamic>.from(cRaw as Map);
    final A = byMed[c['a'].toString()] ?? [];
    final B = byMed[c['b'].toString()] ?? [];
    if (A.isEmpty || B.isEmpty) continue;
    String nameOf(String id) {
      final m = allMeds.where((x) => x['id'].toString() == id);
      return m.isEmpty ? id : m.first['name'].toString();
    }

    if (c['type'] == 'together' && c['verified'] != true) {
      violations.add('״${nameOf(c['a'].toString())}״ ו״${nameOf(c['b'].toString())}״ לנטילה יחד בלי אימות מפורש.');
      continue;
    }
    var ok = true;
    for (final a in A) {
      for (final b in B) {
        final ta = a['minutes'] != null ? (a['minutes'] as num).round() : _pt(a['time']);
        final tb = b['minutes'] != null ? (b['minutes'] as num).round() : _pt(b['time']);
        if (ta == null || tb == null) continue;
        if (c['type'] == 'separation' &&
            (ta - tb).abs() < ((c['minutes'] as num?) ?? 0)) ok = false;
        if (c['type'] == 'notSameWindow' &&
            (ta - tb).abs() < ((c['minutes'] as num?) ?? 60)) ok = false;
        if (c['type'] == 'before' && !(ta < tb)) ok = false;
        if (c['type'] == 'after' && !(ta > tb)) ok = false;
      }
    }
    if (!ok) {
      violations.add('אילוץ בין ״${nameOf(c['a'].toString())}״ ל״${nameOf(c['b'].toString())}״ (${c['type']}) הופר בלוח.');
    } else {
      satisfied.add('אילוץ ״${nameOf(c['a'].toString())}״–״${nameOf(c['b'].toString())}״');
    }
  }
  return {'valid': violations.isEmpty, 'violations': violations, 'satisfied': satisfied};
}
