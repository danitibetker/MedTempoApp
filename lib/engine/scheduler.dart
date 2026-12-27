/// MedTempo Intelligent Medication Scheduling Engine (Dart port of scheduler.js v2.0.0).
/// Independent CSP solver: no UI, no DB, no notifications, no LLM, deterministic.
/// Only applies constraints entered and verified by the user with a doctor/pharmacist.
/// Hard constraints are never violated for optimization. Missing medical
/// information is treated as missing — never as proof of safety.
/// Algorithm: backtracking + MRV + arc-consistency propagation + branch-and-bound
/// over weighted soft constraints. "Optimal" only when search space exhausted.
library;

const String engineVersion = '2.0.0';
const Map<String, double> defaultWeights = {
  'distinctTimes': 100,
  'grouping': 60,
  'change': 2,
  'routineFit': 1,
};
const Map<String, String> mealHe = {
  'breakfast': 'ארוחת הבוקר',
  'lunch': 'ארוחת הצהריים',
  'dinner': 'ארוחת הערב',
};

int? parseTime(dynamic t) {
  if (t is num) return t.round();
  if (t == null) return null;
  final s = t.toString();
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(s);
  if (m == null) return null;
  final h = int.parse(m.group(1)!), min = int.parse(m.group(2)!);
  if (h > 23 || min > 59) return null;
  return h * 60 + min;
}

String fmtTime(int min) {
  final v = ((min % 1440) + 1440) % 1440;
  return '${(v ~/ 60).toString().padLeft(2, '0')}:${(v % 60).toString().padLeft(2, '0')}';
}

String dateKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime asDate(dynamic d) {
  if (d is DateTime) return DateTime(d.year, d.month, d.day);
  if (d is String) {
    final p = d.split('-').map(int.parse).toList();
    return DateTime(p[0], p[1], p[2]);
  }
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

/// JS getDay(): 0=Sunday..6=Saturday. Dart weekday: 1=Mon..7=Sun.
int jsDay(DateTime d) => d.weekday % 7;

Map<String, dynamic> routineFor(Map<String, dynamic>? routine, DateTime date) {
  final base = <String, dynamic>{
    'wake': '07:00', 'breakfast': '08:00', 'lunch': '13:00',
    'dinner': '19:00', 'sleep': '22:30',
    ...?routine,
  };
  final weekendDays = (routine?['weekendDays'] as List?) ?? [5, 6];
  if (weekendDays.contains(jsDay(date)) && routine?['weekend'] is Map) {
    base.addAll(Map<String, dynamic>.from(routine!['weekend'] as Map));
  }
  return base;
}

bool medActiveOn(Map<String, dynamic> med, DateTime date) {
  if (med['enabled'] == false) return false;
  final k = dateKey(date);
  if (med['startDate'] != null && k.compareTo(med['startDate'].toString()) < 0) return false;
  if (med['endDate'] != null && k.compareTo(med['endDate'].toString()) > 0) return false;
  final days = med['days'] as List?;
  if (days != null && days.isNotEmpty && !days.contains(jsDay(date))) return false;
  return true;
}

int doseCount(Map<String, dynamic> med) {
  final d = (med['dosesPerDay'] as num?)?.toInt() ?? 0;
  if (d > 0) return d;
  final times = med['times'] as List?;
  if (times != null && times.isNotEmpty) return times.length;
  final meals = med['meals'] as List?;
  if (meals != null && meals.isNotEmpty) return meals.length;
  return 1;
}

List<int> _range(int lo, int hi, int res) {
  final out = <int>[];
  for (var t = (lo / res).ceil() * res; t <= hi; t += res) {
    if (t >= 0 && t < 1440) out.add(t);
  }
  return out;
}

class DoseVar {
  DoseVar(this.id, this.medId, this.name, this.index, this.domain, this.anchor,
      this.existing, this.taken, this.why, this.dosage, this.dose);
  final String id, medId, name;
  final int index;
  List<int> domain;
  final int? anchor;
  final int? existing;
  final bool taken;
  List<String> why;
  final String dosage, dose;
}

class BinaryConstraint {
  BinaryConstraint(this.a, this.b, this.kind, this.label,
      {this.minutes = 0, this.min = 0, this.max = 0});
  final String a, b, kind, label;
  final int minutes, min, max;
}

class Model {
  Model(this.vars, this.binary, this.problems, this.routine, this.date,
      this.meds, this.byId, this.res);
  final List<DoseVar> vars;
  final List<BinaryConstraint> binary;
  final List<Map<String, dynamic>> problems;
  final Map<String, dynamic> routine;
  final DateTime date;
  final List<Map<String, dynamic>> meds;
  final Map<String, Map<String, dynamic>> byId;
  final int res;
}

Model buildModel(Map<String, dynamic> input) {
  final date = asDate(input['date']);
  final routine = routineFor(
      input['routine'] == null ? null : Map<String, dynamic>.from(input['routine'] as Map), date);
  final opts = (input['options'] as Map?) ?? {};
  var res = ((opts['resolutionMin'] as num?) ?? 5).toInt();
  if (res < 1) res = 1;
  final wake = parseTime(routine['wake']);
  final sleep = parseTime(routine['sleep']);
  final problems = <Map<String, dynamic>>[];
  final meds = ((input['meds'] as List?) ?? [])
      .map((e) => Map<String, dynamic>.from(e as Map))
      .where((m) => medActiveOn(m, date))
      .toList();
  final byId = {for (final m in meds) m['id'].toString(): m};
  final taken = <String, int?>{};
  for (final d in (input['takenDoses'] as List?) ?? []) {
    final dm = Map<String, dynamic>.from(d as Map);
    taken['${dm['medId']}#${dm['index'] ?? 0}'] =
        parseTime(dm['minutes'] ?? dm['time']);
  }
  final existing = <String, int?>{};
  final exList = ((input['existingSchedule'] as Map?)?['doses'] as List?) ??
      (input['existingDoses'] as List?) ?? [];
  for (final d in exList) {
    final dm = Map<String, dynamic>.from(d as Map);
    existing['${dm['medId']}#${dm['index'] ?? 0}'] =
        parseTime(dm['minutes'] ?? dm['time']);
  }

  final vars = <DoseVar>[];
  for (final med in meds) {
    final count = doseCount(med);
    final mealsList = (med['meals'] as List?)?.map((e) => e.toString()).toList();
    final meals = (mealsList != null && mealsList.isNotEmpty)
        ? mealsList
        : [(med['meal'] ?? 'breakfast').toString()];
    final off = ((med['foodOffsetMin'] as num?) ?? 0).toInt();
    if (med['foodRelation'] == 'empty' && !(off > 0)) {
      problems.add({
        'type': 'missing-verified-offset', 'medId': med['id'], 'hard': true,
        'message': '״${med['name']}״: הוגדר ״על קיבה ריקה״ בלי מרווח מאומת. המערכת לא מנחשת את משמעות ההנחיה — יש להגדיר מרווח לפי הוראת רופא/רוקח.',
      });
    }
    for (var i = 0; i < count; i++) {
      List<int>? domain;
      int? anchor;
      var why = <String>[];
      final times = (med['times'] as List?);
      final fixed = (times != null && times.length == count) ? parseTime(times[i]) : null;
      if (fixed != null) {
        domain = [fixed]; anchor = fixed;
        why.add('שעת נטילה קבועה שהוגדרה: ${fmtTime(fixed)}');
      } else if (med['timing'] == 'wake' && wake != null && i == 0) {
        anchor = wake + (((med['timingOffsetMin'] as num?) ?? 0).toInt());
        domain = [anchor];
        why.add('לאחר היקיצה (${fmtTime(wake)})${med['timingOffsetMin'] != null ? ' בתוספת ${med['timingOffsetMin']} דקות' : ''}');
      } else if (med['timing'] == 'sleep' && sleep != null && i == count - 1) {
        anchor = sleep - (((med['timingOffsetMin'] as num?) ?? 0).toInt());
        domain = [anchor];
        why.add('לפני השינה (${fmtTime(sleep)})${med['timingOffsetMin'] != null ? ' פחות ${med['timingOffsetMin']} דקות' : ''}');
      } else if (med['foodRelation'] != null &&
          med['foodRelation'] != 'none' &&
          !(med['foodRelation'] == 'empty' && !(off > 0))) {
        final meal = meals[i < meals.length ? i : meals.length - 1];
        final mt = parseTime(routine[meal]);
        if (mt != null) {
          if (med['foodRelation'] == 'with') {
            domain = [mt]; anchor = mt;
            why.add('עם ${mealHe[meal]} בשעה ${fmtTime(mt)}');
          } else if (med['foodRelation'] == 'before' || med['foodRelation'] == 'empty') {
            anchor = mt - off;
            domain = _range(anchor - 60, anchor, res);
            why.add('${med['foodRelation'] == 'empty' ? 'על קיבה ריקה, ' : ''}$off דקות לפני ${mealHe[meal]} (${fmtTime(mt)})');
          } else if (med['foodRelation'] == 'after') {
            anchor = mt + off;
            domain = _range(anchor, anchor + 60, res);
            why.add('$off דקות אחרי ${mealHe[meal]} (${fmtTime(mt)})');
          }
        }
      }
      if (domain == null) {
        final lo = wake ?? 0, hi = sleep ?? 1439;
        domain = _range(lo, hi, res);
        anchor = null;
        why.add('בשעות הערות (${fmtTime(lo)}–${fmtTime(hi)}), בלי שעה קבועה שהוגדרה');
      }
      final ws = parseTime(med['windowStart']), we = parseTime(med['windowEnd']);
      if (ws != null && we != null) {
        domain = domain.where((t) => t >= ws && t <= we).toList();
        why.add('בתוך החלון המותר ${fmtTime(ws)}–${fmtTime(we)}');
      }
      final key = '${med['id']}#$i';
      final isTaken = taken.containsKey(key) && taken[key] != null;
      if (isTaken) {
        domain = [taken[key]!];
        why = ['מנה שכבר נלקחה בשעה ${fmtTime(taken[key]!)} — לא משנים מנות שנלקחו'];
      }
      domain = domain.map((t) => ((t % 1440) + 1440) % 1440).toSet().toList()..sort();
      if (domain.isEmpty) {
        problems.add({
          'type': 'empty-domain', 'medId': med['id'], 'hard': true,
          'message': '״${med['name']}״ מנה ${i + 1}: אין שעה אפשרית המקיימת את האילוצים שהוגדרו (חלון/אוכל/סדר יום).',
        });
      }
      vars.add(DoseVar(
        key, med['id'].toString(), med['name'].toString(), i, domain, anchor,
        existing[key], isTaken, why,
        (med['dosage'] ?? '').toString(),
        [med['quantity'], med['unit']].where((e) => e != null && e.toString().isNotEmpty).join(' '),
      ));
    }
  }

  final binary = <BinaryConstraint>[];
  List<DoseVar> varsOf(String id) => vars.where((v) => v.medId == id).toList();
  for (final med in meds) {
    final vs = varsOf(med['id'].toString());
    for (var i = 1; i < vs.length; i++) {
      final every = (med['everyHours'] as num?)?.toDouble();
      final min = every != null ? (every * 60).round() : (((med['minIntervalMin'] as num?) ?? 0).toInt());
      final max = every != null ? (every * 60).round() : (((med['maxIntervalMin'] as num?) ?? 0).toInt());
      if (min != 0 || max != 0) {
        binary.add(BinaryConstraint(vs[i - 1].id, vs[i].id, 'interval',
            'מרווח בין מנות ״${med['name']}״', min: min, max: max));
      } else {
        binary.add(BinaryConstraint(vs[i - 1].id, vs[i].id, 'order-strict',
            'סדר מנות ״${med['name']}״'));
      }
    }
  }
  for (final cRaw in (input['constraints'] as List?) ?? []) {
    final c = Map<String, dynamic>.from(cRaw as Map);
    final aId = c['a'].toString(), bId = c['b'].toString();
    final A = varsOf(aId), B = varsOf(bId);
    if (A.isEmpty || B.isEmpty) continue;
    final nameA = byId[aId]?['name'] ?? aId;
    final nameB = byId[bId]?['name'] ?? bId;
    if (c['type'] == 'together' && c['verified'] != true) {
      problems.add({
        'type': 'unverified-together', 'hard': true,
        'message': '״$nameA״ ו״$nameB״ סומנו לנטילה יחד בלי אימות מפורש. המערכת לא מקבצת תרופות בלי מקור מאומת.',
      });
      continue;
    }
    for (final a in A) {
      for (final b in B) {
        if (c['type'] == 'separation') {
          binary.add(BinaryConstraint(a.id, b.id, 'separation',
              'הפרדה של ${c['minutes'] ?? 0} דקות בין ״$nameA״ ל״$nameB״',
              minutes: ((c['minutes'] as num?) ?? 0).toInt()));
        } else if (c['type'] == 'notSameWindow') {
          binary.add(BinaryConstraint(a.id, b.id, 'separation',
              'לא באותו חלון זמן: ״$nameA״ ו״$nameB״',
              minutes: ((c['minutes'] as num?) ?? 60).toInt()));
        } else if (c['type'] == 'before') {
          binary.add(BinaryConstraint(a.id, b.id, 'before', '״$nameA״ לפני ״$nameB״'));
        } else if (c['type'] == 'after') {
          binary.add(BinaryConstraint(b.id, a.id, 'before', '״$nameA״ אחרי ״$nameB״'));
        }
      }
    }
  }
  final cycle = _findCycle(binary.where((c) => c.kind == 'before').toList());
  if (cycle != null) {
    problems.add({
      'type': 'cyclic-dependency', 'hard': true,
      'message': 'תלות מעגלית בלתי פתירה בסדר הנטילה: ${cycle.map((id) {
        final v = vars.where((x) => x.id == id);
        return v.isEmpty ? id : '״${v.first.name}״';
      }).join(' ← ')}. יש לבדוק את האילוצים מול רופא/רוקח.',
    });
  }
  return Model(vars, binary, problems, routine, date, meds, byId, res);
}

List<String>? _findCycle(List<BinaryConstraint> edges) {
  final adj = <String, List<String>>{};
  for (final e in edges) {
    (adj[e.a] ??= []).add(e.b);
  }
  final state = <String, int>{};
  final stack = <String>[];
  List<String>? dfs(String n) {
    state[n] = 1;
    stack.add(n);
    for (final m in adj[n] ?? []) {
      if (state[m] == 1) return [...stack.sublist(stack.indexOf(m)), m];
      if (state[m] == null) {
        final r = dfs(m);
        if (r != null) return r;
      }
    }
    stack.removeLast();
    state[n] = 2;
    return null;
  }

  for (final n in adj.keys) {
    if (state[n] == null) {
      final r = dfs(n);
      if (r != null) return r;
    }
  }
  return null;
}

bool pairOk(BinaryConstraint c, int ta, int tb) {
  switch (c.kind) {
    case 'separation':
      return (ta - tb).abs() >= c.minutes;
    case 'before':
    case 'order-strict':
      return tb > ta;
    case 'interval':
      final g = tb - ta;
      return (c.min == 0 || g >= c.min) && (c.max == 0 || g <= c.max);
    default:
      return true;
  }
}

Map<String, dynamic> solve(Map<String, dynamic> input) {
  final sw = Stopwatch()..start();
  final opts = (input['options'] as Map?) ?? {};
  var timeoutMs = ((opts['timeoutMs'] as num?) ?? 1500).toInt();
  if (timeoutMs < 10) timeoutMs = 10;
  final weights = <String, double>{
    ...defaultWeights,
    ...((input['weights'] as Map?) ?? {})
        .map((k, v) => MapEntry(k.toString(), (v as num).toDouble())),
  };
  Map<String, dynamic> base() => {
        'engineVersion': engineVersion,
        'inputVersion': input['inputVersion'],
        'schedule': <dynamic>[],
        'satisfiedConstraints': <dynamic>[],
        'violatedConstraints': <dynamic>[],
        'conflicts': <dynamic>[],
        'optimizationScore': null,
        'explanations': <dynamic>[],
        'calculationDurationMs': sw.elapsedMilliseconds,
      };
  try {
    if (input['meds'] is! List) {
      return base()
        ..['status'] = 'Invalid Input'
        ..['conflicts'] = [
          {'type': 'invalid-input', 'message': 'קלט לא תקין: חסרה רשימת תרופות.'}
        ];
    }
    final model = buildModel(input);
    final vars = model.vars, binary = model.binary;
    final blocking = model.problems.where((p) => p['hard'] == true).toList();
    if (blocking.isNotEmpty) {
      return base()
        ..['status'] = 'Infeasible'
        ..['conflicts'] = blocking
        ..['violatedConstraints'] = blocking.map((p) => p['message']).toList()
        ..['date'] = dateKey(model.date);
    }
    if (vars.isEmpty) {
      return base()
        ..['status'] = 'Optimal'
        ..['optimizationScore'] = 0
        ..['date'] = dateKey(model.date);
    }
    final togetherPairs = ((input['constraints'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .where((c) => c['type'] == 'together' && c['verified'] == true)
        .toList();

    double softCost(Map<String, int> assign) {
      final times = <int>{};
      var cost = 0.0;
      for (final v in vars) {
        final t = assign[v.id];
        if (t == null) continue;
        times.add(t);
        if (v.existing != null) cost += weights['change']! * (t - v.existing!).abs() / model.res;
        if (v.anchor != null) cost += weights['routineFit']! * (t - v.anchor!).abs() / model.res;
      }
      cost += weights['distinctTimes']! * times.length;
      for (final c in togetherPairs) {
        final A = vars.where((v) => v.medId == c['a'].toString() && assign[v.id] != null);
        final B = vars.where((v) => v.medId == c['b'].toString() && assign[v.id] != null);
        for (final a in A) {
          for (final b in B) {
            if (assign[a.id] == assign[b.id]) cost -= weights['grouping']!;
          }
        }
      }
      return cost;
    }

    double lowerBound(Map<String, int> assign, Map<String, List<int>> domains) {
      final times = <int>{};
      var cost = 0.0;
      for (final v in vars) {
        final t = assign[v.id];
        if (t != null) {
          times.add(t);
          if (v.existing != null) cost += weights['change']! * (t - v.existing!).abs() / model.res;
          if (v.anchor != null) cost += weights['routineFit']! * (t - v.anchor!).abs() / model.res;
        } else {
          var m = double.infinity;
          for (final t2 in domains[v.id]!) {
            var c = 0.0;
            if (v.existing != null) c += weights['change']! * (t2 - v.existing!).abs() / model.res;
            if (v.anchor != null) c += weights['routineFit']! * (t2 - v.anchor!).abs() / model.res;
            if (c < m) m = c;
          }
          if (m != double.infinity) cost += m;
        }
      }
      final un = vars.where((v) =>
          assign[v.id] == null && !domains[v.id]!.any(times.contains)).toList();
      final chosen = <DoseVar>[];
      for (final v in un) {
        final set = domains[v.id]!.toSet();
        if (chosen.every((u) => !domains[u.id]!.any(set.contains))) chosen.add(v);
      }
      cost += weights['distinctTimes']! * (times.length + chosen.length);
      for (final _ in togetherPairs) {
        cost -= weights['grouping']!;
      }
      return cost;
    }

    Map<String, int>? best;
    var bestCost = double.infinity;
    var nodes = 0;
    var timedOut = false;
    final deadlineMs = timeoutMs;

    bool supported(BinaryConstraint c, int tx, List<int> domY, bool flip) {
      if (domY.isEmpty) return false;
      final lo = domY.first, hi = domY.last;
      switch (c.kind) {
        case 'separation':
          return lo <= tx - c.minutes || hi >= tx + c.minutes;
        case 'before':
        case 'order-strict':
          return flip ? lo < tx : hi > tx;
        case 'interval':
          final a = flip ? tx - (c.max == 0 ? 1440 : c.max) : tx + c.min;
          final b = flip ? tx - c.min : tx + (c.max == 0 ? 1440 : c.max);
          var l = 0, r = domY.length - 1;
          while (l <= r) {
            final m = (l + r) >> 1;
            if (domY[m] < a) {
              l = m + 1;
            } else {
              r = m - 1;
            }
          }
          return l < domY.length && domY[l] <= b;
        default:
          return true;
      }
    }

    Map<String, List<int>>? propagate(
        Map<String, List<int>> domains, Map<String, int> assign) {
      final dom = <String, List<int>>{
        for (final v in vars)
          v.id: assign[v.id] != null ? [assign[v.id]!] : List.of(domains[v.id]!)
      };
      for (final c in binary) {
        if (assign[c.a] != null && assign[c.b] != null &&
            !pairOk(c, assign[c.a]!, assign[c.b]!)) {
          return null;
        }
      }
      var changed = true, guard = 0;
      while (changed && guard++ < 50) {
        changed = false;
        for (final c in binary) {
          for (final (x, y, flip) in [(c.a, c.b, false), (c.b, c.a, true)]) {
            if (assign[x] != null) continue;
            final before = dom[x]!.length;
            dom[x] = dom[x]!.where((tx) => supported(c, tx, dom[y]!, flip)).toList();
            if (dom[x]!.isEmpty) return null;
            if (dom[x]!.length != before) changed = true;
          }
        }
      }
      return dom;
    }

    List<int> valueOrder(DoseVar v, List<int> dom, Map<String, int> assign) {
      final used = assign.values.toSet();
      double score(int t) => (
          (v.existing != null && t == v.existing ? -10000 : 0) +
          (used.contains(t) ? -5000 : 0) +
          (v.anchor != null ? (t - v.anchor!).abs() : 0) +
          (v.existing != null ? (t - v.existing!).abs() : 0)).toDouble();
      return List.of(dom)
        ..sort((x, y) {
          final d = score(x).compareTo(score(y));
          return d != 0 ? d : x.compareTo(y);
        });
    }

    void search(Map<String, List<int>> domains, Map<String, int> assign, int assignedCount) {
      if (timedOut) return;
      if ((++nodes & 255) == 0 && sw.elapsedMilliseconds > deadlineMs) {
        timedOut = true;
        return;
      }
      if (assignedCount == vars.length) {
        final cost = softCost(assign);
        if (cost < bestCost) {
          bestCost = cost;
          best = Map.of(assign);
        }
        return;
      }
      if (best != null && lowerBound(assign, domains) >= bestCost) return;
      DoseVar? pick;
      for (final v in vars) {
        if (assign[v.id] != null) continue;
        if (pick == null ||
            domains[v.id]!.length < domains[pick.id]!.length ||
            (domains[v.id]!.length == domains[pick.id]!.length &&
                v.id.compareTo(pick.id) < 0)) {
          pick = v;
        }
      }
      for (final t in valueOrder(pick!, domains[pick.id]!, assign)) {
        if (timedOut) return;
        if (sw.elapsedMilliseconds > deadlineMs) {
          timedOut = true;
          return;
        }
        assign[pick.id] = t;
        final next = propagate(domains, assign);
        if (next != null) search(next, assign, assignedCount + 1);
        assign.remove(pick.id);
      }
    }

    final initDomains = {for (final v in vars) v.id: List.of(v.domain)};
    final propagated = propagate(initDomains, {});
    bool exhausted;
    if (propagated == null) {
      exhausted = true;
    } else {
      search(propagated, {}, 0);
      exhausted = !timedOut;
    }

    if (best == null) {
      final conflicts = _explainInfeasible(model);
      return base()
        ..['status'] = timedOut ? 'Timeout' : 'Infeasible'
        ..['conflicts'] = conflicts
        ..['violatedConstraints'] = conflicts.map((c) => c['message']).toList()
        ..['nodes'] = nodes
        ..['date'] = dateKey(model.date);
    }
    final schedule = vars.map((v) {
      final t = best![v.id]!;
      return <String, dynamic>{
        'id': '${v.medId}@${dateKey(model.date)}T${fmtTime(t)}',
        'medId': v.medId,
        'name': v.name,
        'index': v.index,
        'minutes': t,
        'time': fmtTime(t),
        'dosage': v.dosage,
        'dose': v.dose,
        'taken': v.taken,
        'explanation': _explainDose(v, t, model, input),
      };
    }).toList()
      ..sort((a, b) {
        final d = (a['minutes'] as int).compareTo(b['minutes'] as int);
        return d != 0 ? d : (a['name'] as String).compareTo(b['name'] as String);
      });
    return base()
      ..['status'] = exhausted ? 'Optimal' : 'Feasible'
      ..['schedule'] = schedule
      ..['satisfiedConstraints'] = binary.map((c) => c.label).toSet().toList()
      ..['optimizationScore'] = (bestCost * 100).round() / 100
      ..['distinctTimes'] = schedule.map((d) => d['minutes']).toSet().length
      ..['explanations'] =
          schedule.map((d) => {'doseId': d['id'], 'text': d['explanation']}).toList()
      ..['nodes'] = nodes
      ..['date'] = dateKey(model.date)
      ..['weights'] = weights;
  } catch (e) {
    return base()
      ..['status'] = 'Internal Error'
      ..['conflicts'] = [
        {'type': 'internal-error', 'message': 'תקלה פנימית במנוע התזמון. לא הופק לוח. ($e)'}
      ];
  }
}

String _explainDose(DoseVar v, int t, Model model, Map<String, dynamic> input) {
  final parts = ['״${v.name}״ שובצה בשעה ${fmtTime(t)} מכיוון ש${v.why.join(', ו')}.'];
  for (final cRaw in (input['constraints'] as List?) ?? []) {
    final c = Map<String, dynamic>.from(cRaw as Map);
    if (c['a'].toString() != v.medId && c['b'].toString() != v.medId) continue;
    final other = model.byId[c['a'].toString() == v.medId ? c['b'].toString() : c['a'].toString()];
    if (other == null) continue;
    if (c['type'] == 'separation') {
      parts.add('נשמרה הפרדה של ${c['minutes']} דקות מ״${other['name']}״ כפי שהוגדר ואומת.');
    }
    if (c['type'] == 'notSameWindow') {
      parts.add('לא שובצה באותו חלון זמן עם ״${other['name']}״ כפי שהוגדר.');
    }
    if (c['type'] == 'before' && c['a'].toString() == v.medId) {
      parts.add('שובצה לפני ״${other['name']}״ כפי שהוגדר.');
    }
    if (c['type'] == 'after' && c['a'].toString() == v.medId) {
      parts.add('שובצה אחרי ״${other['name']}״ כפי שהוגדר.');
    }
    if (c['type'] == 'together' && c['verified'] == true) {
      parts.add('ניתן ליטול יחד עם ״${other['name']}״ — אומת במפורש.');
    }
  }
  return parts.join(' ');
}

List<Map<String, dynamic>> _explainInfeasible(Model model) {
  final out = <Map<String, dynamic>>[];
  for (final c in model.binary) {
    final aVars = model.vars.where((v) => v.id == c.a);
    final bVars = model.vars.where((v) => v.id == c.b);
    if (aVars.isEmpty || bVars.isEmpty) continue;
    final A = aVars.first, B = bVars.first;
    final any = A.domain.any((ta) => B.domain.any((tb) => pairOk(c, ta, tb)));
    if (!any) {
      out.add({
        'type': 'conflict-pair',
        'message': 'אין פתרון תקין: האילוץ ״${c.label}״ לא יכול להתקיים יחד עם שעות הנטילה האפשריות של ״${A.name}״ ו״${B.name}״. המערכת לא בוחרת איזה אילוץ רפואי להפר — נדרשת בדיקה מול רופא/רוקח.',
      });
    }
  }
  if (out.isEmpty) {
    out.add({
      'type': 'infeasible',
      'message': 'לא נמצא לוח המקיים את כל האילוצים המחייבים שהוגדרו. המערכת לא הפרה אף אילוץ רפואי — יש לבדוק את האילוצים מול רופא/רוקח.',
    });
  }
  return out;
}

/// What-if simulation: solve a modified copy; active schedule untouched.
Map<String, dynamic> simulate(Map<String, dynamic> input, Map<String, dynamic> changes) {
  final copy = Map<String, dynamic>.from(input);
  copy['meds'] = List.of((input['meds'] as List?) ?? []);
  if (changes['routine'] != null) {
    copy['routine'] = {
      ...((input['routine'] as Map?) ?? {}),
      ...(changes['routine'] as Map),
    };
  }
  if (changes['addMed'] != null) copy['meds'] = [...copy['meds'] as List, changes['addMed']];
  if (changes['removeMedId'] != null) {
    copy['meds'] = (copy['meds'] as List)
        .where((m) => (m as Map)['id'].toString() != changes['removeMedId'].toString())
        .toList();
  }
  if (changes['weights'] != null) copy['weights'] = changes['weights'];
  final result = solve(copy);
  result['simulation'] = true;
  return result;
}
