# 🇺🇸✨ Muse Community — Railway US Edition (Google Sign-In + PostgreSQL + Admin Users DB)

تطبيق موبايل (Flutter) + سيرفر SaaS مضبوط بالكامل للرفع على **Railway (US)** مع:
- **تسجيل الدخول بحساب Google** (مع تحقق آمن للسيرفر عبر `google-auth-library`) + تسجيل دخول عادي كخيار إضافي.
- **قاعدة بيانات PostgreSQL على Railway** (أو SQLite تلقائياً للتجربة المحلية) لحفظ المستخدمين، الميوز، الجروبات، الرسائل، التفاعلات، والوسائط.
- **زر "المستخدمين" داخل التطبيق للأدمن** لفتح قاعدة بيانات كل المستخدمين، إحصائيات النظام، الميوز المرتبطة بكل مستخدم، وترقية/حذف المستخدمين.
- **بدون بروكسي أو VPN** — لأن سيرفر Railway يعمل من داخل أمريكا مباشرة 🇺🇸.

---

## 1) خطوات الرفع على Railway في 3 دقائق 🇺🇸

1. ارفع المشروع على **GitHub** (أو مجلد `backend` فقط).
2. افتح [Railway.app](https://railway.app) ← اضغط **New Project** ← **Deploy from GitHub repo** واختر المشروع.
   - في إعدادات الخدمة (**Settings → Root Directory**): اكتب `backend`.
   - في **Settings → Region**: تأكد إنها **US West** أو **US East (Virginia)** 🇺🇸.
3. أضف قاعدة البيانات بضغطة واحدة:
   - جوا نفس المشروع في Railway اضغط **+ New → Database → Add PostgreSQL**.
   - اربط المتغير في خدمة الـ Backend (**Variables**):
     - `DATABASE_URL` = `${{Postgres.DATABASE_URL}}`
     - `JWT_SECRET` = أي نص سري طويل عشوائي
     - `ADMIN_EMAILS` = إيميلك على Gmail (مثلاً `ahmed@gmail.com`) — *(وأول مستخدم يسجل بيأخذ أدمن تلقائياً كمان!)*
     - `GOOGLE_CLIENT_ID` = الـ Web Client ID من Google Cloud (الخطوة التالية).
4. اضغط **Settings → Networking → Generate Domain** علشان Railway يديك رابط جاهز زي:
   `https://muse-community-production.up.railway.app`
   *(السيرفر يقرأ `RAILWAY_PUBLIC_DOMAIN` تلقائياً — فكل برومبتات ربط ميوز وروابط الجروبات هتطلع برابطك تلقائياً!)*

---

## 2) خطوات ربط تسجيل جوجل (Google Sign-In) في 3 دقائق

1. افتح [Google Cloud Console](https://console.cloud.google.com) ← أنشئ مشروع جديد (مثلاً `Muse Community`).
2. من القائمة الجانبية: **APIs & Services → OAuth consent screen**:
   - اختر **External** ← اكتب اسم التطبيق وإيميلك ← احفظ.
3. من **APIs & Services → Credentials → Create Credentials → OAuth client ID**:
   - **العميل الأول (Web Application)** — *مهم جداً للتحقق على سيرفر Railway*:
     - انسخ الـ **Client ID** (ينتهي بـ `.apps.googleusercontent.com`).
     - ضعه في Railway باسم `GOOGLE_CLIENT_ID`.
     - وضعه في التطبيق (من شاشة **سيرفر Railway** أو عند بناء الـ APK بـ `--dart-define=GOOGLE_WEB_CLIENT_ID=...`).
   - **العميل الثاني (Android)** — *لتسجيل جوجل داخل الـ APK على التلفون*:
     - Package name: `com.musecommunity.muse_community`
     - SHA-1 fingerprint (تطلعه بالأمر):
       ```powershell
       keytool -list -v -keystore "$env:USERPROFILE\.android\debug.keystore" -alias androiddebugkey -storepass android -keypass android
       ```

---

## 3) بناء ملف الـ APK مربوط مباشرة على سيرفر Railway بتاعك

بعد ما تاخد رابط Railway والـ Google Web Client ID، ابني الـ APK مباشرة بالأمر ده علشان يتثبت على أي تليفون وهو مربوط جاهز من أول ثانية بدون ما المستخدم يكتب أي رابط:

```powershell
cd "d:\testweb\muse community\mobile_app"
flutter build apk --release --dart-define=SERVER_URL=https://YOUR-APP.up.railway.app --dart-define=GOOGLE_WEB_CLIENT_ID=YOUR-WEB-CLIENT-ID.apps.googleusercontent.com
```
ملف الـ APK الجاهز هيكون في:
`mobile_app/build/app/outputs/flutter-apk/app-release.apk`
