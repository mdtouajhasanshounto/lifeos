# LifeOS Cumulative Update — 2026-12-20

এই ZIP-এ 2026-12-19 সন্ধ্যা থেকে audit round পর্যন্ত সব কাজ একসঙ্গে আছে।
এটি আগের সব ZIP-এর (lifeos-all-update-final, lifeos-latest ও তার আগের সব) বিকল্প।
আগের কোনো ZIP আবার বসানোর দরকার নেই।

## বসানোর ধাপ
1. আগে ফোনের পুরোনো অ্যাপে একবার backup/sync সফল করে নিন।
2. ZIP-টা project ফোল্ডারে (D:\FLUTTER\PARSONAL\lifeos-main) extract করে Replace দিন।
3. Build script চালান: powershell -ExecutionPolicy Bypass -File .\lifeos-build-release.ps1
4. APK install করুন, uninstall করবেন না (আগের data থাকবে)।

## যা যা আছে
- Creator Studio ছবি Gallery-তে save, Notes-এ YouTube Script folder, Tasbih redesign, নামাজ arc fix
- কুরআন reader: বিসমিল্লাহ duplicate fix, নতুন search
- আরবি শেখার পথ, আজকের শিক্ষা, মুখস্থ বিদ্যা
- সকাল-সন্ধ্যার যিকির হিসনুল মুসলিমের পুরো তালিকাসহ (সকালে ২৩, সন্ধ্যায় ২১)
- কিবলা, নামাজ শিক্ষা, যাকাত, হিজরি/বাংলা/ইংরেজি ক্যালেন্ডার ও গুরুত্বপূর্ণ দিন, ৯৯ নাম
- জুমুআর আমল ও শুক্রবার-only theme, রমজান mode
- নোট preview, বাজার (৫৭ পণ্য, Money link)
- Backup & Sync fix (repo বদলানো যায়) ও theme redesign
- Audit round: Shopping/Price/Inventory বাজারে মিলেছে, Workspace একমাত্র tools তালিকা,
  খোঁজা/আরবি প্রবেশ এক পথে, Habit ও পুরোনো TasksScreen/NOVA বিজ্ঞান-গণিত বাদ (data রাখা),
  theme engine Settings-এর Theme ও Design-এ, Restore/Conflict/Collection theme redesign,
  মূল পর্দা সাজানো, ঢেউ-বাঁক nav bar, কালো বিন্দু তৃতীয় theme pack

## ফোনে যাচাই
- Backup-এ repo Lifeos-backup বসিয়ে প্রথম sync
- বাজারে পুরোনো shopping তালিকা একবারই এসেছে কিনা
- নোট preview, Gallery save, কিবলা ঘূর্ণন, মূল পর্দা, nav bar, বিন্দু theme, notification, TTS/record
