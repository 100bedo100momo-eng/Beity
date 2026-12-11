# بيتنا — فلوسنا في بيت واحد

تطبيق PWA عربي RTL للحافظة المالية المشتركة بين زوجين فقط. الواجهة Mobile-first، والأرقام محفوظة كأعداد صحيحة بالقروش، والدفتر المحلي يشتغل قبل الشبكة باستخدام Dexie وOutbox FIFO.

## تشغيل سريع

```bash
npm i
cp .env.example .env
npm run dev
```

يفتح Vite على `http://localhost:5173`. لو متغيرات Supabase مش موجودة، التطبيق يفتح **وضع العرض المحلي** ببيانات بيت تجريبية محفوظة في IndexedDB؛ ده مقصود عشان الشاشة تشتغل من أول مرة ومن غير انتظار شبكة. عند ضبط المفاتيح ينتقل مسار Auth وRPC للمشروع الحقيقي.

أوامر التحقق:

```bash
npm run typecheck
npm test
npm run test:sql
npm run build
# بعد تثبيت متصفح Playwright مرة واحدة:
npx playwright install chromium
npm run test:e2e
```

## إعداد Supabase

1. أنشئ مشروعًا جديدًا على [supabase.com](https://supabase.com).
2. افتح SQL Editor وشغّل `supabase/schema.sql` مرة واحدة كاملًا. الملف ينشئ الجداول، الـ enums، RLS، الـ views، الدوال، Realtime، Storage، والفئات الأساسية. لا تستخدم `service_role` في الواجهة.
3. من Authentication فعّل Email provider، وفعّل **Confirm email**. رابط إعادة كلمة السر يعتمد على `SITE_URL` وRedirect URL الخاصين بالتطبيق.
4. من Database → Extensions فعّل `pg_cron`. آخر جزء من schema يسجل jobs إنشاء الفواتير والتذكيرات والتنظيف. لو شغّلت schema في مشروع فيه jobs قديمة، احذف job بنفس الاسم أولًا لتفادي تكرار الجدولة.
5. انسخ المفاتيح إلى `.env`:

```dotenv
VITE_SUPABASE_URL=https://YOUR_PROJECT.supabase.co
VITE_SUPABASE_ANON_KEY=YOUR_ANON_KEY
VITE_VAPID_PUBLIC_KEY=YOUR_VAPID_PUBLIC_KEY
```

ثم أعد تشغيل Vite. الجلسة في Supabase مفعّل لها `persistSession` و`autoRefreshToken`، والبيانات المحلية لا تعتمد على نجاح الاتصال.

## Web Push وVAPID

ولّد مفاتيح VAPID مرة واحدة على جهازك:

```bash
npx web-push generate-vapid-keys
```

ضع المفتاح العام في `VITE_VAPID_PUBLIC_KEY`، والمفاتيح السرية في Supabase Secrets فقط:

```bash
supabase secrets set \
  VAPID_PUBLIC_KEY="..." \
  VAPID_PRIVATE_KEY="..." \
  VAPID_SUBJECT="mailto:you@example.com"
```

انشر Edge Function:

```bash
supabase functions deploy send-push --no-verify-jwt
```

في Supabase Dashboard أنشئ **Database Webhook**:

- Table: `public.notifications`
- Event: `INSERT`
- Type: HTTP Request
- URL: `https://YOUR_PROJECT.supabase.co/functions/v1/send-push`
- Headers: `Content-Type: application/json` و`Authorization: Bearer YOUR_ANON_KEY` إن طلبت لوحة Supabase ذلك.

`send-push` يقرأ اشتراكات `recipient_id`، يخفي المبلغ عند تفعيل `hide_amounts_in_push`، يفتح `/feed?entry=ID` عند الضغط، ويمسح الاشتراك عند 404 أو 410. الإشعارات تحتاج إنترنت؛ أما التذكيرات التي فاتت أوفلاين فتظهر داخل التطبيق.

## النشر

### Vercel

```bash
npm i -g vercel
vercel
vercel env add VITE_SUPABASE_URL
vercel env add VITE_SUPABASE_ANON_KEY
vercel env add VITE_VAPID_PUBLIC_KEY
vercel --prod
```

Build command: `npm run build`، وOutput directory: `dist`.

### GitHub Actions — بناء APK Flutter أصلي

يوجد workflow مستقل في `.github/workflows/build-apk.yml` يبني التطبيق الأصلي الموجود في `flutter/`، وليس WebView. ينفذ `flutter pub get` و`flutter analyze` والاختبارات ثم `flutter build apk --release`، ويعمل عند push أو Pull Request إلى `main`، أو يدويًا عبر `workflow_dispatch`.

بعد نجاح التشغيل، نزّل الملف من **Artifacts** باسم `Baytna-flutter-apk-<commit-sha>`. ويمكن تشغيله يدويًا من جهاز فيه GitHub CLI:

```bash
gh workflow run build-apk.yml --ref arena/6145ced4-beity
```

القيم الاختيارية `SUPABASE_URL` و`SUPABASE_ANON_KEY` تُمرر من GitHub Secrets إلى `--dart-define` ولا تُحفظ في Git. إعداد release signing الحقيقي يتم محليًا عبر `flutter/android/keystore.properties` غير الملتزم؛ الـCI يستخدم debug signing قابلًا للاستبدال إذا لم تُضف أسرار signing.

تعليمات التشغيل والفروقات عن الويب في `flutter/README.md`. الغلاف القديم في `android/` و`scripts/build-apk.sh` محفوظان كمرجع للنسخة الويب السابقة ولا يدخلان في APK Flutter.

### Netlify أو Cloudflare Pages

- Build command: `npm run build`
- Publish directory: `dist`
- أضف متغيرات `VITE_*` في إعدادات المشروع.
- فعّل SPA fallback إلى `/index.html` إذا كانت المنصة لا تفعّله تلقائيًا.

## كيف يمنع التطبيق فقد أو تكرار العمليات؟

- كل كتابة تنزل أولًا إلى IndexedDB (`ledger`) ثم إلى `outbox` مرتبة FIFO.
- `uuidv7` يتولد على الجهاز قبل الإرسال؛ صفوف الدفتر والتعليقات تستخدم INSERT idempotent، وتعارض نفس UUID يُعتبر نجاحًا بدل UPDATE على دفتر immutable.
- Web Locks يمنع مزامنتين في نفس الوقت، وBroadcastChannel يخبر التابات الأخرى.
- المزامنة تتحاول عند الفتح، `online`، `visibilitychange`، كل 30 ثانية، وبعد رسالة Realtime. الشبكة الحقيقية تتأكد عبر `server_time()` في المسار المتصل.
- الدفتر append-only. التعديل والعكس صفوف جديدة، والرصيد يحسب من `v_active_entries` فقط.
- فشل الشبكة يعيد المحاولة بـ exponential backoff، وأخطاء الصلاحية/التعارض تنتقل إلى `/review` بدل التكرار اللانهائي.
- السحب يستخدم نافذة تداخل خمس دقائق ويسجل checksum يوميًا قبل إعلان الحالة متزامنة.
- الوقت المعروض والتقارير يعتمد على `occurred_at` بتوقيت `Africa/Cairo`، وكل صف يحتفظ بـ `created_at_device` و`tz_offset_minutes` و`server_received_at`.
- مبلغ أكبر من `large_amount_minor` يطلب تأكيدًا. التقسيم يرفض إذا لم يساوِ المبلغ بالقروش.
- الإيصال يُضغط WebP محليًا ويُرفع قبل إدخال صف الدفتر، فلا يبقى رابط Object URL مؤقتًا داخل البيانات.

## بنية مهمة

```text
src/core/{ledger,money,time,sync,ids}   حسابات صافية واختبارات
src/data/local                         Dexie + seed + outbox
src/data/remote                        Supabase اختياري بدون service_role
src/ui/{icons,painters}                 SVGs بخط واحد ورسومات البيت
src/features                           نقاط التوسع للميزات
public/                                 manifest وfavicon وأيقونات PWA
flutter/lib/core                       إعدادات وثيم وSQLite/Drift وRiverpod
flutter/lib/data                       Supabase repository وSync FIFO وبيانات محلية
flutter/lib/features                   شاشات Flutter الأصلية وMaterial 3 RTL
flutter/android                        applicationId وdeep link وrelease signing
supabase/schema.sql                     المرجع النهائي للـ backend
supabase/functions/send-push            Edge Function للإشعارات
```

### ملاحظات التشغيل

- الأيقونات والرسومات SVG مرسومة داخل المشروع، والخطوط `Marhey` و`Amiri` و`Alexandria` محلية عبر `@fontsource`؛ لا يوجد Google Fonts CDN.
- `vite-plugin-pwa` يعمل بوضع `injectManifest` مع `registerType: prompt`. لا يعمل Reload تلقائيًا وسط كتابة؛ يظهر شريط «فيه نسخة أحدث، حدّث بأمان».
- التصدير CSV جاهز. زر PDF يستخدم Print Preview في المتصفح ليحفظ نسخة مشاركة خفيفة بدون مكتبة ثقيلة أو اتصال.
- قفل PIN يُخزّن SHA-256 ويقفل الواجهة بعد دقيقة في الخلفية؛ هو قفل واجهة فقط، وليس بديلًا لتشفير الجهاز أو حماية حساب Supabase.
- لمتصفح iPhone: افتح من Safari ثم مشاركة ثم «إضافة إلى الشاشة الرئيسية»؛ Web Push لا يعمل قبل التثبيت في iOS 16.4+.
