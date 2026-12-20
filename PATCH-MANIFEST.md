# LifeOS patch — Splash (Settings থেকে) + App Lock PIN পর্দা

তারিখ: 2026-12-18
ভিত্তি: `lifeos-redesign-final.zip` বসানো project-এর ওপরে এই patch।

## বসানোর ধাপ

1. এই ZIP-টা project ফোল্ডারে (`D:\FLUTTER\PARSONAL\lifeos-main`) extract করে **Replace** দাও।
2. Build চালাও:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\lifeos-build-release.ps1
   ```
3. APK install করো — অ্যাপ **uninstall কোরো না**, আগের data থাকবে।

## কী কী হয়েছে

### ১. App Lock PIN পর্দা (Facebook-এর মতো locked অ্যাপে ঢুকলে যেটা আসে)
- Apple iPhone passcode ধাঁচ: গোল আবছা বোতাম, মাঝখানে সংখ্যা, নিচে ছোট অক্ষর (2 ABC, 3 DEF…), উপরে PIN dot, নিচের সারিতে বাঁয়ে fingerprint (ফোনে থাকলে), মাঝে 0, ডানে backspace। চাপলে বোতাম হালকা হয়।
- **Theme অনুযায়ী বদলায়:** খাতা pack থাকলে খাতা ধাঁচ (কাগজ, টানা লাইন, লাল মার্জিন, তোমার বেছে নেওয়া কাগজ/কালির রং), হালকা Glass theme থাকলে গ্লাস হালকা, গাঢ় theme থাকলে অ্যাপল গাঢ়। Theme বদলালেই পরের lock পর্দা নতুন ধাঁচে আসবে।
- Keypad-এর মাপ স্ক্রিনের প্রস্থ অনুযায়ী হিসাব হয় — 3/6/9/backspace আর স্ক্রিনের বাইরে কাটবে না, বড় স্ক্রিনে মাঝখানে থাকবে। ছোট স্ক্রিনে scroll হবে।
- Background সব ধাঁচেই পুরোপুরি opaque — পেছনের locked অ্যাপের content আবছাভাবেও দেখা যাবে না।
- আগের আচরণ সব আছে: back দিলে হোমে, ভুল PIN-এ বার্তা ও ৪ বার ভুলে ৩০ সেকেন্ড block, ভুল PIN-এ ছবি (চালু থাকলে), recents/screenshot-এ ছবি যায় না। নতুন: fingerprint দিয়ে unlock (ফোনে fingerprint বসানো থাকলে বোতাম দেখাবে)।

### ২. লোগো/splash স্ক্রিন — Settings থেকে বদলানো যাবে
- Settings → Theme ও Design → **লোগো স্ক্রিন (SPLASH)**: গাঢ় / Glass হালকা / হাতে লেখা খাতা / Theme অনুযায়ী। Default: Theme অনুযায়ী (Glass pack → Glass, খাতা pack → খাতা)। বদলালেই সঙ্গে সঙ্গে save, sync-এও যাবে।
- অ্যাপ খুললে ~১.৪ সেকেন্ড logo scale/fade animation ও চিকন loading barসহ দেখায়, tap করলে সঙ্গে সঙ্গে সরে যায়। ভেতরের অ্যাপ নিচেই তৈরি হয়, তাই অ্যাপ খোলা ধীর হয় না।
- Native launch পর্দা সাদা থেকে icon-এর গাঢ় নীল-কালো (#060218) — সাদা flash আর আসবে না।

## বদলানো/নতুন ফাইল

- `android/app/src/main/kotlin/com/lifeos/lifeos/LockActivity.kt` — নতুন keypad, theme palette, fingerprint
- `android/app/src/main/kotlin/com/lifeos/lifeos/MainActivity.kt` — theme পছন্দ SharedPreferences-এ রাখার channel
- `android/app/src/main/res/values/styles.xml` — LockTheme opaque, LaunchTheme গাঢ়
- `android/app/src/main/res/values-night/styles.xml` — LaunchTheme রং
- `android/app/src/main/res/drawable/launch_background.xml` + `drawable-v21/…` — গাঢ় launch background
- `lib/widgets/splash_screen.dart` (নতুন) — splash পর্দা ও ৩ style
- `lib/theme/theme_pack.dart` — SplashStyle/SplashSettings
- `lib/theme/lock_theme_bridge.dart` (নতুন) — lock পর্দার ধাঁচ native-এ জানানো
- `lib/app.dart` — splash বসানো, theme বদলালে lock ধাঁচ হালনাগাদ
- `lib/screens/settings_screen.dart` — splash বেছে নেওয়ার option
- `lib/core/sync/serialization/modules/settings.dart` — `splash_style` sync allowlist-এ
- `pubspec.yaml` + `assets/icon/lifeos_logo.png` (নতুন) — logo asset
- `test/splash_lock_theme_test.dart` + `test/goldens/splash_settings_preview.png` (নতুন) — test

কোনো secret/key ফাইল এই ZIP-এ নেই।

## যাচাই হয়েছে

- `flutter analyze` (বদলানো ফাইল): error নেই (শুধু পুরো project-এ থাকা পুরনো info)।
- নতুন test ৮টা পাস: splash default/save/resolve, lock ধাঁচের হিসাব, ৩ style render, tap-এ splash সরে যাওয়া।
- পুরনো `settings_theme_test.dart` ৩টা পাস।
- Splash preview: `lifeos-splash-settings-preview.png` (আলাদা দেওয়া)।

## যাচাই বাকি (ফোনে দেখতে হবে)

- এখানে Java/Android SDK নেই বলে **Kotlin compile ও Android build হয়নি** — build তোমার PC-তে হবে। Build-এ error এলে লেখাটা পাঠিয়ে দিও।
- ফোনে: (ক) অ্যাপ খুললে splash আসে কিনা, Settings থেকে style বদলে আবার খুললে বদলায় কিনা; (খ) locked অ্যাপে ঢুকলে সব বোতাম পুরো দেখা যায় কিনা, পেছনের অ্যাপ দেখা যায় কিনা; (গ) theme pack বদলে lock পর্দার ধাঁচ বদলায় কিনা; (ঘ) fingerprint বোতামে unlock হয় কিনা।
