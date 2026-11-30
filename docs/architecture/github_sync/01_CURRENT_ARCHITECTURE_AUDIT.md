# 01 — Current Architecture Audit (GitHub Auto Backup & Two-Way Sync)

> **Status:** DESIGN ONLY. এই document তৈরির সময় কোনো Dart/Kotlin/Gradle/YAML/config file পরিবর্তন করা হয়নি, কোনো Hive box খোলা হয়নি, কোনো migration চালানো হয়নি।
>
> **Audit date:** 2026-11-12
> **Project root:** `D:/FLUTTER/PARSONAL/lifeos-main`
> **Git:** branch `main`, HEAD `751dea7` ("First"), remote `github.com/mdtouajhasanshounto/lifeos.git`
> **Method:** source read + read-only shell inspection (`git status`, `Select-String`, file reads)। Subagent/analysis tool ব্যবহার করা হয়নি।

Verification legend:

| Tag | Meaning |
|---|---|
| ✅ VERIFIED | source-এ সরাসরি evidence পাওয়া গেছে |
| ⚠️ PARTIAL | evidence আছে কিন্তু সব path/edge case যাচাই হয়নি |
| ❌ NOT FOUND | repository-তে নেই (grep + directory scan) |
| ❓ UNVERIFIED | code আছে কিন্তু runtime behaviour যাচাই করা হয়নি |

---

## 1. Runtime & toolchain

| Item | Value | Evidence |
|---|---|---|
| Flutter | `>=3.44.0` (stable channel) | `pubspec.lock` → `sdks.flutter`; `.metadata` revision `e8113bf…` |
| Dart SDK | `>=3.13.3 <4.0.0` | `pubspec.yaml` → `environment.sdk`; `pubspec.lock` |
| App version | `1.0.0+1` | `pubspec.yaml` |
| Hive | `2.2.3` | `pubspec.lock` |
| hive_flutter | `1.1.0` | `pubspec.lock` |
| uuid | `4.6.0` | `pubspec.lock` |
| path_provider | `2.1.6` | `pubspec.lock` |
| crypto | `3.0.7` (**transitive**) | `pubspec.lock` |
| http | `1.6.0` (**transitive**) | `pubspec.lock` |
| flutter_secure_storage | ❌ NOT FOUND | `pubspec.yaml`, `pubspec.lock` |
| connectivity_plus / workmanager | ❌ NOT FOUND | `pubspec.yaml`, `pubspec.lock` |
| GitHub client package / OAuth package | ❌ NOT FOUND | `pubspec.yaml`, `lib/` scan |
| Firebase / Firestore / Drive SDK | ❌ NOT FOUND | `pubspec.yaml`, `lib/` scan |

**Design implication:** GitHub transport, secure credential storage, connectivity signal এবং background scheduling — সবই নতুন dependency, যা Phase 2-এ install করা হয়নি (এবং করা যাবে না)। `http`/`crypto` transitive হিসেবে lock-এ থাকলেও direct dependency নয়, তাই design-এ এদের উপর নির্ভর করা যাবে না।

---

## 2. Folder structure (actual)

```
lib/
  main.dart
  app.dart
  models/            task, note, expense, habit, inbox_item, rule (+ .g.dart)
  services/          deen, content, ai, money, media, inbox, notifications, parsing
  screens/           dashboard, money, tasks, notes, habits, inbox, clipboard, qr, debts,
                     shopping, inventory, timeline, knowledge, more, ai_view
  screens/deen/      salah, adhkar, arabic_*, quran, dua, hadith, tasbih, review
  screens/rules/
  theme/             app theme / palette
  widgets/           shared UI (background, cards, sheets, content gate)
  nova/              calculator engine
  phonex/            (device intelligence UI?)
  features/
    collection_studio/{ai,editor,models,providers,repositories,screens,services,templates,utils,widgets}
    task_manager/{models,repositories,screens,services,widgets}
    nova_calculator/{ai,engines,models,screens,widgets}   ← alternate calculator feature
```

> `features/nova_calculator/` এবং `lib/nova/` দুটোই বিদ্যমান (⚠️ PARTIAL — কোনটি actively routed তা UI wiring-এ যাচাই করা হয়নি)। Sync scope-এ এরা `nova_history` box-এর মাধ্যমেই প্রভাবিত, তাই architecture-এ আলাদা module হিসেবে ধরা হয়নি।

---

## 3. Database initialization (actual sequence)

`lib/main.dart` (✅ VERIFIED):

```text
WidgetsFlutterBinding.ensureInitialized()
Hive.initFlutter()                      ← default Hive path (app documents dir)
registerAdapter(TaskAdapter 0, NoteAdapter 1, ExpenseAdapter 2, HabitAdapter 3, InboxItemAdapter 4)
AiFixStore.init()                       ← opens `learned_fixes`
openBox<Task>('tasks') ... openBox('content_data')
CollectionBoxes.openAll() + CollectionSchema.migrate()
TaskManagerBoxes.openAll() + TaskManagerSchema.migrate()
DeenNotifications.init() + rescheduleAll()
initializeDateFormatting('bn')
SharedInbox.startMonitoring()           ← 5s clipboard/share polling timer
runApp(LifeOSApp())
```

Key facts:
- মোট **42টি Hive box** startup-এ খোলে। এগুলোর বাইরে app runtime-এ আর কোনো box খোলা হয় না (grep-এ `Hive.openBox` শুধু `main.dart`, `content_repository.dart` fallback, `ai_settings.dart` fallback)।
- `Hive.initFlutter()` → Android-এ app documents directory (`/data/user/0/com.lifeos.lifeos/app_flutter`), অর্থাৎ **Hive data uninstall-এ মুছে যায়**।
- কোনো `Hive.close()` নেই; কোনো lazy box নেই।
- `SharedInbox.startMonitoring()` প্রতি ৫ সেকেন্ডে OS clipboard পড়ে (`services/shared_inbox.dart`) → privacy-sensitive background behaviour।

---

## 4. Hive inventory (42 boxes)

### 4.1 Core typed boxes (5) — HiveObject adapters

| Box | Key | Model / fields | Write owners |
|---|---|---|---|
| `tasks` | Hive auto `int` (`add`) | `Task`(typeId 0): `id,title,description,priority,createdAt,deadline,isCompleted,estimatedMinutes,actualMinutes,category,parentId,order,items[],expectedCost,completedAt,location,archived,recurrence{},history[],expenseSaved` | `screens/tasks_screen.dart`, `features/task_manager/**`, `screens/clipboard_inbox_screen.dart`, `screens/qr_scanner_screen.dart` |
| `notes` | auto int | `Note`(1): `id,title,content,createdAt,updatedAt,isPinned,isArchived,tags[]` | `screens/notes_screen.dart`, `screens/screenshot_inbox_screen.dart` |
| `expenses` | auto int | `Expense`(2): `id,title,amount,category,date,isIncome` | `money_screen.dart`, `notes_screen.dart`, `tasks_screen.dart` |
| `habits` | auto int | `Habit`(3): `id,name,icon,completedDates[],createdAt` | `habits_screen.dart` |
| `inbox` | auto int | `InboxItem`(4): `id,path,text,receivedAt,ocrText,kind,processed` | `screenshot_inbox_screen.dart`, `shared_inbox.dart`, `widgets/screenshot_review_sheet.dart` |

Nested embedded structures (⚠️ PARTIAL — full field sets not exhaustively re-read):
- `TaskItem` = `{name, qty, unit, emoji}` — **own id নেই**।
- `Recurrence` = `{unit, interval, weekdays[], hour, minute}`।
- `TaskHistoryEntry` = `{at, action, detail}` — append-only log।

### 4.2 Core map-based boxes (26)

| Box | Key | Value shape | Class |
|---|---|---|---|
| `qr_history` | auto int | `{text, time}` — **id নেই** | personal (low) |
| `nova_history` | auto int | `{id, category, expr, result, unit, steps[], at}` | personal (low) |
| `notes_media` | `Note.id` | `List<{type: voice|image|video, path}>` | personal + media ref |
| `note_meta` | `Note.id`, `_vault` | `{tags[],links[],private}` / `{pin}` | personal + **secret** |
| `notes_versions` | `Note.id` | `List<snapshot>` (max 30) | personal (heavy) |
| `clipboard` | auto int | `{id,text,type,at,sensitive,starred}` | **secret** |
| `money_settings` | `budgets`, `anomaly_note` | map / string | personal |
| `settings` | mixed | `theme_index`, `home_mode`, `show_fish`, `ai_online_enabled`, `ai_provider`, `last_clipboard_text` | personal + **secret field** |
| `ai_trees` | `n_<id>`, `t_<id>`, `ticks_n_<id>` | blueprint map + `source` / ticks list | personal |
| `debts` | `d_<id>` | `Debt{id,name,amount,kind,date,note,settled}` | personal |
| `prices` | auto int | `PriceEntry{id,item,qty,unit,total,time,src}` | personal |
| `market_items` | `custom` | `{category:[items]}` | personal (low) |
| `shopping_list` | auto int | `{id,name,qty,unit,done,addedAt}` | personal |
| `inventory` | auto int | `{id,name,stock,unit,updatedAt}` | personal |
| `learned_fixes` | `words`, `emoji` | `Map<String,String>` | personal |
| `deen_settings` | 10 keys | scalars/maps | personal + **location** |
| `salah_log` | `yyyy-MM-dd` | `{fajr…isha:{mode,ts}}` | personal |
| `amal_log` | `yyyy-MM-dd` | `{post_prayer,adhkar_done,night_done,quran_min,routine_amal{amalId}}` | personal |
| `amal_routines` | `v1` | `List<AmalItem>` | personal (aggregate) |
| `tasbih_session` | `current` | `{count,target,…}` | personal (aggregate) |
| `deen_meta` | `bookmarks`, `daily_learn_date`, `last_recall` | list/scalars | personal |
| `memorization` | content item id | `{level,nextReview,streak,wrong,lastReview}` | personal |
| `deen_arabic` | `known`,`hard`,`mem`,`teacher_count` | lists/map | personal (aggregate) |
| `deen_review` | `items` | `{wordId:{b,d,l}}` | personal (aggregate) |
| `content_meta` | `ready`,`downloadedAt`,`bundleVersion`,`v:<path>` | scalars | **public-derived** |
| `content_data` | `<path>`, `manifest.json` | raw JSON string | **public-derived** |

### 4.3 Collection Studio (4)

| Box | Key | Value |
|---|---|---|
| `collection_categories` | category `id` (+`__seeded__`) | `{id,name,iconKey,colorValue,isBuiltin,sortOrder,archived,fields[]}` |
| `collection_items` | item `id` | `{schemaVersion,id,categoryId,title,subtitle,description,coverImagePath,metadata{},tags[],rating,favorite,status,startDate,completionDate,review,notes,createdAt,updatedAt,cardTemplateId,cardDesign{},verification{source,url,fetchedAt,verified,confidence,note},sessions[],quotes[]}` |
| `collection_templates` | template `id` | `{schemaVersion,id,name,categoryKey,builtinKey,isBuiltin,description,design{},updatedAt}` |
| `collection_meta` | `schema_version` | int |

### 4.4 Task Manager extension (7)

| Box | Key | Value |
|---|---|---|
| `task_profiles` | `Task.id` | `{taskId,startAt,reminderAt,tags[],notes,attachments[],fields{},fieldsCategory,legacyFields{},customFields{},relatedTaskIds[],updatedAt}` |
| `task_covers` | `Task.id` | `{taskId,mode,imagePath,styleKey,updatedAt}` |
| `task_versions` | `Task.id` | **JSON string** → `[{at,data}]` |
| `task_trash` | `trashId` | `{id,deletedAt,tasks[],profiles[],covers[],schema}` |
| `task_templates` | template `id` | `{id,name,title,description,category,priority,estimatedMinutes,tags[],fields{},customFields{},createdAt,…}` |
| `task_filters` | filter `id` | `{id,name,query,category,status,priority,sort,archivedOnly}` |
| `task_meta` | `schema_version`,`migrated_at` | scalars |

---

## 5. Model & identity inventory

### 5.1 Adapters

`TaskAdapter(typeId 0)`, `NoteAdapter(1)`, `ExpenseAdapter(2)`, `HabitAdapter(3)`, `InboxItemAdapter(4)` — files: `lib/models/*.g.dart`. এর বাইরে কোনো `@HiveType` পাওয়া যায়নি (❌ NOT FOUND)। অর্থাৎ 37টি box map-based, schema codegen-এ enforce হয় না।

### 5.2 Canonical ID reality

| Box | Embedded `id`? | Generation | Cross-device risk |
|---|---|---|---|
| `tasks` | ✅ `id` | `Uuid().v4()` in Task Manager screens (`task_edit_screen.dart:1645/1732`, `task_quick_capture_sheet.dart:388`); কিছু পুরনো path-এ `millisecondsSinceEpoch` (`tasks_screen.dart:1028/1212/1227`) | mixed quality; legacy millis IDs |
| `notes` | ✅ | `millisecondsSinceEpoch.toString()` (`notes_screen.dart:714`) | **collision-prone** |
| `expenses` | ✅ | millis (`money_screen.dart:1158`, `notes_screen.dart:1527`, `tasks_screen.dart:1000`) | collision-prone |
| `habits` | ✅ | millis (`habits_screen.dart:93`) | collision-prone |
| `inbox` | ✅ | millis (`screenshot_inbox_screen.dart:94/68/315`, `shared_inbox.dart:64`) | collision-prone |
| `qr_history` | ❌ **no id** | — | identity only via Hive key |
| `nova_history` | ✅ | millis (`nova_widgets.dart:203`) | collision-prone |
| `clipboard` | ✅ | millis | collision-prone |
| `prices` | ✅ | millis (`price_parser.dart:283`) | collision-prone |
| `shopping_list` | ✅ | millis | collision-prone |
| `inventory` | ✅ | millis | collision-prone |
| `debts` | ✅ | `Debt.id` (caller-supplied; UI path ⚠️) | medium |
| `notes_media` / `note_meta` / `notes_versions` | key = `Note.id` | inherited | inherits Notes risk |
| `ai_trees` | composite `n_/t_<noteId>` | inherited | inherits risk |
| `deen_*` | composite keys / content ids | content bundle ids | content-update orphan risk |
| `collection_*` | ✅ `id` | `Uuid().v4()` (`collection_store.dart:123`, `item_repository.dart:240`) | good |
| `task_profiles/covers/versions` | `Task.id` | inherited | inherits Tasks risk |
| `task_trash` | `trashId` (⚠️ format not fully traced) | likely timestamp | low (local-only semantics) |
| `market_items`, `learned_fixes`, `settings`, `money_settings`, `content_*` | ❌ no record id | — | aggregate/config |

**Critical finding:** `millisecondsSinceEpoch` IDs — (a) একই device-এ একই millisecond-এ দুই record তৈরি হলে duplicate, (b) দুই device-এ একই millisecond সম্ভাব্য → **canonical ID conflict**। Sync শুরুর আগে identity reconciliation বাধ্যতামূলক (Document 02 §Identity)।

**Second finding:** `Hive.add()` auto-increment key device-local — দুই device-এ একই logical record-এর Hive key আলাদা হবে। Key কখনো remote identity হিসেবে ব্যবহার করা যাবে না (approved Decision 2-এর সাথে সামঞ্জস্যপূর্ণ)।

### 5.3 Canonical ID reconciliation — audit-level rule summary (Correction 5)

> বিস্তারিত algorithm Document 02 §C7, Document 05 §9 এবং Document 09 §4.3-এ। এখানে শুধু audit-প্রাপ্ত বাস্তবতা ও সিদ্ধান্তের সারাংশ।

| Audit case | Reality | Design rule |
|---|---|---|
| Existing unique UUID | `collection_*`, new Task Manager path | **কখনো regenerate নয়**; `idSource: uuid` |
| Existing unique millis | `notes`, `expenses`, `habits`, `inbox`, `prices`, `shopping_list`, `inventory`, `nova_history` | **কখনো regenerate নয়** (valid unique); `idSource: legacy-millis`; cross-device collision-এর ঝুঁকি flag |
| Duplicate ID (same id, ≥2 Hive keys) | একই millisecond-এ দুই record বা import duplication | deterministic owner + অন্যগুলো নতুন UUID v4 (`reconciledFrom`); কোনো record delete নয় |
| Missing ID | `qr_history` only | content-derived synthetic id + persisted `idmap`; Hive key কখনো id নয় |
| Cross-device same-ID / different-record | দুই device একই millis id-তে ভিন্ন record | remote index `idOwner` + first-seen generation দিয়ে owner; local অপরটি নতুন UUID + conflict copy |
| Related records / foreign refs | `notes_media`, `note_meta`, `notes_versions`, `ai_trees`, `task_profiles/covers/versions`, `Task.parentId`, `relatedTaskIds` | reconciliation **set** হিসেবে একসাথে remap; child payload duplicate করে owner ও নতুন id উভয়ের জন্য; ambiguous foreign ref → conflict notice |

অতিরিক্ত audit fact: এই সব box map-based, তাই নতুন sidecar/`reconciledFrom` key additive ভাবে রাখা সম্ভব — কোনো Hive adapter change লাগবে না। Reconciliation-এর আগে encrypted safety snapshot বাধ্যতামূলক (Document 09 §6.2 একই format reuse)।

---

## 6. Services / repositories inventory

| File | Class | Responsibility | Sync relevance |
|---|---|---|---|
| `lib/services/deen_store.dart` | `DeenStore`, `SalahEntry`, `MemorizationEntry` | prayer/adhkar/quran/progress/bookmarks/tasbih | serializer source |
| `lib/services/amal_routine.dart` | `AmalRoutineStore`, `AmalItem` | routine list + daily counters | aggregate merge |
| `lib/services/review_scheduler.dart` | `ReviewScheduler` | Leitner review map | aggregate merge |
| `lib/services/deen_progress.dart` | `DeenProgress` | teacher summary | derived (exclude) |
| `lib/services/note_meta.dart` | `NoteMeta` | tags/links/private/PIN/version stack | serializer + PIN exclusion |
| `lib/services/ai_fix_store.dart` | `AiFixStore` | learned words/emoji | small map sync |
| `lib/services/ai_tree_store.dart` | `AiTreeStore` | note/task blueprint | serializer |
| `lib/services/shared_inbox.dart` | `SharedInbox` | 5s clipboard + share polling | **exclusion policy** |
| `lib/services/debt_store.dart` | `DebtStore`, `Debt` | debts CRUD | serializer |
| `lib/services/price_parser.dart` | `PriceParser`, `PriceEntry` | price book entries | serializer |
| `lib/services/market_items.dart` | `MarketItems` | seed + custom items | serializer |
| `lib/services/money_intel.dart` | `MoneyIntel` | budgets/anomaly insights | settings sync |
| `lib/services/ai_settings.dart` | `AiSettings` | AI toggle/provider | settings sync |
| `lib/services/content_repository.dart` | `ContentRepository` | public Quran/Hadith download+cache | **exclude** |
| `lib/services/deen_notifications.dart` | `DeenNotifications` | exact/inexact prayer notifications | device-local |
| `lib/services/notes_media.dart` | `NotesMedia` | method channel for record/play/open | media migration |
| `lib/features/collection_studio/**` | `CollectionStore`, repos, services | full collection module | serializers |
| `lib/features/task_manager/**` | repos + services | task extension + backup | serializers |
| `lib/features/nova_calculator/**`, `lib/nova/**` | calculator | history + notes push | low priority |

---

## 7. Existing backup / sync / auth inventory

### 7.1 Historical names — verification

| Historical reference | Found? | Evidence |
|---|---|---|
| `core/sync` directory | ❌ NOT FOUND | `Get-ChildItem lib -Recurse -Directory` → no `core`, no `sync` |
| Firestore transport | ❌ NOT FOUND | no `firebase`, `firestore`, `cloud_firestore` in `pubspec.yaml`/`lib` |
| `sync_meta.dart` | ❌ NOT FOUND | filename scan |
| `sync_worker.dart` | ❌ NOT FOUND | filename scan |
| `rest_auth.dart` | ❌ NOT FOUND | filename scan |
| `drive_auth.dart` | ❌ NOT FOUND | filename scan |
| `GoogleSignIn` / OAuth client | ❌ NOT FOUND | grep |
| Existing GitHub client | ❌ NOT FOUND | only public **read** via `dart:io HttpClient` in `content_repository.dart` |
| Existing sync engine | ❌ NOT FOUND | — |

**Conclusion:** repository-তে কোনো competing/legacy sync engine নেই। GitHub sync architecture সম্পূর্ণ নতুন করে design করা যাবে; reuse-এর প্রয়োজন নেই, শুধু বিদ্যমান data structures ও storage patterns অনুসরণ করতে হবে।

### 7.2 Existing backup/export (manual only)

| File | Scope | Behaviour | Limits |
|---|---|---|---|
| `lib/features/collection_studio/services/collection_backup_service.dart` | collection categories/items/templates | JSON to `exports/`, merge import by `id` (skip existing) | image **path only**; no checksum/encryption/tombstone/conflict |
| `lib/features/task_manager/services/task_backup_service.dart` | `tasks` + profiles/covers/templates | merge import, `overwrite` only extension rows | cover/attachment path only |
| `lib/features/collection_studio/screens/backup_sheet.dart` | UI | save/copy JSON | — |
| `lib/features/task_manager/screens/task_backup_sheet.dart` | UI | export/import | — |

কোনো `manifest`, `checksum`, `encryption`, `restore preview`, `rollback`, `queue`, `rate-limit` কোড নেই (❌ NOT FOUND)।

### 7.3 Authentication inventory

| Mechanism | Status |
|---|---|
| Cloud account auth | ❌ NOT FOUND |
| GitHub auth / token storage | ❌ NOT FOUND |
| Secure storage | ❌ NOT FOUND (no `flutter_secure_storage`) |
| App lock (local PIN, per-app) | ✅ `android/.../AppLockService.kt` + `LockActivity.kt` + `EventStore.app_lock` — **device-local, cloud auth নয়** |
| AI providers | key compile-time `String.fromEnvironment('LIFEOS_GEMINI_KEY'/'LIFEOS_OPENAI_KEY')` — `lib/services/ai_enhancer.dart`; repo root `googleai.key` gitignored (`.gitignore`) |
| Biometrics | ❌ NOT FOUND |

⚠️ App-lock PIN hash `sha256("lifeos::" + pin)` device-local; sync scope-এ নয়।

---

## 8. Media storage inventory

| Path | Producer | DB reference | Durability |
|---|---|---|---|
| `<docs>/collection_studio/covers/<uuid>.<ext>` | `CollectionImageStore.importPickedFile` | `CollectionItem.coverImagePath`, `CardDesign.backgroundImagePath`, `CardLayer.imagePath` | ✅ durable (documents) |
| `<docs>/collection_studio/exports/` | `CardExportService`, backup service | — | derived |
| `<docs>/task_manager/covers|attachments/<uuid>.<ext>` | `TaskCoverStore` | `TaskCoverConfig.imagePath`, `TaskProfile.attachments[].path` | ✅ durable |
| `<docs>/task_manager/exports/` | `TaskBackupService` | — | derived |
| `<files>/lifeos_media/rec_<millis>.m4a` | `NoteMedia.kt` | `notes_media[noteId][]` | ✅ durable (files dir) |
| `<cache>/...` | `MainActivity.copyStreamToCache` (share), `image_picker` | `InboxItem.path`, **`notes_media` image/video** | ❌ **ephemeral** |

**Findings (✅ VERIFIED):**
1. `notes_screen.dart:2482/2492` — gallery image/video-এর **raw picker path** Hive-এ রাখে, app-managed storage-এ copy করে না। Cache eviction → media হারায়। **Decision 4-এর মূল কারণ।**
2. সব media reference **absolute device path** (`/data/user/0/...`) — restore-এ path remap ছাড়া ভাঙবে।
3. কোনো media checksum/size/refcount/index নেই।
4. `notes_media` record delete-এ ফাইল delete হয় না; cover replace-এ `deleteIfOrphan` আছে (collection/task)।
5. `FileProvider` authority `com.lifeos.lifeos.fileprovider`; `res/xml/file_paths.xml` → `files/lifeos_media/`, `cache/.`।
6. `AndroidManifest.xml`-এ `android:allowBackup` উল্লেখ নেই → default `true`, কোনো `backup_rules`/`data_extraction_rules` নেই ⚠️ → বিস্তারিত read-only audit §8.1-এ (Correction 4)।

### 8.1 Android OS-level backup configuration — read-only audit (Correction 4)

**Verified facts (source read + resource scan, কোনো config change নয়):**

| Check | Result | Evidence |
|---|---|---|
| `android:allowBackup` | **অনুপস্থিত** → platform default `true` | `android/app/src/main/AndroidManifest.xml` `<application>` block (L16–19: label, name, icon only) |
| `android:fullBackupContent` | **অনুপস্থিত** | same manifest |
| `android:dataExtractionRules` | **অনুপস্থিত** | same manifest |
| `android:backupAgent` | অনুপস্থিত | same manifest |
| `res/xml/backup_rules.xml` | **নেই** | `res/xml/`-এ শুধু `app_lock_config.xml`, `file_paths.xml` |
| `res/xml/data_extraction_rules.xml` | **নেই** | same |
| `minSdk` | 24 | `android/app/build.gradle.kts` |
| `targetSdk` | `flutter.targetSdkVersion` (Flutter 3.44 default; API 31+ ধরে design) | `android/app/build.gradle.kts` |
| Release signing | **debug keys** (⚠️ adjacent finding, sync scope-এর বাইরে) | `build.gradle.kts` → `signingConfig = signingConfigs.getByName("debug")` |

**Platform behaviour implications:**

- **Android 6–11 (API 23–30):** `allowBackup=true` + rule absence ⇒ Auto Backup (Google Drive, app-account-scoped) app-private files নিতে পারে, প্রতি app-এ ~25 MB quota; `adb backup`-ও সম্ভব।
- **Android 12+ (API 31+):** `dataExtractionRules` absent হলে cloud backup ও device-to-device (D2D) transfer উভয়ের জন্য legacy default প্রযোজ্য — অর্থাৎ app-private files আবারও include।
- **Cloud backup** Google-এর account key দিয়ে at-rest encrypted, কিন্তু **আমাদের backup passphrase/recovery key দিয়ে E2E encrypted নয়**। **D2D transfer** device-to-device, সাধারণত user-এর নতুন device-এ সরাসরি।
- Hive data `Hive.initFlutter()` ⇒ `/data/user/0/com.lifeos.lifeos/app_flutter` ⇒ default backup scope-এ পড়ে।
- বাস্তবে quota (25 MB) থাকায় বড় media হয়তো যাবে না, কিন্তু **Hive boxes, app-lock prefs, `EventStore` SQLite, ছোট media** যেতে পারে — partial restore মানে inconsistent state-ও সম্ভব।

**কোন local data কখনো unencrypted OS backup-এ যাওয়া উচিত নয়:**

| Data | Location | Sensitivity |
|---|---|---|
| 42 Hive boxes (notes/tasks/finance/deen/inbox) | `app_flutter/*.hive` | plaintext personal data |
| `clipboard` box + `settings.last_clipboard_text` | Hive | clipboard secrets |
| `note_meta._vault.pin`, app-lock prefs `pin_hash` | Hive / SharedPreferences | auth material (weak hash) |
| `deen_settings.lat/lng`, `location_name` | Hive | precise location |
| `EventStore` SQLite (`device_events.db`) | app databases dir | notification/app-usage telemetry |
| Media (`files/lifeos_media`, `app_flutter/lifeos_media`, `collection_studio/`, `task_manager/`) | app-private dirs | personal media |
| AI keys (`googleai.key`, env-injected) | build-time/repo (device-এ persist নয়) | secret — APK-এ embed risk |

**Design recommendation (future Phase 3 config task, এই phase-এ পরিবর্তন নয়):**

1. **Preferred:** `android:allowBackup="false"` — OS backup সম্পূর্ণ বন্ধ; app-এর নিজস্ব encrypted GitHub backup-ই একমাত্র cross-device recovery path। সবচেয়ে সহজ, fail-closed, নতুন file যোগ হলে আবার rule update করার দরকার নেই।
2. **Alternative (যদি user OS D2D convenience চায়):** `allowBackup="true"` + explicit `dataExtractionRules` (API 31+) **এবং** `fullBackupContent` (API ≤30):
   - `<exclude domain="file" path="."/>`, `<exclude domain="database" path="."/>`, `<exclude domain="sharedpref" path="."/>` — অর্থাৎ default-deny, শুধু non-sensitive config allow।
   - `lifeos_media` কখনো include নয় (quota + plaintext)।
   - `android:fullBackupOnly="false"` রাখা।
3. **Hybrid:** OS backup শুধু "sync নিষ্ক্রিয়" state-এ non-sensitive UI preference allow; sensitive boxes সবসময় exclude। এতে নতুন box যোগ হলে allowlist miss করার ঝুঁকি থাকে — তাই **default-deny** নীতি।
4. **Key storage:** Android Keystore-wrapped MK OS backup-এ যাবে না (device-bound), তাই OS-restored device decrypt করতে পারবে না — expected। Passphrase/recovery key-ই আসল path।

**Device migration ও user recovery-তে প্রভাব:**

- `allowBackup=false` করলে uninstall/reinstall বা device change-এ OS আর data ফেরাবে না → user-কে setup-এ স্পষ্ট দেখাতে হবে: **"GitHub backup configure না করলে device হারালে data ফেরানো যাবে না"**, এবং optional local encrypted export offer।
- OS backup-এর partial restore (যেমন Hive গেছে, media quota-তে যায়নি) সবচেয়ে বিপজ্জনক — inconsistent state; তাই full backup বা no backup, partial নয়।
- `sync_metadata` OS backup থেকে ফিরে এলে stale generation নিয়ে আসতে পারে → startup reconciliation (Flow 3 gap check + Flow 16 re-entry gate) বাধ্যতামূলক।
- **এই task-এ কোনো Android config পরিবর্তন করা হয়নি** — শুধু recommendation ও impact documented।

---

## 9. Background / notification / native inventory

| Component | File | Responsibility | Sync relevance |
|---|---|---|---|
| `DeviceMonitorService` | `android/.../DeviceMonitorService.kt` | `START_STICKY` foreground service, 60s sampling, battery/network/screen events | host for periodic work possible, but not a sync scheduler |
| `LifeOSReceivers$Boot` | `LifeOSReceivers.kt` | BOOT_COMPLETED → service start | future background hook |
| `LifeOSReceivers$Power/$Screen` | same | battery/screen events → SQLite | device-local |
| `NotifListenerService` | `NotifListenerService.kt` | notification listener → `EventStore` | device-local |
| `AppLockService` | `AppLockService.kt` | accessibility app-lock | device-local |
| `EventStore` | `EventStore.kt` | SQLite `device_events.db` (events/app_lock/unlocks/attempts) | **exclude** |
| `DeenNotifications` | `lib/services/deen_notifications.dart` | 21-day exact/inexact prayer notifications | device-local |
| WorkManager / JobScheduler | ❌ NOT FOUND | — | future Phase 15 |
| Connectivity listener | ❌ NOT FOUND (native service reads `ConnectivityManager` for events only) | — | future |
| `SharedInbox` timer | `lib/services/shared_inbox.dart` | 5s clipboard polling | privacy + battery |

---

## 10. Reusable components vs missing pieces

### 10.1 Reusable (design must build on these)

| Component | Why reusable |
|---|---|
| Hive 2.2.3 + existing boxes | sidecar-only design-এ existing data untouched থাকে |
| `Uuid` 4.6.0 | canonical ID generation |
| `path_provider` | durable media directory |
| `dart:io HttpClient` pattern (`content_repository.dart`, `ai_enhancer.dart`) | GitHub transport-এর low-level reference (কিন্তু robust retry/timeout wrapper নতুন লিখতে হবে) |
| `CollectionSchema` / `TaskManagerSchema` | box-level versioning + repair pattern (reuse styling, new sync schema separate) |
| `TaskTrashRepository` soft-delete | tombstone semantics-এর UI/JSON precedent |
| `CollectionBackupService` / `TaskBackupService` | serializer/merge precedent (payload shape, skip-by-id) |
| `CollectionImageStore` / `TaskCoverStore` | copy→hash→ref pattern-এর আংশিক precedent (hash নেই) |
| `DeenStore` aggregate APIs | aggregate (single-key) records-এর read/write abstraction |
| `shared_preferences`-style native prefs (Kotlin) | device id storage-এর বিকল্প (তবে Dart-এ secure storage preferred) |
| Existing test harnesses (`task_manager_test_harness.dart`, `collection_test_harness.dart`) | temp-Hive integration test pattern |

### 10.2 Missing (to be created in future phases)

| Missing | Phase |
|---|---|
| Sync metadata / queue / conflicts / devices boxes | 3 |
| Identity reconciliation (millis→UUID mapping, duplicate handling) | 4 |
| Serializers + privacy allowlist + tombstones | 5 |
| `GitHubAuthProvider` (PAT dev / device flow / backend exchange) | 6 |
| `GitHubTransport` (Commit/Tree/Blob/Contents + retry) | 7 |
| Upload queue + verified upload | 8 |
| Download/merge engine | 9 |
| Conflict resolver + UI data | 10 |
| Durable notes media migration | 11 |
| Media backup (index/upload/restore) | 12 |
| Restore manager (preview/safety snapshot/rollback) | 13 |
| Background scheduling + connectivity | 14 |
| Security & multi-device test matrix | 15 |
| Encryption (AES-GCM + recovery key) — **blocking for any public repo upload** | 5/7 |

---

## 11. Technical debt relevant to sync

| # | Debt | Impact | Severity |
|---|---|---|---|
| D1 | 37/42 boxes map-based, no schema enforcement | serializer drift, silent type changes | High |
| D2 | millis-based IDs | cross-device collisions, duplicate records | **Critical** |
| D3 | `qr_history` has no id | needs sidecar identity mapping | Medium |
| D4 | missing `updatedAt` in most boxes | change detection by timestamp impossible | **High** |
| D5 | aggregate single-key records (`v1`, `items`, `known`, `words`) | whole-value conflicts | High |
| D6 | notes image/video refs point to cache | data loss without migration | **Critical** |
| D7 | absolute media paths | restore breakage | High |
| D8 | `task_versions` double-encoded JSON string | serializer complexity | Medium |
| D9 | `Note.tags` + `note_meta.tags` dual source | divergent merge results | Medium |
| D10 | unsalted SHA-256 short PIN in `note_meta._vault` | weak secret if ever uploaded | High (exclude) |
| D11 | clipboard auto-capture every 5s | accidental secret upload | **Critical** (exclude) |
| D12 | no transactional cross-box writes | metadata/data divergence on crash | High (journal design) |
| D13 | `content_data` size unbounded | accidental backup bloat | High (exclude) |
| D14 | `android:allowBackup` absent (default true), no `fullBackupContent`/`dataExtractionRules` | OS-level plaintext backup of sensitive Hive, app-lock prefs, EventStore, media — bypasses GitHub encryption; partial OS restore creates inconsistent state | **High** (§8.1, Correction 4) |
| D15 | public GitHub content sync has no signature verification | trust boundary note | Low |
| D16 | Reconciliation (duplicate/missing ID) has no snapshot/journal yet | interrupted remap could leave half-renamed references | High (design: Document 09 §4.3) |

---

## 12. Risks

| Risk | Description | Mitigation direction |
|---|---|---|
| R1 | Canonical ID collision across devices | identity reconciliation + UUID remap before first upload |
| R2 | Deletion resurrection | tombstones + retention + full-resync guard |
| R3 | Metadata/data divergence | write-ahead journal + hash self-healing on startup |
| R4 | Public repo plaintext leak | encryption mandatory before first upload; allowlist serializer |
| R5 | Media loss during migration | copy→hash→ref-update→verify→delete-old only |
| R6 | GitHub API non-transactional | single batched commit + optimistic parent check + never force push |
| R7 | Android background kill | foreground-first sync; WorkManager best-effort only |
| R8 | Large repo/media quota | sharding + hard size caps + external provider option |
| R9 | Content-id orphan (Deen progress) | content bundle-id contract / mapping table |
| R10 | Restore overwrite | safety snapshot + preview + merge default + rollback journal |
| R11 | Battery/performance on low-end device | bounded queue, streaming hash, no full-DB loads |
| R12 | GitHub token theft | OS keystore; device flow; least privilege; revoke/disconnect |
| R13 | Android OS backup of plaintext app data (bypasses GitHub E2E encryption) | explicit `allowBackup`/extraction-rules policy (§8.1); treat OS restore as untrusted source |
| R14 | Interrupted ID reconciliation corrupts relationships | reconciliation set + encrypted pre-snapshot + journal/resume (Doc 09 §4.3) |

---

## 13. Evidence table (required deliverable)

| Area | Existing implementation | Reusable? | Required future action |
|---|---|---|---|
| Hive bootstrap | `lib/main.dart` (42 boxes, 5 adapters) | ✅ as-is | add sidecar `openBox` calls in Phase 3 (not now) |
| Typed models | `lib/models/{task,note,expense,habit,inbox_item}.dart/.g.dart` | ✅ | read-only serializers; **no model changes** |
| Typed keys | Hive `add()` auto-increment | ✅ keep | never use as remote identity |
| Canonical IDs | embedded `id` (uuid / millis) | ⚠️ mixed | Phase 4 reconciliation + sidecar mapping |
| Collection module | `lib/features/collection_studio/**` | ✅ | serializers for 3 record types + media refs |
| Task extension | `lib/features/task_manager/**` | ✅ | serializers for 7 boxes + covers |
| Deen stores | `lib/services/deen_*.dart`, `amal_routine.dart`, `review_scheduler.dart` | ✅ | aggregate + daily-log serializers |
| Backup services | `collection_backup_service.dart`, `task_backup_service.dart` | ✅ pattern only | new central BackupSerializer; keep manual backup untouched |
| Media (collection/task) | `CollectionImageStore`, `TaskCoverStore` (documents dir) | ✅ durable | index + portable refs |
| Media (notes picker) | raw picker path (`notes_screen.dart`) | ❌ | Phase 12 migration to durable storage |
| Media (voice) | `NoteMedia.kt` → `files/lifeos_media` | ✅ durable | include in media index |
| Clipboard capture | `shared_inbox.dart` (5s polling), `clipboard` box | ❌ for sync | exclude + privacy filter |
| Location | `deen_settings.lat/lng` | ❌ for sync | field-level exclude |
| AI config | `ai_settings.dart`, `String.fromEnvironment`, `googleai.key` | ✅ (must not upload) | document as non-backup |
| Public content | `content_repository.dart`, `content_data/meta` | ❌ for sync | exclude + re-download |
| Native device data | `EventStore.kt` SQLite, prefs | ❌ for sync | exclude |
| Background | `DeviceMonitorService`, boot receiver, notifications | ⚠️ partial | Phase 15 WorkManager + connectivity (new dep) |
| Auth | none (app-lock only) | ❌ | Phase 6 `GitHubAuthProvider` |
| Encryption | none | ❌ | Phase 5/7 AES-GCM + secure storage |
| Tests | 35 test files incl. harnesses | ✅ pattern | add sync test suites |

---

## 14. Corrections to the earlier Phase 1 notes

- `Task` model-এ আরও field আছে: `description`, `deadline`, `category`, `parentId`, `expectedCost`, `completedAt`, `location`, `recurrence` (আগের summary-তে ছিল না)।
- `Task` ID generation mixed: নতুন Task Manager path-এ `Uuid().v4()`, legacy path-এ millis।
- `collection_items`-এ `verification{source,url,fetchedAt,verified,confidence,note}` আছে → AI-derived metadata provenance track করা যায়।
- `prices` has `id` (millis), `qr_history` একমাত্র user box যার কোনো id নেই।

---

## 15. Audit conclusion

- ✅ Audit **complete** for the scope required by Phase 2 design (Hive, models, services, media, auth, background, existing backup, public content).
- ❌ কোনো existing sync engine নেই → নতুন central engine, কিন্তু **existing storage/data untouched**।
- ⚠️ Canonical ID quality (millis) এবং notes media (cache path) — এই দুটি sync শুরুর আগে সমাধান না হলে data loss/corruption risk আছে।
- পরবর্তী documents: `02_TARGET_SYNC_ARCHITECTURE.md` … `11_FINAL_ARCHITECTURE_REVIEW.md`।
