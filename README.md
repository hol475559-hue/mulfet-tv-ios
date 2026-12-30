# mulfet Tv — تطبيق iOS (يُبنى على ويندوز عبر xtool)

نفس منطق تطبيق الأندرويد بالضبط: WebView مخفي يعترض الشبكة، يحجب الإعلانات، يلتقط `.m3u8/.mp4`، ويشغّل في `AVPlayer` مع ترجمة وحفظ تقدّم.

## البناء من ويندوز (بدون Mac)

### 1) ثبّت xtool على WSL
افتح Ubuntu على WSL وشغّل:
```bash
# Swift 5.9 أو أحدث
curl -L https://swift.org/install.sh | bash

# xtool
git clone https://github.com/xtool-org/xtool
cd xtool && swift run xtool install

# تحميل Darwin SDK (أول مرة فقط، ~3GB)
xtool sdk install
```

### 2) تسجيل الدخول بـ Apple ID
```bash
xtool auth login
```
- يسألك Apple ID وكلمة السر + رمز التحقق الثنائي.
- مع حساب **مجاني**: التوقيع لـ 7 أيام (يُعاد التوقيع عند إعادة التثبيت).
- مع **Apple Developer ($99/سنة)**: التوقيع لسنة.

### 3) بناء وتثبيت على الآيفون
وصّل الآيفون بكابل USB إلى الكمبيوتر، ثم في WSL:
```bash
cd mulfet-ios
xtool setup              # مرة واحدة فقط
xtool dev                # يبني، يوقّع، يثبّت، ويفتح التطبيق
```
أو للحصول على ملف IPA فقط:
```bash
xtool build --output mulfet-tv.ipa
```

### 4) تثبيت IPA لاحقاً
```bash
xtool install mulfet-tv.ipa
```

## بنية المشروع

```
mulfet-ios/
├── Package.swift                    — SwiftPM
├── xtool.yml                        — إعدادات xtool
└── Sources/MulfetTV/
    ├── App.swift                    — نقطة الدخول (UIApplicationMain)
    ├── MainViewController.swift     — WKWebView يفتح mulfet.tech + bridge
    ├── LaunchViewController.swift   — ينسّق المصادر + شاشة تحميل
    ├── EmbedExtractor.swift         — WKWebView مخفي + URLSchemeHandler
    ├── PlayerViewController.swift   — AVPlayer + ترجمة
    ├── ResumeStore.swift            — حفظ تقدّم المشاهدة
    └── Resources/
        ├── Info.plist
        └── MulfetTV.entitlements
```

## كيف يعمل الاعتراض على iOS

iOS ما فيه `shouldInterceptRequest` مثل الأندرويد، لكن فيه بديل أقوى: **`WKURLSchemeHandler`**.

```
1. المستخدم يضغط فيلم في mulfet.tech
   ↓
2. JS يرسل: window.webkit.messageHandlers.mulfet.postMessage({tmdbId, type, …})
   ↓
3. LaunchViewController يبني URL الـ embed
   ↓
4. EmbedExtractor يحوّل السكيم:  https://vidsrc.xyz/…
                              →  mulfet-sniff-https://vidsrc.xyz/…
   ↓
5. WKWebView مخفي (1×1 بيكسل، خارج الشاشة) يفتح الرابط
   ↓
6. كل طلب فرعي يمر عبر SniffSchemeHandler حيث نقدر:
   ✓ نرفض نطاقات الإعلانات (BLOCKED_HOSTS)
   ✓ نلتقط .m3u8 / .mp4 فور ظهورها
   ✓ نسجّل .vtt / .srt كترجمات
   ↓
7. JS الحقن يقتل popups + overlays + يضغط Play
   ↓
8. أول فيديو حقيقي → ننهي WebView ونفتح AVPlayer
```

## ربطه بموقعك

في `index-stellar1.js` (أو أي React component):
```js
async function openTitle(opts) {
  if (window.MulfetNative?.play) {
    // الآيفون داخل التطبيق
    window.MulfetNative.play(JSON.stringify({
      tmdbId: opts.id, type: opts.type,
      season: opts.season, episode: opts.episode,
      title: opts.title,
    }));
  } else if (window.AndroidBridge?.play) {
    // الأندرويد
    window.AndroidBridge.play(JSON.stringify(opts));
  } else {
    // متصفح عادي: استخدم api/resolve.php + hls.js
    playTmdb(stage, opts);
  }
}
```

## محدودية توقيع Apple ID المجاني

- التطبيق يشتغل **7 أيام** ثم يصير "مطوّر لم يُوثّق" ويرفض iOS فتحه.
- أعد تشغيل `xtool dev` قبل انتهاء الأسبوع لإعادة التوقيع.
- الحد الأقصى: **3 تطبيقات مُوقّعة بحساب مجاني** في نفس الوقت.
- للتجنّب: ادفع $99/سنة لحساب Developer، الـ IPA يصير مدّة توقيعه سنة.

## إضافة أيقونة التطبيق

ضع ملف AppIcon كـ AssetCatalog (xcassets) في `Sources/MulfetTV/Resources/`، أو استخدم ملف PNG مربّع 1024×1024 واسمه `AppIcon.png`. xtool يتعامل معهما.

## استكشاف الأخطاء

| العرض | السبب | الحل |
|---|---|---|
| `xtool auth login` يفشل | 2FA مفقود | أدخل رمز التحقق من جهازك |
| "Untrusted Developer" على الآيفون | Apple ID مجاني أول مرة | اذهب لـ Settings → General → VPN & Device Management → ثق بالمطوّر |
| التطبيق يُفتح لكن ما يحمّل | تطبيقك يبحث عن MulfetNative في JS | تأكد أن JS الموقع يفحص `window.MulfetNative?.play` |
| فيديو ما يبدأ | الـ Referer غلط | لا توجد logs مباشرة مثل logcat على iOS، استخدم `xtool devices logs` |
| الترجمة ما تظهر | الـ VTT ما تحمّل من المصدر | أضف OpenSubtitles API في المرحلة التالية |

## ملاحظات أمان iOS

- `App Transport Security` مُفعّل (HTTPS فقط) مع استثناء `NSAllowsArbitraryLoadsInWebContent` للسماح للـ WebView بفتح المصادر.
- JS Bridge مقيّد بـ `postMessage` واحد (`mulfet`) ولا يعرض أي API حساس.
- `UIBackgroundModes` فيه `audio` فقط — ما يطلب أذونات غير ضرورية.
