# مصروفي | Masroufi
تطبيق عربي لإدارة الدخل والراتب والمصروف والصدقة والصندوق والإحصائيات.

المصدر في حزمة `source.tar.gz.b64` (تفك باستخدام `base64 -d source.tar.gz.b64 | tar xz`). ملف `supabase.sql` داخل الحزمة يفعّل عزل بيانات كل حساب. لا تُخزّن بيانات المستخدمين أو كلمات المرور أو مفاتيح service_role في GitHub.

يتطلب تسجيل الدخول الحقيقي مشروع Supabase مفعّلاً. أضف SUPABASE_URL وSUPABASE_PUBLISHABLE_KEY في Settings → Secrets and variables → Actions → Variables بعد تنفيذ SQL. لا تستخدم مفتاحاً سرياً في التطبيق.

بناء Android عبر Actions بعد رفع جميع الملفات؛ تنزيل APK من Artifacts عند نجاح البناء. المستودع عام حالياً؛ يُنصح بتحويله إلى Private.
