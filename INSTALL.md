# دليل تثبيت SteadyStudio على الآيفون (من غير Mac)

الآيفون بيشغّل التطبيقات **موقّعة (signed)** فقط، والتوقيع بيتعمل على macOS.
إحنا هنعمل حاجتين:
1. **GitHub Actions** يبني التطبيق على ماك سحابي → يطلّع ملف `.ipa` (غير موقّع).
2. **Sideloadly** على ويندوز بيوقّع الملف بحساب Apple ID بتاعك → يثبّته على الآيفون بكابل USB.

> النتيجة: تطبيق شغّال على آيفونك، من غير أي Mac.

---

## الخطوة 1 — حطّ المشروع على GitHub

### طريقة أ) بالـ GitHub CLI (`gh`) — الأسهل
ثبّت GitHub CLI من https://cli.github.com ثم:

```powershell
cd C:\Users\Bodawy\Documents\Trae-CN\default\SteadyStudio
gh auth login
gh repo create SteadyStudio --private --source=. --push
```

### طريقة ب) يدوي
1. أنشئ Repository جديد اسمه `SteadyStudio` على github.com (خليه Private).
2. في مجلد المشروع:

```powershell
cd C:\Users\Bodawy\Documents\Trae-CN\default\SteadyStudio
git init
git add .
git commit -m "SteadyStudio: camera app foundation"
git branch -M main
git remote add origin https://github.com/<USERNAME>/SteadyStudio.git
git push -u origin main
```

---

## الخطوة 2 — نزّل ملف الـ IPA

1. روح لصفحة الريبو على GitHub → تبويب **Actions**.
2. هتلاقي الشغل (workflow) بيشتغل لوحده أول ما تحط الكود. استنى يخلص (علامة ✅).
3. افتح آخر تشغيل (run) → تحت **Artifacts** نزّل **`SteadyStudio-unsigned-ipa`**.
4. فك الضغط → هتلاقي `SteadyStudio-unsigned.ipa`.

> لو البناء **فشل** (❌): افتح الـ job وشوف سطر الخطأ، وابعتلي رسالة الخطأ وأصلحها.

---

## الخطوة 3 — ثبّت على الآيفون بـ Sideloadly (ويندوز)

### متطلبات
- ويندوز + كابل USB.
- **iTunes** و **iCloud for Windows** مسطّبين (عشان تعريفات Apple) — من موقع Apple.
- حساب Apple ID (مجاني يكفي للتجربة).

### الخطوات
1. نزّل **Sideloadly** من https://sideloadly.io وثبّته.
2. وصّل الآيفون بالكابل، واعمل **Trust** للكمبيوتر على الموبايل.
3. افتح Sideloadly:
   - **Apple ID**: اكتب إيميل Apple ID.
   - **IPA**: اسحب ملف `SteadyStudio-unsigned.ipa` جوّه.
   - اضغط **Start**، واكتب كلمة سر Apple ID (أو App-Specific Password).
4. على الآيفون: **Settings → General → VPN & Device Management** → اعمل **Trust** للمطوّر.
5. لو ظهر **Developer Mode**: **Settings → Privacy & Security → Developer Mode** → شغّله واعمل ريستارت.
6. هتلاقي أيقونة **SteadyStudio** على الشاشة. ✅

### قيود مهمة لازم تعرفها
| نوع الحساب | مدة التطبيق | عدد التطبيقات |
|---|---|---|
| **Apple ID مجاني** | **7 أيام** ثم يقف (تعيد التثبيت أسبوعياً) | 3 تطبيقات |
| **Apple Developer مدفوع** (99$/سنة) | **سنة كاملة** | 100+ تطبيق |

- الصلاحيات اللي طلبها التطبيق (كاميرا/مايك/صور/بلوتوث) هتظهر أول تشغيل — وافق عليها.

---

## بدائل (اختيارية)

- **SignTools** (https://github.com/SignTools/SignTools): تثبيت لاسلكي OTA من غير كابل — بيستضيف صفحة بسيطة.
- **TestFlight** (يحتاج حساب مطوّر مدفوع): تثبيت دايم عبر تطبيق TestFlight، وإنما محتاج إعداد توقيع/App Store Connect في الـ CI.

---

## ملاحظات فنية
- البناء بيطلع **IPA غير موقّع** عمداً؛ Sideloadly هي اللي بيوقّعه بحسابك.
- Bundle ID في المشروع: `com.steadystudio.app` — Sideloadly بيغيّره تلقائياً للتوقيع المجاني.
- كل مرة نعدّل الكود ونعمل `git push`، الـ Actions هيبني نسخة جديدة تثبّتها من جديد.
