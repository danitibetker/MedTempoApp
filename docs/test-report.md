# דוח בדיקות — MedTempo Flutter (27.12.2026)

סביבה: Linux, Flutter 3.38.5 / Dart 3.10.4, JDK 17, Android SDK 35+36.
אין macOS/Xcode בסביבה — בניית iOS מקומית בלתי אפשרית (ראו ios-installation-he.md).

## Passed
- `flutter analyze`: אין שגיאות (רק info על deprecation של DropdownButtonFormField.value).
- `flutter test`: **18/18 עברו**
  - מנוע CSP (16): שעה קבועה, לפני ארוחה עם מרווח, קיבה ריקה בלי מרווח חסומה, הפרדה בין תרופות, התנגשות עם הסבר, תלות מעגלית, יחד לא מאומת/מאומת, כל X שעות, מנה שנלקחה לא מוזזת, דטרמיניזם, What-If, קלט לא תקין, שגרת סוף שבוע, property-based (40 מקרים, seed 42, כל לוח עובר מאמת עצמאי), benchmark 50 תרופות (~8ms), מאמת תופס לוח מפר ידני.
  - Widget/זרימה (2): מסך עברית RTL מרונדר; זרימה מלאה — הוספת תרופה, חישוב, אימות, אישור, סימון נטילה, מלאי מתעדכן, היצמדות 100%, persistence ב-SQLite אחרי טעינה מחדש, ייצוא/ייבוא JSON למטפל.

## Blocked
- **בניית APK מקומית:** Gradle לא מצליח להוריד פלאגינים מ-plugins.gradle.org דרך ה-proxy המאומת של סביבת הפיתוח (החיבור נופל; curl ו-Java רגיל כן עובדים). זו מגבלת סביבה, לא קוד: ה-CI ב-`.github/workflows/ci.yml` בונה APK + AAB ומריץ את כל הבדיקות בכל push. כדי לקבל APK: לחבר את הפרויקט ל-GitHub (חינם) ולהוריד את ה-artifact, או Codemagic.
  - הערה טכנית שנמצאה בדרך: בסביבה זו חובה `-Djava.net.preferIPv4Stack=true` ל-Gradle (IPv6 שובר תקשורת daemon), וכבר מוגדר ב-`android/gradle.properties`.
- **בניית iOS / IPA:** אין macOS. מסלולים ועלויות ב-ios-installation-he.md. לא הומצא IPA ולא לינק התקנה.

## Not Executed
- התקנה ובדיקה על iPhone/Android אמיתיים, התראות על מכשיר אמיתי (מסך כבוי, אתחול, חיסכון סוללה), TalkBack/VoiceOver, חתימת release לחנויות.
- חתימה: ה-APK מה-CI ייחתם במפתח debug כברירת מחדל של תבנית Flutter — מתאים לבדיקה אישית והתקנה ישירה, לא ל-Google Play. לפרסום נדרש keystore קבוע בבעלות דנית + חשבון מפתח ($25 חד־פעמי) ו-Apple Developer ($99/שנה) ל-iOS.

## מגבלות ידועות
- הסברי מנוע בעברית גם בממשק אנגלי.
- אין סנכרון/התראת מטפל מרחוק (בלי שרת); שיתוף בייצוא/ייבוא.
- התראות מקומיות תלויות הרשאות ויצרן; אין הבטחת מסירה.
