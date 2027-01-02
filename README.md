# Liberty Chat

تطبيق اجتماعي عربي للملفات الشخصية والغرف والمحادثات النصية وإدارة المجتمع.

## الملفات الرئيسية
- `index.html`: واجهة التطبيق.
- `admin.html`: لوحة الإدارة.
- `supabase/`: مخططات قاعدة البيانات وترقياتها.
- `assets/`: صور وهوية التطبيق.
- `capacitor.config.json`: إعدادات تغليف Android.

## ربط قاعدة البيانات

المشروع يستخدم Supabase للمصادقة وقاعدة البيانات والتخزين والتحديثات الفورية. جداول التطبيق تحمل البادئة `liberty_` حتى لا تتعارض مع الجداول الأخرى في مشروع Supabase.

نفّذ ملفات SQL في Supabase SQL Editor بالترتيب التالي، مع مراجعة نتيجة كل خطوة قبل الانتقال إلى التالية:

1. `supabase/complete-setup.sql`
2. `supabase/admin-console.sql`
3. `supabase/features-upgrade.sql`
4. `supabase/admin-permissions-wallet.sql`
5. `supabase/production-baseline.sql`
6. `supabase/2027-01-01-integrity-playback-upgrade.sql`
7. `supabase/room-visibility-upgrade.sql`
8. `supabase/admin-rpc-alignment.sql`
9. `supabase/2027-01-02-profile-trigger-and-admin-read-hardening.sql`
10. `supabase/2027-01-02-enforce-granular-moderation-permissions.sql`
11. `supabase/2027-01-02-enforce-announcement-and-room-member-permissions.sql`
12. `supabase/2027-01-02-owner-deepseek-rate-limit.sql`
13. `supabase/2027-01-02-owner-ai-capability.sql`
14. `supabase/2027-01-02-harden-duplicate-room-policies.sql`
15. `supabase/2027-01-02-fix-room-read-policy-recursion.sql`
16. `supabase/2027-01-02-use-security-definer-ban-helpers-in-rls.sql`

لا تنفذ ملف `schema.sql` مرة أخرى كبديل عن ملفات الترقية؛ فهو نسخة الأساس نفسها تقريباً وليس سجل ترحيلات منفصلاً.

بعد تشغيل SQL:
- أنشئ حساب المالك عبر Auth أولاً.
- أضف UUID الخاص به إلى `public.liberty_admins` بدور `owner` من SQL Editor.
- لا تمنح دور owner لأي مستخدم آخر.
- فعّل Google وEmail وPhone من إعدادات Authentication، وأضف روابط OAuth/Deep Link الصحيحة إلى قائمة Redirect URLs في Supabase وGoogle Cloud.
- لا تضع مفاتيح service_role أو أسرار OAuth في ملفات الواجهة.

## غرف البداية\n\nلتجهيز مساحة المجتمع بعد إنشاء حساب المالك، نفّذ `supabase/seed-starter-rooms.sql` مرة واحدة. السكربت آمن لإعادة التشغيل ولا يكرر أسماء الغرف الموجودة.\n\n## الوظائف الموجودة في قاعدة البيانات
- ملفات المستخدمين والصور والأعمار.
- الغرف وأدوار owner/moderator/member.
- إضافة مالك الغرفة تلقائياً كأول عضو.
- الرسائل النصية وسياسات RLS.
- قوائم الإدارة والحظر والإعلانات وصلاحيات المسؤولين، مع صلاحية مستقلة لفتح وإغلاق الغرف.
- محفظة الذهب وسجل المعاملات ومستويات VIP.
- تخزين أغلفة الغرف وخلفياتها والملفات الصوتية.
- حالة تشغيل الموسيقى المشتركة وتحديثاتها الفورية بعد تطبيق ترقية المزامنة.

## حدود يجب عدم الخلط بينها وبين الوظائف المكتملة
- مزامنة تشغيل/إيقاف موسيقى الغرفة تعتمد على تطبيق ترقية قاعدة البيانات الجديدة، وتحتاج اختباراً عملياً على جهازين.
- المحادثة الصوتية الحية تحتاج مشروع LiveKit Cloud وإضافة المفاتيح إلى Supabase Edge Functions، كما موضح في قسم الإعداد أدناه.
- تسجيل Google يحتاج إعداد OAuth مطابقاً لحزمة Android والنطاق المنشور.
- نجاح بناء APK لا يثبت وحده أن مصادقة Supabase أو سياسات قاعدة البيانات تعمل؛ يلزم اختبارها بحساب مالك وحساب مستخدم عادي.

## تفعيل الصوت المباشر في الغرف

1. أنشئ مشروع LiveKit Cloud أو شغّل خادم LiveKit، ثم احصل على `LIVEKIT_URL` و`LIVEKIT_API_KEY` و`LIVEKIT_API_SECRET`.
2. ضع الأسرار في مشروع Supabase:

```bash
supabase secrets set \
  LIVEKIT_URL="wss://..." \
  LIVEKIT_API_KEY="..." \
  LIVEKIT_API_SECRET="..."
```

3. انشر Edge Function:

```bash
supabase functions deploy liberty-livekit-token
supabase functions deploy liberty-deepseek-assistant
```

4. لا تضع `LIVEKIT_API_SECRET` داخل `index.html` أو أي ملف عميل Android.
5. افتح الغرفة وسجّل الدخول، ثم اضغط `انضم للصوت`. الميكروفون يطلب إذناً من المتصفح أو Android عند أول انضمام.

## نشر الصوت تلقائياً بعد توفر بيانات LiveKit

بعد تسجيل الدخول إلى Supabase CLI، نفّذ:

```bash
npx supabase@latest login
./scripts/deploy-livekit.sh "wss://..." "api-key" "api-secret"
```

السكريبت ينشر Edge Function ويضع الأسرار في Supabase؛ لا يكتب الأسرار في Git.

## مساعد DeepSeek داخل لوحة الإدارة

- وظيفة Edge Function باسم `liberty-deepseek-assistant` منشورة على Supabase مع التحقق من JWT.
- الوصول محصور بحساب المالك (دور `owner`) ويُرفض أي حساب آخر برمز HTTP 403.
- الحد الأقصى 10 طلبات لكل مالك خلال دقيقة واحدة، ويُرفض الطلب الحادي عشر برمز HTTP 429.
- أضف `DEEPSEEK_API_KEY` من Supabase Dashboard → Project Settings / Edge Functions Secrets (أو صفحة Secrets المتاحة في مشروعك). لا تضع المفتاح في GitHub أو HTML أو APK.
- افتح `admin.html` بحساب المالك ثم تبويب **مساعد DeepSeek AI**. إذا لم يُضبط المفتاح، ستظهر رسالة إعداد ناقص من الخادم.

## تفعيل LiveKit

وظيفة `liberty-livekit-token` منشورة على Supabase مع التحقق من JWT. لإتاحة الصوت الحقيقي، أضف الأسرار التالية من إعدادات Edge Functions Secrets في Supabase:
- `LIVEKIT_URL`
- `LIVEKIT_API_KEY`
- `LIVEKIT_API_SECRET`

بعد ضبطها، اختبر دخول الصوت من جهازين وحسابين مختلفين. لا تعتبر وجود زر الصوت دليلاً على عمل المكالمة حتى ينجح اختبار جهازين.

## Android
يتم إنشاء APK تجريبي عبر GitHub Actions عند تحديث ملفات التطبيق. يُرفع الناتج كـ Artifact باسم `Liberty-Chat-Android-APK` بعد نجاح البناء. لا تعتبر النسخة جاهزة للنشر العام قبل اختبار الدخول والغرف والصلاحيات على جهاز فعلي.

## الأمان
لا تشارك كلمة المرور أو مفاتيح Supabase السرية. المفتاح العام publishable/anon فقط هو الذي يمكن وضعه في تطبيق العميل مع تفعيل سياسات RLS الصحيحة. أي ميزة تتضمن أموالاً حقيقية أو سحباً أو مراهنات تحتاج مراجعة قانونية وترخيصاً مناسباً.


## إصلاح تسجيل الدخول عبر Google

راجع [دليل تشخيص Google OAuth بالعربية](docs/google-oauth-troubleshooting-ar.md). سجلات Supabase أظهرت خطأ `invalid_client` بسبب Google Client Secret غير صالح؛ لا تضع السر في ملفات الواجهة أو GitHub.
