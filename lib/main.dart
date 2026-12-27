import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'data/notifications.dart';
import 'data/store.dart';
import 'engine/scheduler.dart';
import 'models/app_state.dart';
import 'ui/screens.dart';
import 'ui/strings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState(Store());
  await state.load();
  final notifications = NotificationService();
  try {
    await notifications.init();
  } catch (_) {
    // Notifications unavailable (e.g. desktop test) — app still works.
  }
  runApp(MedTempoApp(state: state, notifications: notifications));
}

class MedTempoApp extends StatelessWidget {
  const MedTempoApp({super.key, required this.state, required this.notifications});
  final AppState state;
  final NotificationService notifications;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final senior = state.settings['senior'] == true;
        final dark = state.settings['dark'] == true;
        final locale = (state.settings['locale'] ?? 'he').toString();
        final seed = const Color(0xFF0E7C86);
        ThemeData theme(Brightness b) {
          final base = ThemeData(
            useMaterial3: true,
            brightness: b,
            colorScheme: ColorScheme.fromSeed(seedColor: seed, brightness: b),
          );
          final scale = senior ? 1.35 : 1.0;
          return base.copyWith(
            textTheme: base.textTheme.apply(fontSizeFactor: scale),
            filledButtonTheme: FilledButtonThemeData(
              style: FilledButton.styleFrom(
                minimumSize: Size(0, senior ? 72 : 52),
                textStyle: TextStyle(fontSize: senior ? 24 : 17, fontWeight: FontWeight.bold),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              ),
            ),
            cardTheme: CardThemeData(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              elevation: 1,
            ),
          );
        }

        return MaterialApp(
          title: 'MedTempo',
          debugShowCheckedModeBanner: false,
          theme: theme(Brightness.light),
          darkTheme: theme(Brightness.dark),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          locale: Locale(locale),
          supportedLocales: const [Locale('he'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (context, child) => Directionality(
            textDirection: locale == 'he' ? TextDirection.rtl : TextDirection.ltr,
            child: child!,
          ),
          home: HomeShell(state: state, notifications: notifications),
        );
      },
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.state, required this.notifications});
  final AppState state;
  final NotificationService notifications;
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int tab = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeOnboard());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _maybeOnboard() async {
    final s = S((widget.state.settings['locale'] ?? 'he').toString());
    if (widget.state.meds.isNotEmpty || widget.state.settings['onboarded'] == true) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('MedTempo'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(s.freeBanner, style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              Text(s.t(
                  'מזינים תרופות והוראות בדיוק לפי המרשם, והמנוע החכם מחשב לוח נטילה שמכבד כל אילוץ — לפני אוכל, מרווח בין תרופות, חלון שעות — ומסביר כל שעה.',
                  'Enter medications exactly as prescribed; the smart engine computes a schedule honoring every constraint and explains each time.')),
              const SizedBox(height: 12),
              Text(s.disclaimer),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(s.t('הבנתי, מתחילים', 'Got it')),
          ),
        ],
      ),
    );
    widget.state.settings['onboarded'] = true;
    await widget.state.save();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final senior = state.settings['senior'] == true;
    final s = S((state.settings['locale'] ?? 'he').toString());
    final pages = <Widget>[
      TodayScreen(state: state, notifications: widget.notifications),
      MedsScreen(state: state),
      if (!senior) ScheduleScreen(state: state, notifications: widget.notifications),
      if (!senior) HistoryScreen(state: state),
      SettingsScreen(state: state, notifications: widget.notifications),
    ];
    if (tab >= pages.length) tab = 0;
    return Scaffold(
      appBar: AppBar(
        title: const Text('MedTempo', style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            tooltip: s.t('מצב מבוגרים', 'Senior mode'),
            icon: Icon(senior ? Icons.accessibility_new : Icons.person),
            onPressed: () async {
              state.settings['senior'] = !senior;
              tab = 0;
              await state.save();
            },
          ),
        ],
      ),
      body: pages[tab],
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: [
          NavigationDestination(icon: const Icon(Icons.today), label: s.today),
          NavigationDestination(icon: const Icon(Icons.medication), label: s.meds),
          if (!senior)
            NavigationDestination(icon: const Icon(Icons.auto_awesome), label: s.smartSchedule),
          if (!senior)
            NavigationDestination(icon: const Icon(Icons.history), label: s.history),
          NavigationDestination(icon: const Icon(Icons.settings), label: s.settings),
        ],
      ),
    );
  }
}

/// Schedule local notifications for today's remaining approved doses.
Future<void> rescheduleNotifications(
    AppState state, NotificationService notifications) async {
  if (state.settings['notifications'] != true) return;
  await notifications.cancelAll();
  final now = DateTime.now();
  final doses = state.dosesFor(now);
  var id = 1000;
  for (final d in doses) {
    final minutes = (d['minutes'] as num).toInt();
    final when = DateTime(now.year, now.month, now.day, minutes ~/ 60, minutes % 60);
    if (when.isAfter(now) && state.doseStatus(d['id'].toString(), now) == 'pending') {
      await notifications.scheduleDose(
        id: id++,
        title: '${d['name']} — ${d['time']}',
        body: [d['dose'], d['dosage']]
            .where((e) => e != null && e.toString().isNotEmpty)
            .join(' · '),
        when: when,
      );
    }
  }
}

String fmtCountdown(Duration d, S s) {
  if (d.isNegative) return s.t('עכשיו', 'now');
  final h = d.inHours, m = d.inMinutes % 60;
  if (h > 0) return s.t('בעוד $h שעות ו־$m דקות', 'in ${h}h ${m}m');
  return s.t('בעוד $m דקות', 'in ${m}m');
}

void copyText(BuildContext context, String text, String doneMsg) {
  Clipboard.setData(ClipboardData(text: text));
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(doneMsg)));
}

String engineStatusHe(String status, S s) {
  switch (status) {
    case 'Optimal':
      return s.t('אופטימלי (הוכח)', 'Optimal (proven)');
    case 'Feasible':
      return s.t('תקין', 'Feasible');
    case 'Infeasible':
      return s.t('אין פתרון תקין', 'No valid solution');
    case 'Invalid Input':
      return s.t('קלט לא תקין', 'Invalid input');
    case 'Timeout':
      return s.t('החישוב לא הסתיים בזמן', 'Timed out');
    default:
      return s.t('תקלה פנימית', 'Internal error');
  }
}

String todayKey() => dateKey(DateTime.now());
