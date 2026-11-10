# LifeOS — Collection Studio

প্রিমিয়াম পার্সোনাল কালেকশন লাইব্রেরি + ভিজ্যুয়াল কার্ড ডিজাইনার।
এই ডকুমেন্টে বাস্তব কোডবেস স্ক্যান করে পাওয়া আর্কিটেকচার, স্পেকের সাথে পার্থক্য এবং ফেজভিত্তিক বাস্তবায়ন পরিকল্পনা আছে।

---

## ১. বর্তমান আর্কিটেকচার (যাচাই করা)

### ফোল্ডার কাঠামো

```
lib/
  main.dart            ৩০টি Hive box open, adapter register
  app.dart             LifeOSApp (MaterialApp)
  features/            nova_calculator/ (একমাত্র বিদ্যমান ফিচার-মডিউল)
  models/              ৯টি plain/Hive model + .g.dart adapter
  screens/             ৫১টি স্ক্রিন
  services/            ৪২টি সার্ভিস
  theme/app_theme.dart AppColors (ThemeExtension) + ১৪টি থিম
  widgets/             ২১টি রিইউজেবল উইজেট (GlassCard, HubScreen, AppBackground...)
  nova/, phonex/       আলাদা সাব-সিস্টেম
```

### ডেটা লেয়ার

- **Hive** (`hive` + `hive_flutter`), `Hive.initFlutter()`, box গুলো `main.dart`-এ খোলা হয়।
- দুই ধরনের সিরিয়ালাইজেশন চলে:
  1. `HiveObject` + `@HiveType/@HiveField` + generated adapter (`task`, `note`, `expense`, `habit`, `inbox`).
  2. `Map<String, dynamic>` ভিত্তিক plain class (`services/*_store.dart`, `models/rule.dart`)।
- নেস্টেড/স্কিমা-বদলযোগ্য ডেটার জন্য **Map-ভিত্তিক পথই** এখানে বেশি ব্যবহৃত — তাই Collection Studio-ও সেটাই ব্যবহার করবে (build_runner ছাড়া, মাইগ্রেশন সহজ)।
- রিঅ্যাক্টিভ UI: `Box.listenable()` + `ValueListenableBuilder`।

### AI লেয়ার (গুরুত্বপূর্ণ)

`lib/services/ai_enhancer.dart`:

- `AiEnhancer.enhance(raw, allowOnline:)` → নোট-এনহ্যান্সমেন্ট (offline fallback সহ)।
- `AiEnhancer.design(raw)` → Gemini/GPT দিয়ে মার্কডাউন ডিজাইন টেক্সট।
- `OnlineGeminiAiProvider` / `OnlineOpenAiProvider` → `HttpClient` দিয়ে সরাসরি REST কল, `generateContent` endpoint।
- API key: `String.fromEnvironment('LIFEOS_GEMINI_KEY')` / `LIFEOS_OPENAI_KEY` — অর্থাৎ `--dart-define`, কোনো key সোর্সে বা লগে যায় না।
- টগল/প্রোভাইডার: `AiSettings.onlineEnabled`, `AiSettings.provider` (Hive `settings` box)।

**স্পেকে বলা `core/ai` ফোল্ডার বা `AiService` ক্লাস এই রিপোতে নেই।** তাই Collection Studio সরাসরি `AiEnhancer` + `AiSettings` ব্যবহার করবে — নতুন Gemini client বা নতুন key-সিস্টেম **তৈরি হবে না**।

### ব্যাকআপ / রিস্টোর / ক্লাউড সিংক

স্ক্যানে পাওয়া গেছে: `backup|restore|export|archive|sync|cloud|encrypt` নামের **কোনো ফাইলই নেই**। অর্থাৎ এই মুহূর্তে LifeOS-এ ব্যাকআপ বা ক্লাউড সিংক সিস্টেম **নেই**।

সিদ্ধান্ত:

- কাল্পনিক সিস্টেমে হুক না লিখে Collection Studio-র ভেতর **স্কোপড JSON export/import** (`collection_studio` নেমস্পেস) থাকবে — ভবিষ্যতে পুরো-অ্যাপ ব্যাকআপ এলে সহজে যুক্ত করা যাবে।
- ছবি Hive-এ রাখা হবে না — ফাইল পাথে রাখা হবে (নোটস মিডিয়ার মতো), export-এও শুধু **পাথ** যাবে। ফলে ব্যাকআপ ফাইল হালকা থাকে; অন্য ডিভাইসে রিস্টোর করলে ছবি না থাকলে UI গ্রেসফুল প্লেসহোল্ডার দেখায়, ক্র্যাশ করে না।
- অন্য কোনো মডিউলের ডেটা স্পর্শ করা হবে না।

### থিম এবং UI কনভেনশন

- `AppTheme.of(context)` → `AppColors`; `GlassCard`, `AppBackground`, `EntranceItem`, `HubScreen`/`HubEntryData` রিইউজ হবে।
- স্ক্রিন পুশ: `Navigator.push(MaterialPageRoute(...))`; কোনো named-route টেবিল নেই।
- এন্ট্রি পয়েন্ট: ড্যাশবোর্ডের `_ToolsCard._entries()` → `HubEntryData(icon, color, title, subtitle, badge, builder)`।

> স্পেকের প্যালেট (`#0A0E14`, `#141A22`, `#FF3B5C`, `#D90429`, `#FF5470`, `#FFC400`, `#B388FF`) Collection Studio-র নিজস্ব `CollectionPalette`-এ ধরা হবে, যাতে থিম বদলালেও ফিচারের ভিজ্যুয়াল আইডেন্টিটি ভাঙে না — কিন্তু টেক্সট/সারফেস রঙ সক্রিয় `AppColors` থেকে নেওয়া হবে।

---

## ২. ফোল্ডার স্ট্রাকচার (প্রস্তাবিত ও বাস্তবায়িত)

```
lib/features/collection_studio/
  models/          category, item, session, quote, card design, template
  repositories/    Hive repositories + migration/schema
  services/        stats, image store, card renderer, export
  providers/       change notifier / listenable glue
  screens/         dashboard, item details, category manager
  widgets/         item card, grid/list/shelf views, stat tiles
  editor/          layer-based editor (canvas, inspector, toolbar, undo stack)
  templates/       built-in card template definitions
  ai/              prompt builder, strict JSON validation, apply-to-editor
  utils/           palette, icons, formatting, date helpers
```

---

## ৩. ডেটা মডেল

### Hive box (নতুন, বিদ্যমান কোনো box স্পর্শ নয়)

| Box | কী থাকে |
|---|---|
| `collection_categories` | `id → CollectionCategory.toMap()` |
| `collection_items` | `id → CollectionItem.toMap()` |
| `collection_templates` | `id → CardTemplate.toMap()` |
| `collection_meta` | `schema_version`, seed flag |

### `CollectionCategory`

`id, name, iconKey, colorValue, isBuiltin, sortOrder, archived, fields[], defaultTemplateId, createdAt, updatedAt`

- `fields` → `CategoryField(key, label, type, options, min, max, required, showOnCard)`।
- `type` ∈ `text | longText | number | integer | date | boolean | rating | choice | tags`।
- আইকন কোডপয়েন্ট নয় — **string key** (`movie`, `book`...) → `utils/collection_icons.dart`-এ ম্যাপ। tree-shaking নিরাপদ।

### `CollectionItem` (versioned)

```
schemaVersion, id, categoryId, title, subtitle, description,
coverImagePath, metadata{}, tags[], rating, favorite, status,
startDate, completionDate, review, notes,
createdAt, updatedAt, cardTemplateId, cardDesign{},
metadataVerification{}, sessions[], quotes[]
```

- ক্যাটাগরি-ভিত্তিক ফিল্ড `metadata` ম্যাপে থাকে → universal মডেল ভাঙে না।
- `status` string key (`planned | inProgress | completed | paused | dropped`) + বাংলা লেবেল ম্যাপ।
- progress হিসাব: বই → `currentPage/totalPages`, সিরিজ → `watchedEpisodes/totalEpisodes`, গেম → `progressPercent`।

### `CardDesign` + `CardLayer`

- `CardDesign`: canvas width/height (ডিফল্ট 360×540), background/gradient/background-image, `layers[]`, `templateId`, timestamps।
- `CardLayer`: `type ∈ text|image|shape|icon|rating|badge`; geometry (x,y,w,h,rotation,opacity,visible); টেক্সট প্রপার্টি (text, fontSize, fontFamily, fontWeight, color, align, letterSpacing, maxLines); ইমেজ প্রপার্টি (imagePath, fit, radius, border, shadow); `bind` → ডেটা বাইন্ডিং (`title`, `meta.author`, `rating`...)।
- সব লেয়ার **ডেটা**; রেন্ডার হয় Flutter widget tree দিয়ে (কোনো স্ক্রিপ্ট/কোড এক্সিকিউট হয় না)।

---

## ৪. ফেজ প্ল্যান ও অবস্থা

| ফেজ | কাজ | অবস্থা |
|---|---|---|
| ১ | আর্কিটেকচার স্ক্যান + ডেটা মডেল | ✅ |
| ২ | Hive repository + migration + seed | ✅ |
| ৩ | ক্যাটাগরি ম্যানেজমেন্ট + আইটেম CRUD | ✅ |
| ৪ | ড্যাশবোর্ড + আইটেম ডিটেইলস | ✅ |
| ৫ | ক্যাটাগরি-ভিত্তিক ট্র্যাকিং | ✅ |
| ৬ | কার্ড টেমপ্লেট + রেন্ডার ইঞ্জিন | ✅ |
| ৭ | ভিজ্যুয়াল কার্ড এডিটর | ✅ |
| ৮ | বিদ্যমান Gemini ইন্টিগ্রেশন (AI ডিজাইন) | ✅ |
| ৯ | Export / Share / স্কোপড ব্যাকআপ | ✅ |
| ১০ | টেস্ট + অপ্টিমাইজেশন + ইন্টিগ্রেশন | ✅ |

### বাস্তবায়িত এন্ট্রি ও স্ক্রিন

- ড্যাশবোর্ডের `_ToolsCard._entries()`-এ `🎬 Collection Studio` এন্ট্রি (badge `6`)।
- স্ক্রিন: `collection_studio_screen.dart` (ড্যাশবোর্ড), `item_detail_screen.dart`, `item_editor_screen.dart`, `category_manager_screen.dart`, `category_editor_screen.dart`, `template_picker_screen.dart`, `backup_sheet.dart`, `editor/card_editor_screen.dart`, `ai/ai_design_sheet.dart`, `ai/ai_metadata_sheet.dart`।
- নেটিভ শেয়ার: `MainActivity.kt`-এর `lifeos/collection` MethodChannel (`shareImage`, `shareText`); ফাইল `androidx.core` FileProvider-এর বিদ্যমান `com.lifeos.lifeos.fileprovider` দিয়ে শেয়ার হয়।

### AI আউটপুট নিয়ম

1. প্রম্পটে strict JSON schema দেওয়া হয়।
2. রেসপন্স `dart:convert` দিয়ে পার্স, তারপর **প্রতি ফিল্ডে allow-list ভ্যালিডেশন** (unknown layer type বাদ, রঙ hex/int রেঞ্জ, size clamp)।
3. ভ্যালিডেশনে ফেল করলে ইউজারকে দেখানো হয় + পুরনো ডিজাইন অপরিবর্তিত থাকে।
4. AI-প্রস্তাবিত metadata/review সবসময় "Apply করতে চান?" কনফার্মেশনের পরে সেভ হয়।

---

## ৫. যাচাই ও টেস্ট

### স্বয়ংক্রিয় টেস্ট

`test/features/collection_studio/`:

| ফাইল | কী যাচাই করে |
|---|---|
| `collection_item_test.dart` | আইটেম/সেশন/কোট/কার্ড সিরিয়ালাইজেশন, legacy map ডিফল্ট, duplicate, progress হিসাব ও clamp |
| `collection_store_test.dart` | CRUD, search/filter, favorite, session/playtime, auto-complete, tag/quote, custom category, archive/delete, reorder, template apply/save |
| `card_editor_controller_test.dart` | layer add/edit/duplicate/reorder/delete, undo/redo, gesture batching, background/gradient, AI design replace, history cap |
| `collection_ai_validation_test.dart` | strict JSON, invalid/empty, unknown type/binding, 18-layer cap, coordinate clamp, metadata coercion |
| `collection_backup_test.dart` | export scope, merge skip, overwrite, invalid payload, row-level skip |
| `collection_migrations_test.dart` | schema version, repair (malformed row বাদ), reset scope |
| `missing_image_test.dart` | কভার/লেয়ার ফাইল না থাকলে placeholder, কোনো exception নয় |

শেষ রানে: **৪৭টি টেস্ট পাস**, `dart analyze lib/features/collection_studio test/features/collection_studio lib/screens/dashboard_screen.dart` → **No issues found!**

### ম্যানুয়াল চেকলিস্ট (ডিভাইসে)

1. ড্যাশবোর্ড → Collection Studio খোলে, ১১টি ডিফল্ট ক্যাটাগরি দেখায়।
2. নতুন আইটেম → ক্যাটাগরি-ভিত্তিক ফিল্ড → সেভ → গ্রিড/লিস্ট/শেলফে দেখা যায়।
3. আইটেম ডিটেইলস → progress stepper, session, tag, quote, status, duplicate, delete।
4. কার্ড এডিটর → লেয়ার যোগ/টান/রিসাইজ → undo/redo → PNG শেয়ার।
5. AI ডিজাইন/মেটাডেটা → প্রিভিউ + কনফার্মেশন ছাড়া কিছুই সেভ হয় না।
6. ব্যাকআপ JSON → শেয়ার/কপি → রিস্টোর (মার্জ) → পুরোনো ডেটা মুছে যায় না।

---

## ৬. সীমাবদ্ধতা / খোলা বিষয়

- এই রিপোতে cloud sync বা encrypted archive নেই → Collection Studio শুধু local Hive + JSON export দেয়; ভবিষ্যৎ সিস্টেম এলে adapter point রাখা হয়েছে।
- Gemini text generation ≠ image generation। AI দিয়ে **ডিজাইন কনফিগ** তৈরি হবে; কভার ইমেজ ইউজার আপলোড/টেমপ্লেট রেন্ডার থেকে আসবে।
- পুরনো `flutter_tesseract_ocr` প্লাগইন Gradle 9-এর সাথে incompatible ছিল — `third_party/` vendor করে ঠিক করা হয়েছে (এই ফিচারের সাথে সম্পর্কিত নয়)।
