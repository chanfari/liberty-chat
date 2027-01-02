# إصلاح تسجيل الدخول باستخدام Google

## نتيجة التشخيص

سجلات Supabase أظهرت أن طلب OAuth يصل إلى Google ثم يرجع إلى Supabase، لكن تبادل authorization code يفشل بالخطأ:

`invalid_client: The provided client secret is invalid`

هذا يعني أن Google OAuth Client Secret المحفوظ في إعدادات مزود Google داخل Supabase غير صحيح أو لم يعد مطابقاً للـ OAuth client في Google Cloud. لا تعالج المشكلة بتغيير كود زر الدخول أو بإضافة Redirect URL عشوائياً.

## خطوات الإصلاح

1. افتح Google Cloud Console ثم المشروع المرتبط بتطبيق Liberty Chat.
2. اذهب إلى **APIs & Services → Credentials**.
3. افتح OAuth 2.0 Client ID من النوع **Web application** الذي يستخدمه Supabase.
4. انسخ قيمة **Client secret** الحالية. إذا كانت قديمة أو تم تدويرها، أنشئ secret صالحاً لنفس OAuth client.
5. افتح Supabase Dashboard → مشروع Liberty Chat → **Authentication → Sign In / Providers → Google**.
6. تأكد أن Google Provider مفعّل، وأن **Client ID** هو نفس Web Client ID، ثم ألصق **Client secret** الصحيح واحفظ.
7. في Google Cloud ضمن **Authorized redirect URIs** أضف بالضبط callback URL الذي يعرضه Supabase في إعدادات Google Provider. لا تخمّنه ولا تستبدله برابط GitHub Pages.
8. في Supabase → **Authentication → URL Configuration** تأكد أن عناوين الرجوع التي يستعملها التطبيق موجودة في **Redirect URLs**، ومنها:
   - `https://chanfari.github.io/liberty-chat/`
   - `https://chanfari.github.io/liberty-chat/admin.html`
   - `com.libertychat.app://login-callback` لتطبيق Android إذا كان هذا هو deep link المعتمد في النسخة المثبتة.
9. احفظ الإعدادات، ثم جرّب تسجيل الدخول مرة واحدة من الموقع. بعد ذلك افحص Auth Logs: يجب ألا يظهر خطأ `invalid_client`.

## قواعد أمان

- لا ترسل Client Secret في المحادثة أو GitHub أو ملفات HTML/JavaScript أو APK.
- لا تضع Google Client Secret في متغيرات الواجهة الأمامية.
- إذا أنشأت Secret جديداً، حدّثه داخل Supabase Provider فقط، واحتفظ به في مدير أسرار آمن.
- نجاح إعادة التوجيه وحده لا يكفي؛ الاختبار يكتمل فقط عندما تنشأ جلسة مستخدم داخل التطبيق.
