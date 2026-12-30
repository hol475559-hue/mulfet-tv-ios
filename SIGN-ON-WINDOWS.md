# كيفية توقيع IPA وتثبيته على الآيفون من ويندوز

بعد ما يبنى الـ IPA من GitHub Actions (أو من WSL+xtool)، تحتاج توقيعه بـ Apple ID تبعك. هذي الطرق:

## الخيار 1: Sideloadly (الأسهل، مجاني)

1. حمّل Sideloadly من https://sideloadly.io/ (ويندوز).
2. ثبّت **iTunes** (من Microsoft Store، مو من موقع Apple — الإصدار المتوفّر على موقع Apple بدون drivers).
3. وصّل الآيفون بالكابل.
4. افتح Sideloadly، اسحب `mulfet-tv-unsigned.ipa` إلى النافذة.
5. أدخل Apple ID وكلمة السر.
6. اضغط Start → ينتظر توقيع ويثبّت على الآيفون مباشرة.
7. على الآيفون: **Settings → General → VPN & Device Management → ثق بالمطوّر**.

**محدودية**: التوقيع صالح 7 أيام بـ Apple ID مجاني. أعد خطوة Sideloadly أسبوعياً.

## الخيار 2: AltStore (توقيع + إعادة توقيع تلقائي)

1. حمّل AltServer من https://altstore.io/ (ويندوز).
2. ثبّت iTunes و iCloud من Apple (مو من Microsoft Store هالمرة).
3. وصّل الآيفون، افتح AltServer → "Install AltStore on [اسم الآيفون]".
4. أدخل Apple ID.
5. بعد تثبيت AltStore على الآيفون، افتحه وسجّل دخول.
6. من الآيفون: AltStore → My Apps → + → اختر `mulfet-tv-unsigned.ipa` من iCloud Drive أو Files.
7. AltStore يوقّع تلقائياً **ويعيد التوقيع كل 7 أيام** طالما AltServer شغّال على الكمبيوتر و الآيفون في نفس الـ WiFi.

**ميزة**: نَسِي موضوع إعادة التوقيع الأسبوعي اليدوي.

## الخيار 3: iMazing (مدفوع، $45)

1. iMazing → Apps → Install IPA → اختر الملف.
2. يسألك عن Apple ID للتوقيع.
3. لا حاجة لـ iTunes أصلاً.

## الخيار 4: TrollStore (إذا جهازك مدعوم)

إذا آيفونك iOS 14.0-16.6.1 (باستثناء 15.8.x و 16.7.x) بإمكانك استخدام **TrollStore**: يثبّت IPA **بدون انتهاء صلاحية ولا توقيع متجدد**. ابحث عن "TrollStore install for iOS X.Y" — يتطلب خطوات مرة واحدة (استغلال ثغرة في CoreTrust).

## الحد الأقصى: 3 تطبيقات بـ Apple ID مجاني

لو عندك تطبيقات موقّعة ثانية (مثلاً من Sideloadly سابقاً)، احذف واحد قبل تثبيت mulfet Tv.

## مع Apple Developer $99/سنة

- التوقيع صالح **سنة كاملة** بدون إعادة.
- لا يوجد حد على عدد التطبيقات.
- تقدر توزّعه على **TestFlight** لـ 10,000 مستخدم.
- أفضل خيار إذا تبي توزّعه على غيرك.

## أسباب شائعة للفشل

| المشكلة | الحل |
|---|---|
| "Unable to install" | احذف تطبيق موقّع آخر لتفرّغ خانة من الـ 3 |
| "Untrusted Developer" | Settings → General → VPN & Device Management → ثق |
| Sideloadly عالق على "Preparing" | أعد تشغيل iTunes drivers، أو جرّب USB منفذ آخر |
| "Invalid provisioning profile" | Apple ID ما يقدر يوقّع — جرّب Apple ID آخر |
| التطبيق فُتح ثم انغلق فوراً | الـ Info.plist فيه خطأ، أو الـ binary ما يطابق جهازك (arm64 فقط) |
