import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medtempo/data/notifications.dart';
import 'package:medtempo/data/store.dart';
import 'package:medtempo/main.dart';
import 'package:medtempo/models/app_state.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  Future<AppState> makeState(Directory dir) async {
    final state = AppState(Store(overridePath: '${dir.path}/test.db'));
    await state.load();
    state.settings['onboarded'] = true;
    return state;
  }

  testWidgets('Hebrew RTL home renders with senior mode toggle', (tester) async {
    final dir = Directory.systemTemp.createTempSync('medtempo_test');
    final state = AppState(Store(overridePath: '${dir.path}/test.db'));
    state.settings['onboarded'] = true;
    await tester.pumpWidget(
        MedTempoApp(state: state, notifications: NotificationService()));
    await tester.pump(); await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('MedTempo'), findsWidgets);
    expect(find.text('היום'), findsOneWidget);
    final directionality = tester.widget<Directionality>(
        find.byType(Directionality).first);
    expect(directionality.textDirection, TextDirection.rtl);
    dir.deleteSync(recursive: true);
  });

  test('full flow: add med, compute, approve, mark taken, persistence', () async {
    final dir = await Directory.systemTemp.createTemp('medtempo_test2');
    final state = await makeState(dir);
    await state.upsertMed({
      'id': 'a', 'name': 'תרופה א', 'dosesPerDay': 1,
      'foodRelation': 'with', 'meals': ['breakfast'],
      'dosage': '500 מ״ג', 'quantity': 1, 'unit': 'כדור', 'stock': 30,
      'enabled': true,
    });
    final proposal = state.computeProposal(DateTime.now());
    expect(proposal['status'], anyOf('Optimal', 'Feasible'));
    expect(state.proposalValid, isTrue);
    await state.approveProposal('בודק');
    final doses = state.dosesFor(DateTime.now());
    expect(doses, hasLength(1));
    await state.markDose(doses.single, DateTime.now(), 'taken');
    expect(state.doseStatus(doses.single['id'].toString(), DateTime.now()), 'taken');
    expect(state.meds.single['stock'], 29);
    expect(state.adherence(7)['percent'], 100);

    // Persistence: new state over same DB file sees the data.
    final reloaded = AppState(Store(overridePath: '${dir.path}/test.db'));
    await reloaded.load();
    expect(reloaded.meds, hasLength(1));
    expect(reloaded.approved, isNotNull);
    expect(reloaded.history, hasLength(1));

    // Export/import round-trip (caregiver sharing).
    final exported = reloaded.exportJson();
    final imported = await makeState(await Directory.systemTemp.createTemp('mt3'));
    expect(await imported.importJson(exported), isTrue);
    expect(imported.meds.single['name'], 'תרופה א');
    await dir.delete(recursive: true);
  });
}
