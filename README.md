# MedTempo — Flutter (iOS + Android, קוד משותף אחד)

אפליקציית ניהול תרופות חכמה, חינמית לגמרי, בלי פרסומות ובלי חשבון.
הלב: **Intelligent Medication Scheduling Engine** — מנוע CSP דטרמיניסטי
שמחשב לוח נטילה מהוראות ואילוצים מאומתים בלבד, מאמת אותו במאמת עצמאי,
מסביר כל שעה בעברית, ומתריע על התנגשויות בלי להפר אף אילוץ רפואי.

## מה יש כאן
- `lib/engine/` — מנוע התזמון + מאמת עצמאי, Dart טהור, בלי תלות UI/DB/התראות (פורט של `../smartmed/scheduler.js` + `validator.js`).
- `lib/models/app_state.dart` — מצב האפליקציה, היצמדות, תחזית מלאי, ייצוא/ייבוא למטפל.
- `lib/data/` — אחסון SQLite מקומי (offline-first) והתראות מקומיות.
- `lib/ui/` — מסכים: היום, תרופות + אשף, לוח חכם (חישוב/התנגשויות/What-If/גרסאות), היסטוריה, הגדרות. עברית RTL + אנגלית, מצב רגיל + מצב מבוגרים, בהיר/כהה.
- `test/` — בדיקות מנוע, מאמת, property-based, benchmark 50 תרופות, widget RTL, זרימה מלאה + persistence.
- `.github/workflows/` — CI לבדיקות + APK/AAB, ו-workflow iOS/TestFlight מוכן לחיבור חשבון Apple Developer.
- `docs/` — התקנת iPhone (מסלולים ועלויות), התקנת אנדרואיד, ארכיטקטורה, דוח בדיקות.

## בנייה
```bash
flutter pub get
flutter test
flutter build apk --release      # אנדרואיד להתקנה ישירה
flutter build appbundle --release # ל-Google Play בעתיד
# iOS: דורש macOS/Xcode או CI עם macOS runner + חשבון Apple Developer.
# ראו docs/ios-installation-he.md
```

## בחירות טכנולוגיות
- Flutter + Material 3, קוד אחד לאייפון ולאנדרואיד.
- מצב: `ChangeNotifier` מובנה במקום Riverpod — אפליקציית משתמש יחיד offline, פחות תלויות, פחות סיכון גרסאות. מתועד וניתן להחלפה.
- אחסון: SQLite (`sqflite`) — מסמך מצב מגורסן + טבלת היסטוריה append-only.
- התראות: `flutter_local_notifications` + `timezone`, מקומיות בלבד, בלי שרת.
- בלי backend, בלי חשבון, בלי פרסומות: הנתונים נשארים במכשיר; שיתוף עם מטפל בייצוא/ייבוא JSON.

## בטיחות רפואית
כלי ארגוני בלבד. לא ממציא הוראות, מינונים או אינטראקציות; ״קיבה ריקה״ בלי מרווח מאומת חוסם לוח; קיבוץ תרופות רק באימות מפורש; לוח חדש נכנס לתוקף רק באישור מפורש אחרי אימות מול רופא/רוקח. אין הבטחה למסירת התראות — חובה בדיקה על המכשיר האמיתי.
