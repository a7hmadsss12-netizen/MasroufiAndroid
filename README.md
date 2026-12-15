# مصروفي | Masroufi
تطبيق أندرويد عربي لإدارة الصندوق والدخل والراتب والمصروف والصدقة مع سجل مؤرخ وإحصائيات ورسوم بيانية وتصنيفات.

## الحساب السحابي
1. أنشئ مشروعاً في https://supabase.com/dashboard.
2. نفّذ محتوى supabase.sql في SQL Editor، لتفعيل عزل بيانات كل حساب.
3. فعّل Email/password في Authentication، وأبقِ تأكيد البريد مفعلاً. اضبط Site URL على صفحة تأكيد عامة موثوقة تملكها.
4. في GitHub Settings → Secrets and variables → Actions → Variables أضف SUPABASE_URL وSUPABASE_PUBLISHABLE_KEY. لا تستخدم service_role أو secret key.
5. بعد بناء APK، أنشئ حساباً وأكد البريد ثم سجّل الدخول. تظل بياناتك في نفس مشروع Supabase بعد تحديث التطبيق أو تغيير الهاتف.
6. وضع المعاينة مستقل ومحلي، لا يستخدم بيانات حقيقية.

## بناء APK
Actions → Build Masroufi Android APK → Run workflow. بعد نجاح البناء نزّل Masroufi-Android من Artifacts وفك الضغط. هذه نسخة debug للاختبار. لتحديث النسخة فوق القديمة يلزم مفتاح توقيع ثابت: احفظ مفتاح debug بصيغة Base64 في Actions secret باسم ANDROID_KEYSTORE_BASE64. لا ترفع مفتاح التوقيع إلى GitHub. بيانات الحساب تبقى في Supabase حتى عند إعادة التثبيت.
## ملاحظات
العملة وحدة عرض واحدة ولا يوجد تحويل آلي للعملات. تتطلب العمليات السحابية اتصالاً بالإنترنت. لم يختبر تسجيل الدخول على مشروع Supabase فعلي بعد. المستودع عام حالياً، ويمكن تحويله إلى Private. نسخة GitHub مقتبسة من المصدر السابق، وتولّد الأيقونة أثناء البناء.
