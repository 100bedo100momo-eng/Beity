# بيتنا — Flutter Android

هذا المجلد هو التطبيق الأصلي لـ Android، وليس WebView. تطبيق الويب في الجذر يظل مرجعًا بصريًا/وظيفيًا، و`../supabase/schema.sql` هو مصدر الحقيقة للجداول وRLS.

## المتطلبات

- Flutter stable 3.29 أو أحدث متوافق مع Dart 3.5+
- Android SDK وJDK 17
- مشروع Supabase نفسه الذي يشغّل `supabase/schema.sql`

## تشغيل محلي

```bash
cd flutter
cp .env.example .env # للتوثيق فقط؛ Flutter يقرأ القيم من --dart-define
flutter pub get
flutter run \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_ANON_KEY
```

من دون قيم Supabase يبدأ وضع عرض محلي ببيانات تجريبية حتى يمكن مراجعة الشاشات وoffline-first. في نسخة الإنتاج يجب تمرير القيم إلى `flutter build apk` وعدم وضعها في Git.

## التحقق والبناء

```bash
flutter analyze
flutter test
flutter build apk --release \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_ANON_KEY
```

الـ GitHub Action في `../.github/workflows/build-apk.yml` ينفذ `pub get` و`analyze` والاختبارات ثم يرفع `app-release.apk` كـ artifact. لا يحتاج الـ APK إلى أسرار توقيع في CI؛ عند وجود `android/keystore.properties` يستخدم signing production، وإلا يستخدم debug signing القابل للاستبدال.

## Supabase وAuth

1. شغّل `supabase/schema.sql` مرة واحدة في المشروع الحالي فقط؛ لا توجد schema بديلة داخل Flutter.
2. فعّل تأكيد البريد في Supabase Auth.
3. أضف `baytna://auth-callback` إلى Additional Redirect URLs.
4. تسجيل Google، إن فُعّل في Supabase، يستخدم نفس deep link.

`baytna://auth-callback` معرف في `android/app/src/main/AndroidManifest.xml`. تسجيل الدخول وإعادة كلمة السر يعتمدان على `supabase_flutter` وPKCE.

## التخزين والمزامنة

- كل صف يُقرأ أولًا من SQLite/Drift، ويظل متاحًا عند انقطاع الشبكة.
- أي كتابة محلية تُحفظ في الصف المحلي ثم تُضاف إلى `outbox` بترتيب FIFO.
- `SyncService` يرسل عنصرًا واحدًا في كل مرة، يعيد المحاولة بتأخير متزايد، ويوقف الطابور عند تعارض أو خطأ غير قابل للإعادة ويضعه في `needs_review`.
- `ledger_entries` و`entry_comments` append-only مع فحص idempotency قبل الإرسال.
- حقول `version` في `goals` و`bill_templates` و`budgets` تفحص نسخة السيرفر قبل التحديث.
- Realtime وconnectivity يعيدان تشغيل المزامنة، لكن التطبيق لا يعتمد عليهما لقراءة البيانات المحفوظة.
- كل مبالغ المال `int` بالقروش؛ مثلًا `1250` = `12.50 EGP`. لا يوجد `double` في parsing أو التخزين المالي.

## الإشعارات

الفواتير تحفظ موعد تذكير محليًا عبر `flutter_local_notifications` وtimezone Africa/Cairo. Edge Functions الحالية في Supabase تظل مصدر إشعارات السيرفر عند عودة الشبكة؛ لا يحتاج التشغيل المحلي إلى FCM.

## Release signing

أنشئ الملف محليًا فقط ولا تحفظه:

```properties
storeFile=/absolute/path/to/baytna-upload.jks
storePassword=...
keyAlias=baytna
keyPassword=...
```

احفظه باسم `android/keystore.properties`. القالب يختار signing هذا الملف تلقائيًا، والملف مدرج في `.gitignore`.

## الفرق عن الويب

- Flutter يستخدم SQLite/Drift بدل IndexedDB/Dexie، وRiverpod بدل Zustand.
- التنقل Material 3 أصلي مع RTL، و`NavigationBar` وAndroid deep links بدل React Router/PWA.
- الصور/المرفقات المحلية لها مسار SQLite جاهز؛ رفع Storage يمكن إضافته على نفس outbox دون تغيير جداول Supabase.
- الويب ما زال موجودًا للاختبار المرجعي ولا يتم تحميله داخل APK.
