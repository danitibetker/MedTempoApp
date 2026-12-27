# ארכיטקטורה — MedTempo Flutter

## שכבות
- **Domain (טהור):** `lib/engine/scheduler.dart` (CSP: backtracking + MRV + arc-consistency + branch-and-bound, סטטוסים Optimal/Feasible/Infeasible/Invalid/Timeout, הסברים בעברית, What-If) ו-`lib/engine/validator.dart` (מאמת עצמאי שגוזר אילוצים מהקלט הגולמי). אין תלות ב-Flutter, DB או התראות — ניתן לבדיקה ולשימוש חוזר.
- **Application:** `lib/models/app_state.dart` — מצב, חישוב הצעה, אישור, סימון מנות, היצמדות, תחזית מלאי, גרסאות לוח, ייצוא/ייבוא.
- **Data:** `lib/data/store.dart` (SQLite), `lib/data/notifications.dart` (התראות מקומיות iOS/Android).
- **Presentation:** `lib/main.dart` (ערכת נושא, RTL, מצב מבוגרים) + `lib/ui/screens.dart` + `lib/ui/strings.dart` (עברית/אנגלית).

## החלטות
- ChangeNotifier במקום Riverpod: משתמש יחיד, offline, מינימום תלויות.
- SQLite עם מסמך JSON מגורסן + טבלת היסטוריה: פשוט, עמיד לשינויי סכמה, גיבוי בקובץ אחד.
- התראות מקומיות בלבד: בלי שרת אין Push מרוחק ואין התראת מטפל מרחוק — זה מחיר הפרטיות והחינמיות, מתועד למשתמש.
- מזהה אפליקציה יציב: `com.medtempo.app`. חתימת release: כרגע מפתח debug/מקומי לבדיקה אישית; לפרסום בחנויות נדרש keystore קבוע שיישמר אצל דנית (ראו דוח הבדיקות/מגבלות).

## מגבלות ידועות
- iOS build דורש macOS — לא אפשרי בסביבת Linux זו; מסלולים ועלויות ב-`ios-installation-he.md`.
- הסברי המנוע בעברית גם בממשק אנגלי.
- אופטימליות בתוך רזולוציית 5 דקות; חישוב ליום אחד בכל פעם.
- התראות: תלויות הרשאות, חיסכון סוללה ויצרן; Force Stop מבטל תזכורות עד פתיחה מחדש (אנדרואיד). אין הבטחת מסירה.
- אין סנכרון בין מכשירים; שיתוף מטפל בייצוא/ייבוא ידני.
