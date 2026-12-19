# ديوان العشيرة — خطوات التشغيل

## 1) Supabase (مرة وحدة)
1. سوّ حساب على supabase.com ثم New Project.
2. افتح SQL Editor، والصق ملف supabase_setup.sql كله، واضغط Run.
3. Authentication > Sign In / Providers > Email: طفّي خيار **Confirm email**.
4. من Project Settings > API انسخ: Project URL و anon key و service_role key.

## 2) GitHub
1. سوّ مستودع **Public** (حتى أهل العشيرة ينزلون التحديثات بدون تسجيل دخول) وارفع ملفات المشروع.
2. Settings > Secrets and variables > Actions > New repository secret، وضيف 4 أسرار:
   - SUPABASE_URL
   - SUPABASE_ANON_KEY
   - SUPABASE_SERVICE_KEY  (service_role — لا تنشره لأحد)
   - KEYSTORE_B64  (محتوى ملف KEYSTORE_B64.txt — احتفظ بيه، بدونه ما تنزل التحديثات فوق النسخة القديمة)
3. Actions > Build APK > Run workflow. الـAPK يطلع بقسم Releases.

## 3) أول استخدام
- نزّل التطبيق، اكتب اسم مستخدم وكلمة مرور واضغط «أول مرة؟ إنشاء حساب الأدمن». هذا الزر يشتغل مرة وحدة بس.
- من الأدمن: ضيف البيوت والأفراد، وبعدين «حسابات البيوت» وسوّ حساب لكل بيت.

## التحديثات
أي تعديل ترفعه على main يبني نسخة جديدة تلقائياً، وكل التطبيقات يطلعلها «تحديث جديد متوفر» مع زر تنزيل.
