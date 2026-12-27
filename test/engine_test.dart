import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:medtempo/engine/scheduler.dart';
import 'package:medtempo/engine/validator.dart';

Map<String, dynamic> baseInput() => {
      'date': '2026-12-28', // Monday
      'routine': {
        'wake': '07:00', 'breakfast': '08:00', 'lunch': '13:00',
        'dinner': '19:00', 'sleep': '22:30',
      },
      'meds': <Map<String, dynamic>>[],
      'constraints': <Map<String, dynamic>>[],
    };

void main() {
  group('scheduler', () {
    test('single fixed-time med', () {
      final input = baseInput()
        ..['meds'] = [
          {'id': 'a', 'name': 'A', 'dosesPerDay': 1, 'times': ['08:00']}
        ];
      final r = solve(input);
      expect(r['status'], 'Optimal');
      expect((r['schedule'] as List).single['time'], '08:00');
      expect(validateSchedule(input, List<Map<String, dynamic>>.from(
          (r['schedule'] as List).map((e) => Map<String, dynamic>.from(e as Map))))['valid'], isTrue);
    });

    test('before breakfast with verified offset', () {
      final input = baseInput()
        ..['meds'] = [
          {'id': 'a', 'name': 'A', 'dosesPerDay': 1, 'foodRelation': 'before',
           'meals': ['breakfast'], 'foodOffsetMin': 60}
        ];
      final r = solve(input);
      expect(r['status'], 'Optimal');
      final t = (r['schedule'] as List).single['minutes'] as int;
      expect(t, lessThanOrEqualTo(420)); // <= 07:00, 60 min before 08:00
      expect((r['schedule'] as List).single['explanation'], contains('לפני'));
    });

    test('empty stomach without verified offset is blocked', () {
      final input = baseInput()
        ..['meds'] = [
          {'id': 'a', 'name': 'A', 'dosesPerDay': 1, 'foodRelation': 'empty',
           'meals': ['breakfast'], 'foodOffsetMin': 0}
        ];
      final r = solve(input);
      expect(r['status'], 'Infeasible');
      expect((r['conflicts'] as List).first['message'], contains('קיבה ריקה'));
    });

    test('separation constraint honored and validated', () {
      final input = baseInput()
        ..['meds'] = [
          {'id': 'a', 'name': 'A', 'dosesPerDay': 1, 'foodRelation': 'with', 'meals': ['breakfast']},
          {'id': 'b', 'name': 'B', 'dosesPerDay': 1},
        ]
        ..['constraints'] = [
          {'a': 'a', 'b': 'b', 'type': 'separation', 'minutes': 120}
        ];
      final r = solve(input);
      expect(r['status'], 'Optimal');
      final sched = (r['schedule'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map)).toList();
      final ta = sched.firstWhere((d) => d['medId'] == 'a')['minutes'] as int;
      final tb = sched.firstWhere((d) => d['medId'] == 'b')['minutes'] as int;
      expect((ta - tb).abs(), greaterThanOrEqualTo(120));
      expect(validateSchedule(input, sched)['valid'], isTrue);
    });

    test('conflicting fixed times + separation = infeasible with explanation', () {
      final input = baseInput()
        ..['meds'] = [
          {'id': 'a', 'name': 'A', 'dosesPerDay': 1, 'times': ['08:00']},
          {'id': 'b', 'name': 'B', 'dosesPerDay': 1, 'times': ['08:30']},
        ]
        ..['constraints'] = [
          {'a': 'a', 'b': 'b', 'type': 'separation', 'minutes': 120}
        ];
      final r = solve(input);
      expect(r['status'], 'Infeasible');
      expect((r['conflicts'] as List), isNotEmpty);
    });

    test('cyclic before dependency detected', () {
      final input = baseInput()
        ..['meds'] = [
          {'id': 'a', 'name': 'A', 'dosesPerDay': 1},
          {'id': 'b', 'name': 'B', 'dosesPerDay': 1},
        ]
        ..['constraints'] = [
          {'a': 'a', 'b': 'b', 'type': 'before'},
          {'a': 'b', 'b': 'a', 'type': 'before'},
        ];
      final r = solve(input);
      expect(r['status'], 'Infeasible');
      expect((r['conflicts'] as List).map((c) => c['message']).join(),
          contains('מעגלית'));
    });

    test('unverified together blocked, verified together groups', () {
      final meds = [
        {'id': 'a', 'name': 'A', 'dosesPerDay': 1},
        {'id': 'b', 'name': 'B', 'dosesPerDay': 1},
      ];
      final bad = baseInput()
        ..['meds'] = meds
        ..['constraints'] = [
          {'a': 'a', 'b': 'b', 'type': 'together', 'verified': false}
        ];
      expect(solve(bad)['status'], 'Infeasible');
      final good = baseInput()
        ..['meds'] = meds
        ..['constraints'] = [
          {'a': 'a', 'b': 'b', 'type': 'together', 'verified': true}
        ];
      final r = solve(good);
      expect(r['status'], 'Optimal');
      expect(r['distinctTimes'], 1);
    });

    test('every X hours and min interval', () {
      final input = baseInput()
        ..['meds'] = [
          {'id': 'a', 'name': 'A', 'dosesPerDay': 3, 'everyHours': 6,
           'windowStart': '06:00', 'windowEnd': '22:00'}
        ];
      final r = solve(input);
      expect(r['status'], 'Optimal');
      final times = (r['schedule'] as List).map((d) => d['minutes'] as int).toList()..sort();
      expect(times[1] - times[0], 360);
      expect(times[2] - times[1], 360);
    });

    test('taken dose never rescheduled', () {
      final input = baseInput()
        ..['meds'] = [
          {'id': 'a', 'name': 'A', 'dosesPerDay': 2, 'minIntervalMin': 240}
        ]
        ..['takenDoses'] = [
          {'medId': 'a', 'index': 0, 'time': '07:30'}
        ];
      final r = solve(input);
      expect(r['status'], 'Optimal');
      final first = (r['schedule'] as List)
          .firstWhere((d) => d['index'] == 0);
      expect(first['time'], '07:30');
    });

    test('determinism: same input, same output', () {
      Map<String, dynamic> make() => baseInput()
        ..['meds'] = [
          {'id': 'a', 'name': 'A', 'dosesPerDay': 2, 'foodRelation': 'with',
           'meals': ['breakfast', 'dinner']},
          {'id': 'b', 'name': 'B', 'dosesPerDay': 1, 'foodRelation': 'before',
           'meals': ['breakfast'], 'foodOffsetMin': 30},
          {'id': 'c', 'name': 'C', 'dosesPerDay': 3, 'minIntervalMin': 180},
        ]
        ..['constraints'] = [
          {'a': 'a', 'b': 'c', 'type': 'separation', 'minutes': 60}
        ];
      final r1 = solve(make());
      final r2 = solve(make());
      expect(r1['status'], r2['status']);
      expect((r1['schedule'] as List).map((d) => d['time']).toList(),
          (r2['schedule'] as List).map((d) => d['time']).toList());
      expect(r1['optimizationScore'], r2['optimizationScore']);
    });

    test('what-if simulation does not need active schedule', () {
      final input = baseInput()
        ..['meds'] = [
          {'id': 'a', 'name': 'A', 'dosesPerDay': 1, 'foodRelation': 'with',
           'meals': ['breakfast']}
        ];
      final r = simulate(input, {
        'routine': {'breakfast': '09:00'}
      });
      expect(r['simulation'], isTrue);
      expect((r['schedule'] as List).single['time'], '09:00');
    });

    test('invalid input', () {
      expect(solve({})['status'], 'Invalid Input');
    });

    test('weekend routine applied (Friday)', () {
      final input = baseInput()
        ..['date'] = '2027-01-01' // Friday
        ..['routine'] = {
          'wake': '07:00', 'breakfast': '08:00', 'lunch': '13:00',
          'dinner': '19:00', 'sleep': '22:30',
          'weekend': {'breakfast': '10:00'},
        }
        ..['meds'] = [
          {'id': 'a', 'name': 'A', 'dosesPerDay': 1, 'foodRelation': 'with',
           'meals': ['breakfast']}
        ];
      final r = solve(input);
      expect((r['schedule'] as List).single['time'], '10:00');
    });

    test('property-based: random cases validate or report infeasible', () {
      final rng = Random(42);
      for (var trial = 0; trial < 40; trial++) {
        final meds = <Map<String, dynamic>>[];
        final n = 2 + rng.nextInt(5);
        for (var i = 0; i < n; i++) {
          meds.add({
            'id': 'm$i', 'name': 'M$i',
            'dosesPerDay': 1 + rng.nextInt(3),
            if (rng.nextBool()) 'foodRelation': 'with',
            if (rng.nextBool()) 'meals': ['breakfast', 'lunch', 'dinner'],
            'minIntervalMin': 120,
          });
        }
        final input = baseInput()
          ..['meds'] = meds
          ..['constraints'] = [
            if (n >= 2)
              {'a': 'm0', 'b': 'm1', 'type': 'separation', 'minutes': 30 * rng.nextInt(4)}
          ];
        final r = solve(input);
        if (r['status'] == 'Optimal' || r['status'] == 'Feasible') {
          final sched = (r['schedule'] as List)
              .map((e) => Map<String, dynamic>.from(e as Map)).toList();
          final v = validateSchedule(input, sched);
          expect(v['valid'], isTrue, reason: 'trial $trial: ${v['violations']}');
        } else {
          expect(r['status'], anyOf('Infeasible', 'Timeout'));
        }
      }
    });

    test('benchmark 50 meds', () {
      final meds = [
        for (var i = 0; i < 50; i++)
          {
            'id': 'm$i', 'name': 'M$i', 'dosesPerDay': 2,
            'foodRelation': 'with', 'meals': ['breakfast', 'dinner'],
          }
      ];
      final input = baseInput()..['meds'] = meds;
      final sw = Stopwatch()..start();
      final r = solve(input);
      sw.stop();
      expect(r['status'], 'Optimal');
      expect(r['distinctTimes'], 2);
      // ignore: avoid_print
      print('50 meds solved in ${sw.elapsedMilliseconds}ms');
      expect(sw.elapsedMilliseconds, lessThan(5000));
    });
  });

  group('validator independence', () {
    test('validator catches a hand-made violating schedule', () {
      final input = baseInput()
        ..['meds'] = [
          {'id': 'a', 'name': 'A', 'dosesPerDay': 1, 'times': ['08:00']},
          {'id': 'b', 'name': 'B', 'dosesPerDay': 1, 'times': ['12:00']},
        ]
        ..['constraints'] = [
          {'a': 'a', 'b': 'b', 'type': 'separation', 'minutes': 300}
        ];
      final bad = [
        {'medId': 'a', 'name': 'A', 'index': 0, 'minutes': 480, 'time': '08:00'},
        {'medId': 'b', 'name': 'B', 'index': 0, 'minutes': 720, 'time': '12:00'},
      ];
      final v = validateSchedule(input, bad);
      expect(v['valid'], isFalse);
      expect((v['violations'] as List), isNotEmpty);
    });
  });
}
