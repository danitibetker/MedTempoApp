import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../data/store.dart';
import '../engine/scheduler.dart';
import '../engine/validator.dart';

/// Application state (ChangeNotifier — no external state library needed for a
/// single-user offline app; documented choice instead of Riverpod).
class AppState extends ChangeNotifier {
  AppState(this.store);
  final Store store;

  List<Map<String, dynamic>> meds = [];
  List<Map<String, dynamic>> constraints = [];
  Map<String, dynamic> routine = {
    'wake': '07:00', 'breakfast': '08:00', 'lunch': '13:00',
    'dinner': '19:00', 'sleep': '22:30',
    'weekend': {'wake': '08:00', 'breakfast': '09:00', 'lunch': '13:30', 'dinner': '19:30', 'sleep': '23:00'},
  };
  Map<String, dynamic> weights = Map.of(defaultWeights);
  Map<String, dynamic>? approved; // {date, doses, status, score, approvedAt, approvedBy}
  List<Map<String, dynamic>> versions = [];
  List<Map<String, dynamic>> history = [];
  Map<String, dynamic> settings = {
    'senior': false, 'locale': 'he', 'dark': false,
    'notifications': true, 'snoozeMin': 10, 'patientName': '',
  };
  Map<String, dynamic>? proposal;
  Map<String, dynamic>? proposalValidation;
  int inputVersion = 1;
  bool loaded = false;

  Future<void> load() async {
    final s = await store.loadState();
    if (s != null) {
      meds = _list(s['meds']);
      constraints = _list(s['constraints']);
      routine = Map<String, dynamic>.from((s['routine'] as Map?) ?? routine);
      weights = Map<String, dynamic>.from((s['weights'] as Map?) ?? weights);
      approved = s['approved'] == null
          ? null
          : Map<String, dynamic>.from(s['approved'] as Map);
      versions = _list(s['versions']);
      history = _list(s['history']);
      settings = {...settings, ...Map<String, dynamic>.from((s['settings'] as Map?) ?? {})};
      inputVersion = (s['inputVersion'] as num?)?.toInt() ?? 1;
    }
    loaded = true;
    notifyListeners();
  }

  List<Map<String, dynamic>> _list(dynamic v) => ((v as List?) ?? [])
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();

  Map<String, dynamic> toJson() => {
        'meds': meds, 'constraints': constraints, 'routine': routine,
        'weights': weights, 'approved': approved, 'versions': versions,
        'history': history, 'settings': settings, 'inputVersion': inputVersion,
      };

  Future<void> save() async {
    await store.saveState(toJson());
    notifyListeners();
  }

  String exportJson() => const JsonEncoder.withIndent('  ').convert(toJson());

  Future<bool> importJson(String text) async {
    try {
      final s = Map<String, dynamic>.from(jsonDecode(text) as Map);
      meds = _list(s['meds']);
      constraints = _list(s['constraints']);
      routine = Map<String, dynamic>.from((s['routine'] as Map?) ?? routine);
      approved = s['approved'] == null ? null : Map<String, dynamic>.from(s['approved'] as Map);
      history = _list(s['history']);
      inputVersion++;
      await save();
      return true;
    } catch (_) {
      return false;
    }
  }

  Map<String, dynamic> engineInput(DateTime date) {
    final todayKey = dateKey(date);
    final takenToday = history
        .where((h) => h['date'] == todayKey && h['status'] == 'taken')
        .map((h) => {
              'medId': h['medId'],
              'index': (h['index'] as num?)?.toInt() ?? 0,
              'time': h['time'],
            })
        .toList();
    return {
      'date': todayKey,
      'meds': meds,
      'constraints': constraints,
      'routine': routine,
      'weights': weights,
      'inputVersion': inputVersion,
      'takenDoses': takenToday,
      'existingDoses': approved == null
          ? []
          : _list(approved!['doses'])
              .map((d) => {'medId': d['medId'], 'index': d['index'], 'minutes': d['minutes']})
              .toList(),
    };
  }

  /// Compute a proposed schedule. Never activates it automatically.
  Map<String, dynamic> computeProposal(DateTime date) {
    final input = engineInput(date);
    proposal = solve(input);
    final sched = _list(proposal!['schedule']);
    proposalValidation = validateSchedule(input, sched);
    notifyListeners();
    return proposal!;
  }

  Map<String, dynamic> simulateWhatIf(DateTime date, Map<String, dynamic> changes) {
    final input = engineInput(date);
    final result = simulate(input, changes);
    result['validation'] = validateSchedule(
        {...input, if (changes['routine'] != null) 'routine': {...routine, ...(changes['routine'] as Map)}},
        _list(result['schedule']));
    return result;
  }

  bool get proposalValid =>
      proposal != null &&
      (proposal!['status'] == 'Optimal' || proposal!['status'] == 'Feasible') &&
      proposalValidation?['valid'] == true;

  Future<void> approveProposal(String approvedBy) async {
    if (!proposalValid) return;
    approved = {
      'date': proposal!['date'],
      'doses': proposal!['schedule'],
      'status': proposal!['status'],
      'score': proposal!['optimizationScore'],
      'distinctTimes': proposal!['distinctTimes'],
      'approvedAt': DateTime.now().toIso8601String(),
      'approvedBy': approvedBy,
      'engineVersion': engineVersion,
      'inputVersion': inputVersion,
    };
    versions = [
      {
        'at': approved!['approvedAt'],
        'date': approved!['date'],
        'status': approved!['status'],
        'score': approved!['score'],
        'approvedBy': approvedBy,
        'engineVersion': engineVersion,
        'inputVersion': inputVersion,
        'medCount': meds.length,
        'constraintCount': constraints.length,
      },
      ...versions,
    ];
    await save();
  }

  /// Today's doses from the approved schedule, recomputed for today if the
  /// approved schedule is from another day (same constraints, deterministic).
  List<Map<String, dynamic>> dosesFor(DateTime date) {
    if (approved != null && approved!['date'] == dateKey(date)) {
      return _list(approved!['doses']);
    }
    if (approved == null) return [];
    final input = engineInput(date);
    final result = solve(input);
    if (result['status'] == 'Optimal' || result['status'] == 'Feasible') {
      return _list(result['schedule']);
    }
    return [];
  }

  String doseStatus(String doseId, DateTime date) {
    final k = dateKey(date);
    final h = history.where((e) => e['doseId'] == doseId && e['date'] == k);
    return h.isEmpty ? 'pending' : h.first['status'].toString();
  }

  Future<void> markDose(Map<String, dynamic> dose, DateTime date, String status) async {
    final entry = {
      'doseId': dose['id'], 'date': dateKey(date), 'medId': dose['medId'],
      'index': dose['index'], 'name': dose['name'], 'time': dose['time'],
      'status': status, 'at': DateTime.now().toIso8601String(),
    };
    history = [
      entry,
      ...history.where((h) => !(h['doseId'] == dose['id'] && h['date'] == dateKey(date))),
    ];
    if (status == 'taken') {
      for (final m in meds) {
        if (m['id'].toString() == dose['medId'].toString() && m['stock'] != null) {
          final qty = (m['quantity'] as num?) ?? 1;
          m['stock'] = ((m['stock'] as num) - qty).clamp(0, 1 << 30);
        }
      }
    }
    await store.appendHistory(entry);
    await save();
  }

  Future<void> upsertMed(Map<String, dynamic> med) async {
    final i = meds.indexWhere((m) => m['id'].toString() == med['id'].toString());
    if (i >= 0) {
      meds[i] = med;
    } else {
      meds = [...meds, med];
    }
    inputVersion++;
    await save();
  }

  Future<void> deleteMed(String id) async {
    meds = meds.where((m) => m['id'].toString() != id).toList();
    constraints = constraints
        .where((c) => c['a'].toString() != id && c['b'].toString() != id)
        .toList();
    inputVersion++;
    await save();
  }

  /// Adherence over the last [days] days from history (taken / decided).
  Map<String, dynamic> adherence(int days) {
    final cutoff = DateTime.now().subtract(Duration(days: days));
    final recent = history.where((h) {
      final d = DateTime.tryParse(h['date'].toString());
      return d != null && !d.isBefore(DateTime(cutoff.year, cutoff.month, cutoff.day));
    }).toList();
    final taken = recent.where((h) => h['status'] == 'taken').length;
    final missed = recent.where((h) => h['status'] == 'missed').length;
    final decided = taken + missed;
    final perMed = <String, Map<String, int>>{};
    for (final h in recent) {
      final e = perMed.putIfAbsent(h['name'].toString(), () => {'taken': 0, 'missed': 0});
      if (h['status'] == 'taken') e['taken'] = e['taken']! + 1;
      if (h['status'] == 'missed') e['missed'] = e['missed']! + 1;
    }
    return {
      'taken': taken, 'missed': missed,
      'percent': decided == 0 ? null : (taken * 100 / decided).round(),
      'perMed': perMed,
    };
  }

  /// Stock forecast: days left and run-out date from daily consumption.
  Map<String, dynamic>? stockForecast(Map<String, dynamic> med) {
    final stock = (med['stock'] as num?)?.toDouble();
    if (stock == null) return null;
    final perDay = doseCount(med) * (((med['quantity'] as num?) ?? 1).toDouble());
    if (perDay <= 0) return null;
    final daysLeft = (stock / perDay).floor();
    final runOut = DateTime.now().add(Duration(days: daysLeft));
    final threshold = ((med['stockThreshold'] as num?) ?? 7).toDouble();
    return {
      'daysLeft': daysLeft,
      'runOut': dateKey(runOut),
      'low': stock <= threshold,
      'renewBy': dateKey(runOut.subtract(const Duration(days: 3))),
    };
  }
}
