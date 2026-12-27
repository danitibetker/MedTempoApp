/// Minimal he/en localization. Hebrew is the primary language; English is a
/// full alternative for main UI labels. Medical explanations from the engine
/// are Hebrew (documented limitation).
class S {
  S(this.locale);
  final String locale;
  bool get he => locale == 'he';
  String t(String heText, String enText) => he ? heText : enText;

  String get appName => 'MedTempo';
  String get today => t('היום', 'Today');
  String get meds => t('תרופות', 'Medications');
  String get smartSchedule => t('לוח חכם', 'Smart schedule');
  String get history => t('היסטוריה', 'History');
  String get settings => t('הגדרות', 'Settings');
  String get nextDose => t('התרופה הבאה', 'Next dose');
  String get taken => t('לקחתי', 'I took it');
  String get snooze => t('הזכר לי שוב', 'Remind me again');
  String get missed => t('לא נלקחה', 'Missed');
  String get addMed => t('הוספת תרופה', 'Add medication');
  String get compute => t('חשב לוח אוטומטי', 'Compute schedule');
  String get approve => t('אישור הלוח', 'Approve schedule');
  String get freeBanner => t(
      'חינמי לגמרי · בלי פרסומות · בלי חשבון · הנתונים נשארים במכשיר',
      'Completely free · No ads · No account · Data stays on device');
  String get disclaimer => t(
      'MedTempo היא כלי ארגוני בלבד ואינה תחליף לייעוץ רפואי. יש להזין הוראות בדיוק לפי המרשם ולאמת כל לוח מול רופא או רוקח.',
      'MedTempo is an organizational tool only and not a substitute for medical advice. Enter instructions exactly as prescribed and verify every schedule with a doctor or pharmacist.');
}
