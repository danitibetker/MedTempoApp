import 'package:flutter/material.dart';
import '../data/notifications.dart';
import '../engine/scheduler.dart';
import '../main.dart' show rescheduleNotifications, fmtCountdown, copyText, engineStatusHe;
import '../models/app_state.dart';
import 'strings.dart';

S _s(AppState state) => S((state.settings['locale'] ?? 'he').toString());
bool _senior(AppState state) => state.settings['senior'] == true;

// ---------------------------------------------------------------- Today
class TodayScreen extends StatelessWidget {
  const TodayScreen({super.key, required this.state, required this.notifications});
  final AppState state;
  final NotificationService notifications;

  @override
  Widget build(BuildContext context) {
    final s = _s(state);
    final now = DateTime.now();
    final doses = state.dosesFor(now);
    final done = doses.where((d) => state.doseStatus(d['id'].toString(), now) == 'taken').length;
    Map<String, dynamic>? next;
    for (final d in doses) {
      if (state.doseStatus(d['id'].toString(), now) == 'pending') {
        next = d;
        break;
      }
    }
    final lowStock = state.meds.where((m) => state.stockForecast(m)?['low'] == true).toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          '${now.day}.${now.month}.${now.year} · ${fmtTime(now.hour * 60 + now.minute)}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Text(s.freeBanner, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 16),
        if (state.meds.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(s.t(
                  'עדיין אין תרופות. עברו ללשונית ״תרופות״ והוסיפו את הראשונה בדיוק לפי המרשם.',
                  'No medications yet. Go to Medications and add the first one exactly as prescribed.')),
            ),
          )
        else if (state.approved == null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(s.t(
                  'יש תרופות, אבל עדיין לא אושר לוח. עברו ללשונית ״לוח חכם״, לחצו ״חשב לוח אוטומטי״ ואשרו אחרי בדיקה.',
                  'Medications exist but no schedule is approved yet. Use Smart schedule to compute and approve.')),
            ),
          )
        else if (next == null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(s.t('כל המנות להיום טופלו. כל הכבוד!',
                  'All of today\'s doses are handled. Well done!')),
            ),
          )
        else
          _NextDoseCard(state: state, dose: next, notifications: notifications),
        const SizedBox(height: 16),
        if (doses.isNotEmpty) ...[
          Text(
            s.t('אושרו $done מתוך ${doses.length} מנות היום',
                '$done of ${doses.length} doses taken today'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: doses.isEmpty ? 0 : done / doses.length),
          const SizedBox(height: 16),
          ...doses.map((d) => _DoseTile(state: state, dose: d, notifications: notifications)),
        ],
        if (lowStock.isNotEmpty) ...[
          const SizedBox(height: 16),
          Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.t('מלאי נמוך', 'Low stock'),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  ...lowStock.map((m) {
                    final f = state.stockForecast(m)!;
                    return Text(s.t(
                        '״${m['name']}״: נשארו כ־${f['daysLeft']} ימים. לחדש עד ${f['renewBy']}',
                        '${m['name']}: about ${f['daysLeft']} days left. Renew by ${f['renewBy']}'));
                  }),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 24),
        Text(s.disclaimer, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class _NextDoseCard extends StatelessWidget {
  const _NextDoseCard({required this.state, required this.dose, required this.notifications});
  final AppState state;
  final Map<String, dynamic> dose;
  final NotificationService notifications;

  @override
  Widget build(BuildContext context) {
    final s = _s(state);
    final now = DateTime.now();
    final minutes = (dose['minutes'] as num).toInt();
    final when = DateTime(now.year, now.month, now.day, minutes ~/ 60, minutes % 60);
    final med = state.meds.where((m) => m['id'].toString() == dose['medId'].toString());
    final instructions = med.isEmpty ? '' : (med.first['instructions'] ?? '').toString();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(s.nextDose, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text('${dose['name']} · ${dose['time']}',
                style: Theme.of(context).textTheme.headlineMedium
                    ?.copyWith(fontWeight: FontWeight.bold)),
            if ((dose['dose'] ?? '').toString().isNotEmpty ||
                (dose['dosage'] ?? '').toString().isNotEmpty)
              Text([dose['dose'], dose['dosage']]
                  .where((e) => e != null && e.toString().isNotEmpty)
                  .join(' · ')),
            Text(fmtCountdown(when.difference(now), s),
                style: const TextStyle(fontWeight: FontWeight.w600)),
            if (instructions.isNotEmpty) Text(instructions),
            const SizedBox(height: 16),
            FilledButton.icon(
              icon: const Icon(Icons.check),
              label: Text(s.taken),
              onPressed: () async {
                await state.markDose(dose, now, 'taken');
                await rescheduleNotifications(state, notifications);
              },
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.snooze),
              label: Text(s.snooze),
              onPressed: () async {
                final mins = ((state.settings['snoozeMin'] as num?) ?? 10).toInt();
                await notifications.scheduleDose(
                  id: 500000 + minutes,
                  title: '${dose['name']} — ${dose['time']}',
                  body: s.t('תזכורת חוזרת', 'Reminder again'),
                  when: DateTime.now().add(Duration(minutes: mins)),
                );
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text(s.t('נזכיר שוב בעוד $mins דקות',
                          'We will remind again in $mins minutes'))));
                }
              },
            ),
            TextButton(
              onPressed: () async {
                await state.markDose(dose, now, 'missed');
                await rescheduleNotifications(state, notifications);
              },
              child: Text(s.missed),
            ),
          ],
        ),
      ),
    );
  }
}

class _DoseTile extends StatelessWidget {
  const _DoseTile({required this.state, required this.dose, required this.notifications});
  final AppState state;
  final Map<String, dynamic> dose;
  final NotificationService notifications;

  @override
  Widget build(BuildContext context) {
    final s = _s(state);
    final status = state.doseStatus(dose['id'].toString(), DateTime.now());
    final icon = status == 'taken'
        ? Icons.check_circle
        : status == 'missed'
            ? Icons.cancel
            : Icons.schedule;
    return Card(
      child: ListTile(
        leading: Icon(icon),
        title: Text('${dose['time']} · ${dose['name']}'),
        subtitle: Text([
          dose['dose'],
          dose['dosage'],
          status == 'taken'
              ? s.t('נלקחה', 'taken')
              : status == 'missed'
                  ? s.t('לא נלקחה', 'missed')
                  : s.t('ממתינה', 'pending'),
        ].where((e) => e != null && e.toString().isNotEmpty).join(' · ')),
        trailing: status == 'pending'
            ? IconButton(
                icon: const Icon(Icons.check),
                tooltip: s.taken,
                onPressed: () async {
                  await state.markDose(dose, DateTime.now(), 'taken');
                  await rescheduleNotifications(state, notifications);
                },
              )
            : null,
      ),
    );
  }
}

// ---------------------------------------------------------------- Meds
class MedsScreen extends StatefulWidget {
  const MedsScreen({super.key, required this.state});
  final AppState state;
  @override
  State<MedsScreen> createState() => _MedsScreenState();
}

class _MedsScreenState extends State<MedsScreen> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final s = _s(state);
    final meds = state.meds.where((m) {
      if (query.isEmpty) return true;
      final hay = '${m['name']} ${m['brand'] ?? ''} ${m['color'] ?? ''} ${m['shape'] ?? ''} ${m['marking'] ?? ''}';
      return hay.contains(query);
    }).toList();
    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            decoration: InputDecoration(
              labelText: s.t('חיפוש לפי שם, צבע, צורה או סימון', 'Search by name, color, shape or marking'),
              prefixIcon: const Icon(Icons.search),
              border: const OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => query = v.trim()),
          ),
          const SizedBox(height: 12),
          if (meds.isEmpty)
            Text(s.t('אין תרופות עדיין.', 'No medications yet.')),
          ...meds.map((m) {
            final f = state.stockForecast(m);
            return Card(
              child: ListTile(
                leading: const Icon(Icons.medication),
                title: Text('${m['name']}${m['enabled'] == false ? ' (${s.t('מושבתת', 'disabled')})' : ''}'),
                subtitle: Text([
                  if ((m['dosage'] ?? '').toString().isNotEmpty) m['dosage'],
                  s.t('${doseCount(m)} מנות ביום', '${doseCount(m)} doses/day'),
                  if (f != null)
                    s.t('מלאי לכ־${f['daysLeft']} ימים', 'stock ~${f['daysLeft']} days'),
                  if ((m['color'] ?? '').toString().isNotEmpty)
                    '${m['color']} ${m['shape'] ?? ''} ${m['marking'] ?? ''}',
                ].join(' · ')),
                trailing: PopupMenuButton<String>(
                  onSelected: (v) async {
                    if (v == 'edit') {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => MedWizard(state: state, existing: m)),
                      );
                    } else if (v == 'toggle') {
                      m['enabled'] = m['enabled'] == false ? true : false;
                      await state.upsertMed(m);
                    } else if (v == 'delete') {
                      await state.deleteMed(m['id'].toString());
                    }
                    setState(() {});
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'edit', child: Text(s.t('עריכה', 'Edit'))),
                    PopupMenuItem(
                        value: 'toggle',
                        child: Text(m['enabled'] == false
                            ? s.t('הפעלה', 'Enable')
                            : s.t('השבתה', 'Disable'))),
                    PopupMenuItem(value: 'delete', child: Text(s.t('מחיקה', 'Delete'))),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: Text(s.addMed),
        onPressed: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => MedWizard(state: state)),
          );
          setState(() {});
        },
      ),
    );
  }
}

// ---------------------------------------------------------------- Wizard
class MedWizard extends StatefulWidget {
  const MedWizard({super.key, required this.state, this.existing});
  final AppState state;
  final Map<String, dynamic>? existing;
  @override
  State<MedWizard> createState() => _MedWizardState();
}

class _MedWizardState extends State<MedWizard> {
  int step = 0;
  late final Map<String, TextEditingController> c;
  String foodRelation = 'none';
  String meal = 'breakfast';
  String timing = 'none';
  String type = 'pill';
  final Set<int> days = {};

  @override
  void initState() {
    super.initState();
    final e = widget.existing ?? {};
    String v(String k) => (e[k] ?? '').toString();
    c = {
      for (final k in [
        'name', 'brand', 'activeIngredient', 'dosage', 'unit', 'quantity',
        'dosesPerDay', 'foodOffsetMin', 'windowStart', 'windowEnd',
        'minIntervalMin', 'maxIntervalMin', 'everyHours', 'instructions',
        'source', 'stock', 'stockThreshold', 'color', 'shape', 'marking',
        'startDate', 'endDate', 'renewalDate', 'times',
      ])
        k: TextEditingController(text: v(k)),
    };
    if (e['times'] is List) c['times']!.text = (e['times'] as List).join(', ');
    if (c['dosesPerDay']!.text.isEmpty) c['dosesPerDay']!.text = '1';
    if (c['quantity']!.text.isEmpty) c['quantity']!.text = '1';
    foodRelation = (e['foodRelation'] ?? 'none').toString();
    meal = ((e['meals'] as List?)?.firstOrNull ?? e['meal'] ?? 'breakfast').toString();
    timing = (e['timing'] ?? 'none').toString();
    type = (e['type'] ?? 'pill').toString();
    days.addAll(((e['days'] as List?) ?? []).map((d) => (d as num).toInt()));
  }

  @override
  void dispose() {
    for (final x in c.values) {
      x.dispose();
    }
    super.dispose();
  }

  Widget field(String key, String label, {TextInputType? keyboard}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: c[key],
          keyboardType: keyboard,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        ),
      );

  Future<void> save() async {
    final s = _s(widget.state);
    if (c['name']!.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.t('חובה להזין שם תרופה', 'Medication name is required'))));
      return;
    }
    num? n(String k) => num.tryParse(c[k]!.text.trim());
    final times = c['times']!.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => RegExp(r'^\d{1,2}:\d{2}$').hasMatch(e))
        .toList();
    final med = <String, dynamic>{
      'id': widget.existing?['id'] ??
          'med-${DateTime.now().millisecondsSinceEpoch}',
      'name': c['name']!.text.trim(),
      'brand': c['brand']!.text.trim(),
      'activeIngredient': c['activeIngredient']!.text.trim(),
      'type': type,
      'dosage': c['dosage']!.text.trim(),
      'unit': c['unit']!.text.trim(),
      'quantity': n('quantity') ?? 1,
      'dosesPerDay': n('dosesPerDay')?.toInt() ?? 1,
      'days': days.toList()..sort(),
      'times': times,
      'foodRelation': foodRelation,
      'meals': [meal],
      'foodOffsetMin': n('foodOffsetMin')?.toInt() ?? 0,
      'timing': timing == 'none' ? null : timing,
      'windowStart': c['windowStart']!.text.trim().isEmpty ? null : c['windowStart']!.text.trim(),
      'windowEnd': c['windowEnd']!.text.trim().isEmpty ? null : c['windowEnd']!.text.trim(),
      'minIntervalMin': n('minIntervalMin')?.toInt(),
      'maxIntervalMin': n('maxIntervalMin')?.toInt(),
      'everyHours': n('everyHours'),
      'instructions': c['instructions']!.text.trim(),
      'source': c['source']!.text.trim(),
      'stock': n('stock'),
      'stockThreshold': n('stockThreshold'),
      'color': c['color']!.text.trim(),
      'shape': c['shape']!.text.trim(),
      'marking': c['marking']!.text.trim(),
      'startDate': c['startDate']!.text.trim().isEmpty ? null : c['startDate']!.text.trim(),
      'endDate': c['endDate']!.text.trim().isEmpty ? null : c['endDate']!.text.trim(),
      'renewalDate': c['renewalDate']!.text.trim(),
      'enabled': widget.existing?['enabled'] ?? true,
    };
    await widget.state.upsertMed(med);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = _s(widget.state);
    final steps = <Widget>[
      Column(children: [
        field('name', s.t('שם התרופה *', 'Medication name *')),
        field('brand', s.t('שם מסחרי', 'Brand name')),
        field('activeIngredient', s.t('חומר פעיל', 'Active ingredient')),
        DropdownButtonFormField<String>(
          value: type,
          decoration: InputDecoration(
              labelText: s.t('סוג', 'Type'), border: const OutlineInputBorder()),
          items: [
            DropdownMenuItem(value: 'pill', child: Text(s.t('כדור', 'Pill'))),
            DropdownMenuItem(value: 'capsule', child: Text(s.t('קפסולה', 'Capsule'))),
            DropdownMenuItem(value: 'drops', child: Text(s.t('טיפות', 'Drops'))),
            DropdownMenuItem(value: 'inhaler', child: Text(s.t('משאף', 'Inhaler'))),
            DropdownMenuItem(value: 'injection', child: Text(s.t('זריקה', 'Injection'))),
            DropdownMenuItem(value: 'other', child: Text(s.t('אחר', 'Other'))),
          ],
          onChanged: (v) => setState(() => type = v ?? 'pill'),
        ),
      ]),
      Column(children: [
        field('dosage', s.t('מינון (למשל 500 מ״ג)', 'Dosage (e.g. 500 mg)')),
        field('quantity', s.t('כמות בכל נטילה', 'Quantity per dose'),
            keyboard: TextInputType.number),
        field('unit', s.t('יחידה (כדור/מ״ל)', 'Unit')),
        field('dosesPerDay', s.t('מנות ביום', 'Doses per day'),
            keyboard: TextInputType.number),
        field('times', s.t('שעות קבועות (אופציונלי, למשל 08:00, 20:00)',
            'Fixed times (optional, e.g. 08:00, 20:00)')),
      ]),
      Column(children: [
        DropdownButtonFormField<String>(
          value: foodRelation,
          decoration: InputDecoration(
              labelText: s.t('תלות באוכל', 'Food relation'),
              border: const OutlineInputBorder()),
          items: [
            DropdownMenuItem(value: 'none', child: Text(s.t('ללא תלות', 'No relation'))),
            DropdownMenuItem(value: 'with', child: Text(s.t('עם האוכל', 'With food'))),
            DropdownMenuItem(value: 'before', child: Text(s.t('לפני האוכל', 'Before food'))),
            DropdownMenuItem(value: 'after', child: Text(s.t('אחרי האוכל', 'After food'))),
            DropdownMenuItem(
                value: 'empty', child: Text(s.t('על קיבה ריקה', 'Empty stomach'))),
          ],
          onChanged: (v) => setState(() => foodRelation = v ?? 'none'),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: meal,
          decoration: InputDecoration(
              labelText: s.t('ארוחה', 'Meal'), border: const OutlineInputBorder()),
          items: [
            DropdownMenuItem(value: 'breakfast', child: Text(s.t('ארוחת בוקר', 'Breakfast'))),
            DropdownMenuItem(value: 'lunch', child: Text(s.t('ארוחת צהריים', 'Lunch'))),
            DropdownMenuItem(value: 'dinner', child: Text(s.t('ארוחת ערב', 'Dinner'))),
          ],
          onChanged: (v) => setState(() => meal = v ?? 'breakfast'),
        ),
        const SizedBox(height: 12),
        field('foodOffsetMin',
            s.t('מרווח מאומת בדקות לפני/אחרי הארוחה', 'Verified offset minutes'),
            keyboard: TextInputType.number),
        if (foodRelation == 'empty')
          Text(s.t(
              'חובה מרווח מאומת מרופא/רוקח — המערכת לא מנחשת מה זה ״קיבה ריקה״.',
              'A verified offset is required — the app never guesses.')),
      ]),
      Column(children: [
        DropdownButtonFormField<String>(
          value: timing,
          decoration: InputDecoration(
              labelText: s.t('עיגון זמן', 'Time anchor'),
              border: const OutlineInputBorder()),
          items: [
            DropdownMenuItem(value: 'none', child: Text(s.t('ללא', 'None'))),
            DropdownMenuItem(value: 'wake', child: Text(s.t('לאחר היקיצה', 'After waking'))),
            DropdownMenuItem(value: 'sleep', child: Text(s.t('לפני השינה', 'Before sleep'))),
          ],
          onChanged: (v) => setState(() => timing = v ?? 'none'),
        ),
        const SizedBox(height: 12),
        field('windowStart', s.t('חלון מותר — מ־ (08:00)', 'Allowed window from')),
        field('windowEnd', s.t('חלון מותר — עד (12:00)', 'Allowed window to')),
        field('minIntervalMin', s.t('מרווח מינימלי בין מנות (דקות)', 'Min interval (min)'),
            keyboard: TextInputType.number),
        field('maxIntervalMin', s.t('מרווח מקסימלי בין מנות (דקות)', 'Max interval (min)'),
            keyboard: TextInputType.number),
        field('everyHours', s.t('כל X שעות', 'Every X hours'),
            keyboard: TextInputType.number),
        Wrap(
          spacing: 8,
          children: [
            for (var d = 0; d < 7; d++)
              FilterChip(
                label: Text(['א׳', 'ב׳', 'ג׳', 'ד׳', 'ה׳', 'ו׳', 'ש׳'][d]),
                selected: days.contains(d),
                onSelected: (sel) => setState(() => sel ? days.add(d) : days.remove(d)),
              ),
          ],
        ),
        Text(s.t('ימי נטילה (ריק = כל יום)', 'Days (empty = every day)')),
      ]),
      Column(children: [
        field('instructions', s.t('הוראות מיוחדות', 'Special instructions')),
        field('source', s.t('מקור ההוראות ותאריך אימות', 'Instruction source & verified date')),
        field('stock', s.t('מלאי נוכחי', 'Current stock'),
            keyboard: TextInputType.number),
        field('stockThreshold', s.t('סף התראת מלאי', 'Low-stock threshold'),
            keyboard: TextInputType.number),
        field('color', s.t('צבע כדור', 'Pill color')),
        field('shape', s.t('צורת כדור', 'Pill shape')),
        field('marking', s.t('סימון על הכדור', 'Pill marking')),
        field('startDate', s.t('תאריך התחלה (2027-01-01)', 'Start date')),
        field('endDate', s.t('תאריך סיום (אופציונלי)', 'End date (optional)')),
        field('renewalDate', s.t('תאריך חידוש מרשם', 'Prescription renewal date')),
      ]),
    ];
    final titles = [
      s.t('פרטי התרופה', 'Medication details'),
      s.t('מינון ותדירות', 'Dosage & frequency'),
      s.t('תלות באוכל', 'Food relation'),
      s.t('אילוצי זמן', 'Time constraints'),
      s.t('הוראות, מלאי וזיהוי', 'Instructions, stock & ID'),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(widget.existing == null ? s.addMed : s.t('עריכת תרופה', 'Edit medication'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('${step + 1}/${steps.length} · ${titles[step]}',
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          steps[step],
          const SizedBox(height: 24),
          Row(
            children: [
              if (step > 0)
                OutlinedButton(
                    onPressed: () => setState(() => step--),
                    child: Text(s.t('חזרה', 'Back'))),
              const Spacer(),
              if (step < steps.length - 1)
                FilledButton(
                    onPressed: () => setState(() => step++),
                    child: Text(s.t('המשך', 'Next')))
              else
                FilledButton(onPressed: save, child: Text(s.t('שמירה', 'Save'))),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- Schedule
class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key, required this.state, required this.notifications});
  final AppState state;
  final NotificationService notifications;
  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  Map<String, dynamic>? simulation;
  String simLabel = '';

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final s = _s(state);
    final proposal = state.proposal;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(s.t('המנוע מחשב לוח מהאילוצים בלבד — בלי להזין שעות ידנית, ובלי להפר אף אילוץ רפואי.',
            'The engine computes a schedule from constraints only, never violating a medical constraint.')),
        const SizedBox(height: 12),
        FilledButton.icon(
          icon: const Icon(Icons.auto_awesome),
          label: Text(s.compute),
          onPressed: () => setState(() => state.computeProposal(DateTime.now())),
        ),
        if (proposal != null) ...[
          const SizedBox(height: 16),
          Text(
            '${s.t('סטטוס', 'Status')}: ${engineStatusHe(proposal['status'].toString(), s)}'
            '${proposal['distinctTimes'] != null ? ' · ${proposal['distinctTimes']} ${s.t('מועדי נטילה', 'dose times')}' : ''}'
            '${proposal['optimizationScore'] != null ? ' · ${s.t('ציון', 'score')} ${proposal['optimizationScore']}' : ''}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (state.proposalValidation != null)
            Text(state.proposalValidation!['valid'] == true
                ? s.t('✓ המאמת העצמאי אישר את הלוח', '✓ Independent validator approved')
                : s.t('✗ המאמת דחה את הלוח: ${(state.proposalValidation!['violations'] as List).join(' ')}',
                    '✗ Validator rejected')),
          ...((proposal['conflicts'] as List?) ?? []).map((c) => Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text((c as Map)['message'].toString()),
                ),
              )),
          ...((proposal['schedule'] as List?) ?? []).map((dRaw) {
            final d = Map<String, dynamic>.from(dRaw as Map);
            return Card(
              child: ListTile(
                leading: const Icon(Icons.schedule),
                title: Text('${d['time']} · ${d['name']}'),
                subtitle: Text(d['explanation'].toString()),
              ),
            );
          }),
          if (state.proposalValid)
            FilledButton.icon(
              icon: const Icon(Icons.check),
              label: Text(s.approve),
              onPressed: () async {
                await state.approveProposal(
                    (state.settings['patientName'] ?? '').toString().isEmpty
                        ? 'משתמש'
                        : state.settings['patientName'].toString());
                await rescheduleNotifications(state, widget.notifications);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text(s.t('הלוח אושר והופעל', 'Schedule approved and active'))));
                }
                setState(() {});
              },
            ),
        ],
        const Divider(height: 40),
        Text(s.t('סימולציית ״מה אם״ (לא משנה את הלוח הפעיל)', 'What-if simulation'),
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          OutlinedButton(
            onPressed: () {
              final breakfast = parseTime(state.routine['breakfast']) ?? 480;
              setState(() {
                simLabel = s.t('ארוחת בוקר שעה מאוחר יותר', 'Breakfast 1h later');
                simulation = state.simulateWhatIf(DateTime.now(), {
                  'routine': {'breakfast': fmtTime(breakfast + 60)}
                });
              });
            },
            child: Text(s.t('ארוחת בוקר +שעה', 'Breakfast +1h')),
          ),
          OutlinedButton(
            onPressed: () {
              final sleep = parseTime(state.routine['sleep']) ?? 1350;
              setState(() {
                simLabel = s.t('שינה שעה מוקדם יותר', 'Sleep 1h earlier');
                simulation = state.simulateWhatIf(DateTime.now(), {
                  'routine': {'sleep': fmtTime(sleep - 60)}
                });
              });
            },
            child: Text(s.t('שינה שעה מוקדם', 'Sleep 1h earlier')),
          ),
        ]),
        if (simulation != null) ...[
          const SizedBox(height: 12),
          Text('$simLabel: ${engineStatusHe(simulation!['status'].toString(), s)}'
              '${simulation!['distinctTimes'] != null ? ' · ${simulation!['distinctTimes']} ${s.t('מועדים', 'times')}' : ''}'),
          ...((simulation!['conflicts'] as List?) ?? [])
              .map((c) => Text((c as Map)['message'].toString())),
          ...((simulation!['schedule'] as List?) ?? []).map((dRaw) {
            final d = Map<String, dynamic>.from(dRaw as Map);
            return Text('${d['time']} · ${d['name']}');
          }),
        ],
        const Divider(height: 40),
        _ConstraintsEditor(state: state, onChanged: () => setState(() {})),
        const Divider(height: 40),
        Text(s.t('היסטוריית גרסאות לוח', 'Schedule versions'),
            style: Theme.of(context).textTheme.titleMedium),
        if (state.versions.isEmpty) Text(s.t('אין גרסאות עדיין.', 'No versions yet.')),
        ...state.versions.map((v) => ListTile(
              title: Text('${v['date']} · ${engineStatusHe(v['status'].toString(), s)}'),
              subtitle: Text(
                  '${v['at']} · ${s.t('אישר', 'approved by')} ${v['approvedBy']} · engine ${v['engineVersion']}'),
            )),
      ],
    );
  }
}

class _ConstraintsEditor extends StatefulWidget {
  const _ConstraintsEditor({required this.state, required this.onChanged});
  final AppState state;
  final VoidCallback onChanged;
  @override
  State<_ConstraintsEditor> createState() => _ConstraintsEditorState();
}

class _ConstraintsEditorState extends State<_ConstraintsEditor> {
  String? a, b, type = 'separation';
  final minutes = TextEditingController(text: '60');
  bool verified = false;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final s = _s(state);
    String nameOf(String id) {
      final m = state.meds.where((x) => x['id'].toString() == id);
      return m.isEmpty ? id : m.first['name'].toString();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(s.t('אילוצים בין תרופות', 'Constraints between medications'),
            style: Theme.of(context).textTheme.titleMedium),
        Text(s.t('רק אילוצים מאומתים מרופא/רוקח. המערכת לא ממציאה אינטראקציות.',
            'Only verified constraints. The app never invents interactions.')),
        ...state.constraints.asMap().entries.map((e) => ListTile(
              title: Text(
                  '${nameOf(e.value['a'].toString())} ↔ ${nameOf(e.value['b'].toString())} · ${e.value['type']}${e.value['minutes'] != null ? ' ${e.value['minutes']} ${s.t('דקות', 'min')}' : ''}${e.value['verified'] == true ? ' ✓' : ''}'),
              trailing: IconButton(
                icon: const Icon(Icons.delete),
                onPressed: () async {
                  state.constraints.removeAt(e.key);
                  state.inputVersion++;
                  await state.save();
                  widget.onChanged();
                },
              ),
            )),
        if (state.meds.length >= 2) ...[
          DropdownButtonFormField<String>(
            value: a,
            decoration: InputDecoration(labelText: s.t('תרופה א׳', 'Medication A')),
            items: state.meds
                .map((m) => DropdownMenuItem(
                    value: m['id'].toString(), child: Text(m['name'].toString())))
                .toList(),
            onChanged: (v) => setState(() => a = v),
          ),
          DropdownButtonFormField<String>(
            value: b,
            decoration: InputDecoration(labelText: s.t('תרופה ב׳', 'Medication B')),
            items: state.meds
                .map((m) => DropdownMenuItem(
                    value: m['id'].toString(), child: Text(m['name'].toString())))
                .toList(),
            onChanged: (v) => setState(() => b = v),
          ),
          DropdownButtonFormField<String>(
            value: type,
            decoration: InputDecoration(labelText: s.t('סוג אילוץ', 'Constraint type')),
            items: [
              DropdownMenuItem(value: 'separation', child: Text(s.t('הפרדה בדקות', 'Separation'))),
              DropdownMenuItem(value: 'before', child: Text(s.t('א׳ לפני ב׳', 'A before B'))),
              DropdownMenuItem(value: 'after', child: Text(s.t('א׳ אחרי ב׳', 'A after B'))),
              DropdownMenuItem(
                  value: 'notSameWindow', child: Text(s.t('לא באותו חלון', 'Not same window'))),
              DropdownMenuItem(
                  value: 'together', child: Text(s.t('ניתן יחד (מאומת)', 'Together (verified)'))),
            ],
            onChanged: (v) => setState(() => type = v),
          ),
          TextField(
            controller: minutes,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: s.t('דקות', 'Minutes')),
          ),
          CheckboxListTile(
            value: verified,
            onChanged: (v) => setState(() => verified = v ?? false),
            title: Text(s.t('אומת מול רופא/רוקח', 'Verified with doctor/pharmacist')),
          ),
          OutlinedButton(
            onPressed: (a == null || b == null || a == b)
                ? null
                : () async {
                    state.constraints = [
                      ...state.constraints,
                      {
                        'a': a, 'b': b, 'type': type,
                        'minutes': int.tryParse(minutes.text) ?? 60,
                        'verified': verified,
                      }
                    ];
                    state.inputVersion++;
                    await state.save();
                    widget.onChanged();
                  },
            child: Text(s.t('הוספת אילוץ', 'Add constraint')),
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------- History
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final s = _s(state);
    final adh7 = state.adherence(7);
    final adh30 = state.adherence(30);
    String report() {
      final b = StringBuffer('MedTempo — ${s.t('דוח היצמדות', 'Adherence report')}\n');
      b.writeln('${s.t('7 ימים', '7 days')}: ${adh7['percent'] ?? '—'}% (${adh7['taken']}/${(adh7['taken'] as int) + (adh7['missed'] as int)})');
      b.writeln('${s.t('30 יום', '30 days')}: ${adh30['percent'] ?? '—'}% (${adh30['taken']}/${(adh30['taken'] as int) + (adh30['missed'] as int)})');
      (adh30['perMed'] as Map).forEach((k, v) {
        b.writeln('$k: ${v['taken']} ✓ / ${v['missed']} ✗');
      });
      return b.toString();
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(s.t('היצמדות', 'Adherence'), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text('${s.t('7 ימים', '7 days')}: ${adh7['percent'] ?? '—'}% · '
            '${s.t('30 יום', '30 days')}: ${adh30['percent'] ?? '—'}%'),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.copy),
          label: Text(s.t('העתקת דוח לרופא/משפחה', 'Copy report for doctor/family')),
          onPressed: () => copyText(context, report(), s.t('הדוח הועתק', 'Report copied')),
        ),
        const Divider(height: 40),
        if (state.history.isEmpty) Text(s.t('אין היסטוריה עדיין.', 'No history yet.')),
        ...state.history.map((h) => ListTile(
              leading: Icon(h['status'] == 'taken' ? Icons.check_circle : Icons.cancel),
              title: Text('${h['date']} ${h['time']} · ${h['name']}'),
              subtitle: Text(h['status'] == 'taken'
                  ? s.t('נלקחה', 'taken')
                  : s.t('לא נלקחה', 'missed')),
            )),
      ],
    );
  }
}

// ---------------------------------------------------------------- Settings
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.state, required this.notifications});
  final AppState state;
  final NotificationService notifications;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final importController = TextEditingController();
  final routineControllers = <String, TextEditingController>{};

  @override
  void initState() {
    super.initState();
    for (final k in ['wake', 'breakfast', 'lunch', 'dinner', 'sleep']) {
      routineControllers[k] =
          TextEditingController(text: (widget.state.routine[k] ?? '').toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final s = _s(state);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SwitchListTile(
          title: Text(s.t('מצב מבוגרים (טקסט וכפתורים גדולים)', 'Senior mode')),
          value: _senior(state),
          onChanged: (v) async {
            state.settings['senior'] = v;
            await state.save();
            setState(() {});
          },
        ),
        SwitchListTile(
          title: Text(s.t('מצב כהה', 'Dark mode')),
          value: state.settings['dark'] == true,
          onChanged: (v) async {
            state.settings['dark'] = v;
            await state.save();
            setState(() {});
          },
        ),
        ListTile(
          title: Text(s.t('שפה', 'Language')),
          trailing: DropdownButton<String>(
            value: (state.settings['locale'] ?? 'he').toString(),
            items: const [
              DropdownMenuItem(value: 'he', child: Text('עברית')),
              DropdownMenuItem(value: 'en', child: Text('English')),
            ],
            onChanged: (v) async {
              state.settings['locale'] = v;
              await state.save();
              setState(() {});
            },
          ),
        ),
        const Divider(height: 40),
        Text(s.t('התראות', 'Notifications'), style: Theme.of(context).textTheme.titleMedium),
        SwitchListTile(
          title: Text(s.t('התראות פעילות', 'Notifications on')),
          value: state.settings['notifications'] == true,
          onChanged: (v) async {
            state.settings['notifications'] = v;
            await state.save();
            if (v) {
              await widget.notifications.requestPermission();
              await rescheduleNotifications(state, widget.notifications);
            } else {
              await widget.notifications.cancelAll();
            }
            setState(() {});
          },
        ),
        OutlinedButton(
          onPressed: () async {
            await widget.notifications.requestPermission();
            await widget.notifications.testNotification();
          },
          child: Text(s.t('שליחת התראת בדיקה', 'Send test notification')),
        ),
        Text(s.t(
            'התראות תלויות בהרשאות המכשיר ובחיסכון הסוללה. אין הבטחה למסירה מוחלטת — בדקו על המכשיר האמיתי.',
            'Notifications depend on device permissions and battery saving. Delivery is never guaranteed — test on the real device.')),
        const Divider(height: 40),
        Text(s.t('סדר יום', 'Daily routine'), style: Theme.of(context).textTheme.titleMedium),
        for (final (key, label) in [
          ('wake', s.t('יקיצה', 'Wake')),
          ('breakfast', s.t('ארוחת בוקר', 'Breakfast')),
          ('lunch', s.t('ארוחת צהריים', 'Lunch')),
          ('dinner', s.t('ארוחת ערב', 'Dinner')),
          ('sleep', s.t('שינה', 'Sleep')),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TextField(
              controller: routineControllers[key],
              decoration: InputDecoration(labelText: '$label (08:00)', border: const OutlineInputBorder()),
            ),
          ),
        OutlinedButton(
          onPressed: () async {
            for (final k in routineControllers.keys) {
              final v = routineControllers[k]!.text.trim();
              if (RegExp(r'^\d{1,2}:\d{2}$').hasMatch(v)) state.routine[k] = v;
            }
            state.inputVersion++;
            await state.save();
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(s.t(
                      'סדר היום נשמר. חשבו לוח חדש בלשונית ״לוח חכם״ — הלוח הפעיל לא שונה אוטומטית.',
                      'Routine saved. Compute a new schedule — the active one is unchanged.'))));
            }
          },
          child: Text(s.t('שמירת סדר יום', 'Save routine')),
        ),
        const Divider(height: 40),
        Text(s.t('מטפל וגיבוי', 'Caregiver & backup'),
            style: Theme.of(context).textTheme.titleMedium),
        Text(s.t(
            'ייצוא קובץ נתונים לשיתוף עם בן משפחה או לגיבוי. הייבוא מחליף את הנתונים במכשיר.',
            'Export data to share with family or back up. Import replaces device data.')),
        OutlinedButton.icon(
          icon: const Icon(Icons.copy),
          label: Text(s.t('העתקת גיבוי (JSON)', 'Copy backup (JSON)')),
          onPressed: () =>
              copyText(context, state.exportJson(), s.t('הגיבוי הועתק', 'Backup copied')),
        ),
        TextField(
          controller: importController,
          maxLines: 4,
          decoration: InputDecoration(
              labelText: s.t('הדבקת גיבוי לייבוא', 'Paste backup to import'),
              border: const OutlineInputBorder()),
        ),
        OutlinedButton(
          onPressed: () async {
            final ok = await state.importJson(importController.text);
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(ok
                      ? s.t('הייבוא הצליח', 'Import succeeded')
                      : s.t('הייבוא נכשל — בדקו את הטקסט', 'Import failed'))));
            }
            setState(() {});
          },
          child: Text(s.t('ייבוא', 'Import')),
        ),
        const Divider(height: 40),
        TextButton(
          onPressed: () async {
            final confirm = await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: Text(s.t('מחיקת כל הנתונים?', 'Delete all data?')),
                content: Text(s.t('הפעולה בלתי הפיכה.', 'This cannot be undone.')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: Text(s.t('ביטול', 'Cancel'))),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: Text(s.t('מחיקה', 'Delete'))),
                ],
              ),
            );
            if (confirm == true) {
              await state.store.wipe();
              state.meds = [];
              state.constraints = [];
              state.approved = null;
              state.history = [];
              state.versions = [];
              await state.save();
              setState(() {});
            }
          },
          child: Text(s.t('מחיקת כל הנתונים מהמכשיר', 'Delete all data from device')),
        ),
        const SizedBox(height: 16),
        Text(s.disclaimer, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
