# LifeOS — Phase 1: Full Architecture Audit (read-only)

তারিখ: 2026-11-12
Scope: `lifeos-main` source tree, Hive storage, file/media storage, native Kotlin storage, existing backup code, AI/key config.
Preamble: এই phase-এ কোনো production/storage code পরিবর্তন করা হয়নি। শুধু read-only inspection।

---

## 0. Executive summary

- মোট **42টি Hive box** app startup-এ খোলা হয় (30 core + `learned_fixes` + 4 Collection Studio + 7 Task Manager extension)।
- এর মধ্যে শুধু **5টি box typed HiveObject adapter** ব্যবহার করে (`tasks`, `notes`, `expenses`, `habits`, `inbox`, typeId 0–4)। বাকি **37টি box map/JSON-string based**, অর্থাৎ schema codegen-এ enforce হয় না।
- user-generated data ছাড়াও আছে: (a) downloaded **public content** (`content_data`, `content_meta`), (b) **device-local** native storage (`device_events.db`, SharedPreferences), (c) **secret** (clipboard text, vault PIN hash, AI key config)।
- Existing backup = **দুটি manual JSON export/import service** (Collection Studio, Task Manager)। কোনো cloud sync, checksum, encryption, manifest, tombstone বা conflict handling নেই।
- Sync-এর জন্য সবচেয়ে বড় structural gap: **unstable Hive keys (`add()` auto-increment), `updatedAt`/`revision`-এর অনুপস্থিতি, tombstone-এর অভাব, এবং media-র absolute/device-specific path**।
- Phase 2 (architecture review) ছাড়া কোনো storage code change করা হবে না।

---

## 1. Storage topology

| Layer | Location | Content |
|---|---|---|
| Hive (typed) | `tasks`, `notes`, `expenses`, `habits`, `inbox` | 5 HiveObject models |
| Hive (map-based) | বাকি 37 box | `Map<String, dynamic>` / JSON string |
| Native SQLite | `<app data>/databases/device_events.db` | device events, app-lock config, unlock/attempt logs |
| Native prefs | `SharedPreferences("lifeos_monitor")` | `running` flag |
| Documents | `<docs>/collection_studio/covers|exports` | Collection covers, JSON/PNG export |
| Documents | `<docs>/task_manager/covers|attachments|exports` | Task covers, attachments, export |
| Files | `<files>/lifeos_media/rec_<millis>.m4a` | voice recordings |
| Cache | `<cache>/...` | share-intent images, image_picker temp, inbox images |
| FileProvider | `com.lifeos.lifeos.fileprovider` → `files/lifeos_media/`, `cache/.` | share/view media |

Startup order (verified in `lib/main.dart`): `AiFixStore.init()` → typed boxes → map boxes → Collection boxes + `CollectionSchema.migrate()` → Task boxes + `TaskManagerSchema.migrate()` → notifications → `SharedInbox.startMonitoring()` → `runApp`.

---

## 2. Box-by-box inventory

Legend — Sync class: **A** = personal data (sync + encrypt), **A\*** = personal but sensitive (special handling), **B** = public-derived (exclude), **C** = device/system metadata (exclude), **D** = secret (never upload).

### 2.1 Core typed boxes (5)

| Box | Key | Value shape | Class | Write sites | Media ref | Sync risk |
|---|---|---|---|---|---|---|
| `tasks` | Hive auto int (`add`) | `Task` (HiveObject, typeId 0): `id,title,priority,createdAt,isCompleted,estimatedMinutes,actualMinutes,order,items[],archived,history[],expenseSaved` | A | `tasks_screen.dart`, `task_edit_screen.dart`, `task_quick_capture_sheet.dart`, `task_operations.dart`, `task_trash_repository.dart`, `clipboard_inbox_screen.dart:139`, `qr_scanner_screen.dart:152` | — | key unstable; no `updatedAt`; `id` string is the only stable identity; nested `items`/`history` mutate in place |
| `notes` | Hive auto int | `Note` (typeId 1): `id,title,content,createdAt,updatedAt,isPinned,isArchived,tags` | A | `notes_screen.dart` (add/edit/delete/archive/pin), `screenshot_inbox_screen.dart:314` | via `notes_media` | best-shaped model (`updatedAt` আছে); key unstable |
| `expenses` | Hive auto int | `Expense` (typeId 2): `id,title,amount,category,date,isIncome` | A | `money_screen.dart:1157`, `notes_screen.dart:1527`, `tasks_screen.dart:999` | — | no `updatedAt`; cross-module creation (Notes/Tasks → Money) |
| `habits` | Hive auto int | `Habit` (typeId 3): `id,name,icon,completedDates[],createdAt` | A | `habits_screen.dart:92` (add), `:264` (`completedDates.add` + save) | — | list mutation; no `updatedAt`; key unstable |
| `inbox` | Hive auto int | `InboxItem` (typeId 4): `id,path,text,receivedAt,ocrText,kind,processed` | A | `screenshot_inbox_screen.dart:98` (add), `:144/:323/:671` (`processed=true`), `widgets/screenshot_review_sheet.dart:106`, `shared_inbox.dart` | `path` → cache image (ephemeral) | media fragile; no `updatedAt` |

### 2.2 Core map-based boxes (26)

| Box | Key | Value shape | Class | Primary write sites |
|---|---|---|---|---|
| `qr_history` | auto int | `{text, time}` | A (low value) | `qr_scanner_screen.dart:63`, `qr_history_screen.dart:91` (clear), delete per row |
| `nova_history` | auto int | `{id, category, expr, result, unit, steps[], at}` | A (low) | `nova/nova_widgets.dart:202` |
| `notes_media` | `Note.id` | `List<{type: voice|image|video, path}>` | A* (media ref) | `notes_screen.dart:1939` (save), `:3099` (delete on note delete) |
| `note_meta` | `Note.id`, `_vault` | `{tags[], links[], private}` / `{pin}` | A + D | `services/note_meta.dart` via `notes_screen.dart` |
| `notes_versions` | `Note.id` | `List<snapshot map>` (max 30) | A (heavy) | `NoteMeta.pushVersion` (`notes_screen.dart:2804`) |
| `clipboard` | auto int | `{id, text, type, at, sensitive, starred}` | D | `shared_inbox.dart:87/94`, `clipboard_inbox_screen.dart:82`, putAt/deleteAt |
| `money_settings` | `budgets`, `anomaly_note` | `Map<String,double>` / `String` | A | `money_intel.dart:204`, `money_screen.dart:363` |
| `settings` | mixed | scalars (নিচে §5) | A/D mixed | `app.dart`, `dashboard_screen.dart`, `app_background.dart`, `ai_settings.dart`, `shared_inbox.dart`, `ai_view_screen.dart` |
| `ai_trees` | `n_<noteId>`, `t_<taskId>`, `ticks_n_<noteId>` | blueprint map + `source` / ticks list | A | `ai_tree_store.dart`, `ai_view_screen.dart:47` |
| `debts` | `d_<id>` | `Debt {id,name,amount,kind,date,note,settled}` | A | `debt_store.dart` (`upsert`/`remove`), `debts_screen.dart:515` |
| `prices` | auto int | `PriceEntry {id,item,qty,unit,total,time,src}` | A | `price_parser.dart:282/292` |
| `market_items` | `custom` | `{category: [item,...]}` (user additions only; seed code-এ) | A (low) | `market_items.dart:53` |
| `shopping_list` | auto int | `{id,name,qty,unit,done,addedAt}` | A | `shopping_list_screen.dart:45` (add), putAt (toggle), deleteAt |
| `inventory` | auto int | `{id,name,stock,unit,updatedAt}` | A | `inventory_screen.dart:43` (add), putAt (bump/dedupe) |
| `learned_fixes` | `words`, `emoji` | `Map<String,String>` | A | `ai_fix_store.dart` |

### 2.3 Deen boxes (9)

| Box | Key | Value shape | Class | Notes |
|---|---|---|---|---|
| `deen_settings` | `method,asr,highLat,lat,lng,tzMinutes,offsets,customTimes,notifEnabled,notifToggles` | scalars/maps | A* | `lat/lng` = user location (sensitive); device-specific-ish |
| `salah_log` | `yyyy-MM-dd` | `{fajr|dhuhr|asr|maghrib|isha: {mode,ts}}` | A | day-keyed; per-prayer field merge possible |
| `amal_log` | `yyyy-MM-dd` | `{post_prayer, adhkar_done, night_done, quran_min, routine_amal{amalId:value}}` | A | `routine_amal` → relation to `amal_routines` |
| `amal_routines` | `v1` (single) | `List<AmalItem {id,type,title,arabic,target,isCounted,sourceRef,emoji,enabled,reminderMin}>` | A | single aggregate key → whole-list conflict |
| `tasbih_session` | `current` | `{count,target,...}` | A | single aggregate |
| `deen_meta` | `bookmarks`, `daily_learn_date`, `last_recall` | `List<String>` / scalars | A | bookmark keys (`dua:...`, `hadith:...`) → public content ids |
| `memorization` | public content item id | `{level,nextReview,streak,wrong,lastReview}` | A | content-id dependent |
| `deen_arabic` | `known`, `hard`, `mem`, `teacher_count` | `List<String>` / map | A | single-key lists → list-level merge; `read:`/`mem:` prefixes |
| `deen_review` | `items` | `{wordId: {b,d,l}}` | A | single aggregate map |

### 2.4 Public content (2) — EXCLUDE from backup

| Box | Key | Value | Class |
|---|---|---|---|
| `content_meta` | `ready`, `downloadedAt`, `bundleVersion`, `v:<path>` | scalars | B |
| `content_data` | `<path>`, `manifest.json` | raw JSON string | B (large; re-downloadable) |

### 2.5 Collection Studio (4)

| Box | Key | Value shape | Class | Notes |
|---|---|---|---|---|
| `collection_categories` | category id (+`__seeded__`) | category map: `id,name,iconKey,colorValue,isBuiltin,sortOrder,archived,fields[]` | A | `__seeded__` = metadata (C) |
| `collection_items` | item id | `{schemaVersion,id,categoryId,title,subtitle,description,coverImagePath,metadata,tags,rating,favorite,status,startDate,completionDate,review,notes,createdAt,updatedAt,cardTemplateId,cardDesign,verification,sessions[],quotes[]}` | A | richest model; media path refs |
| `collection_templates` | template id | `{schemaVersion,id,name,categoryKey,builtinKey,isBuiltin,description,design,updatedAt}` | A | user-saved templates; builtin seed |
| `collection_meta` | `schema_version` | int | C | box-level version |

### 2.6 Task Manager extension (7)

| Box | Key | Value shape | Class | Notes |
|---|---|---|---|---|
| `task_profiles` | `Task.id` | `{taskId,startAt,reminderAt,tags[],notes,attachments[],fields,fieldsCategory,legacyFields,customFields,relatedTaskIds[],updatedAt}` | A | attachments = `{name,path,kind}` |
| `task_covers` | `Task.id` | `{taskId,mode,imagePath,styleKey,updatedAt}` | A | media path ref |
| `task_versions` | `Task.id` | **JSON string** of `[{at,data}]` | A (heavy) | double-encoded |
| `task_trash` | `trashId` | `{id,deletedAt,tasks[],profiles[],covers[],schema}` | A | existing soft-delete; closest thing to tombstone |
| `task_templates` | template id | `{id,name,title,description,category,priority,estimatedMinutes,tags,fields,customFields,createdAt,...}` | A | — |
| `task_filters` | filter id | `{id,name,query,category,status,priority,sort,archivedOnly}` | A (low) | no `updatedAt` |
| `task_meta` | `schema_version`, `migrated_at` | scalars | C | box-level version |

---

## 3. Adapters & models

`main.dart` registers exactly 5 adapters: `TaskAdapter` (0), `NoteAdapter` (1), `ExpenseAdapter` (2), `HabitAdapter` (3), `InboxItemAdapter` (4). সব ফাইল `lib/models/*.g.dart`। আর কোনো box-এ Hive adapter নেই — অর্থাৎ 37 box-এ type safety runtime-এ।

Model notes:
- `Task.history` unbounded growth list; `Task.items` embedded checklist (`TaskItem` maps).
- `Note.tags` exists **and** `note_meta.tags` separately → dual source of truth risk.
- `Habit.completedDates` list-in-place mutation (`save()` needed).
- `InboxItem.path` share-intent এর raw path (cache) ধরে রাখে।

---

## 4. Services / stores & CRUD ownership

| Store / service | Box(es) | CRUD |
|---|---|---|
| `DeenStore` | `deen_settings`,`salah_log`,`amal_log`,`amal_routines`(via `AmalRoutineStore`),`tasbih_session`,`deen_meta`,`memorization`,`deen_arabic` | read/write/aggregate |
| `AmalRoutineStore` | `amal_routines` (`v1`), `amal_log` | list write, day counter update |
| `ReviewScheduler` | `deen_review` (`items`) | update/remove, interval logic |
| `DeenProgress` | `deen_arabic.teacher_count`, `deen_review` | write summary |
| `NoteMeta` | `note_meta`, `notes_versions` | tags/links/private/PIN/version stack |
| `AiFixStore` | `learned_fixes` | map merge |
| `AiTreeStore` | `ai_trees` | put/get/delete (`n_`,`t_`) |
| `SharedInbox` | `clipboard`, `inbox`, `settings.last_clipboard_text` | add/dedupe |
| `DebtStore` | `debts` | upsert/remove |
| `PriceParser` | `prices` | addEntry |
| `MarketItems` | `market_items.custom` | add |
| `MoneyIntel` | `money_settings` | budgets read/write |
| `AiSettings` | `settings` | online/provider |
| `CollectionStore` + repos | 4 collection boxes | full CRUD, seeding, repair, reset |
| `Task*Repository` | 7 task boxes | full CRUD, repair, soft-delete/restore |
| `CollectionBackupService` | read all 4 | export/import |
| `TaskBackupService` | tasks + 6 task boxes | export/import |

UI-level writes (representative, all verified): `tasks_screen.dart`, `task_edit_screen.dart`, `task_edit_center_screen.dart`, `task_details_screen.dart`, `notes_screen.dart`, `money_screen.dart`, `habits_screen.dart`, `inbox`/`screenshot_inbox_screen.dart`, `clipboard_inbox_screen.dart`, `shopping_list_screen.dart`, `inventory_screen.dart`, `debts_screen.dart`, `qr_scanner_screen.dart`, `qr_history_screen.dart`, `collection_studio/screens/*`, `content_store_screen.dart:35` (public content delete)।

Deen-এ screen থেকে সরাসরি write প্রায় নেই — সব `DeenStore`/`AmalRoutineStore`/`ReviewScheduler`/`DeenProgress` হয়ে যায় (একটি ব্যতিক্রম: `content_store_screen.dart` content box delete)।

---

## 5. Settings & preferences inventory

`settings` box (verified keys):
| Key | Type | Class |
|---|---|---|
| `theme_index` | int | C (device preference; sync optional) |
| `home_mode` | bool | C |
| `show_fish` | bool | C |
| `ai_online_enabled` | bool | A |
| `ai_provider` | `gemini`/`openai` | A |
| `last_clipboard_text` | String | **D** (raw clipboard content) |

`money_settings`: `budgets` (Map<String,double>), `anomaly_note` (String) → A.
`deen_settings`: `method`, `asr`, `highLat`, `lat`, `lng`, `tzMinutes`, `offsets`, `customTimes`, `notifEnabled`, `notifToggles` → A*, location-sensitive.
`collection_meta.schema_version`, `task_meta.schema_version/migrated_at`, `collection_categories.__seeded__` → C.
`market_items.custom` → A.

---

## 6. Media & file storage

| Path | Producer | Reference field |
|---|---|---|
| `<docs>/collection_studio/covers/<uuid>.<ext>` | `CollectionImageStore.importPickedFile/importFromPath` | `CollectionItem.coverImagePath`, `CardDesign.backgroundImagePath`, `CardLayer.imagePath` |
| `<docs>/collection_studio/exports/` | `CardExportService`, `CollectionBackupService.exportToFile` | — (derived) |
| `<docs>/task_manager/covers/<uuid>.<ext>` | `TaskCoverStore.importCover` | `TaskCoverConfig.imagePath` |
| `<docs>/task_manager/attachments/<uuid>.<ext>` | `TaskCoverStore.importAttachment` | `TaskProfile.attachments[].path` |
| `<docs>/task_manager/exports/` | `TaskBackupService` | — |
| `<files>/lifeos_media/rec_<millis>.m4a` | `NoteMedia.stopRecording` (Kotlin) | `notes_media[noteId][].path` |
| `<cache>/...` | share intent / `image_picker` | `InboxItem.path`, **`notes_media` image/video path** |

Findings:
1. `notes_screen.dart` image/video pick → **raw `image_picker` path** box-এ রাখে, private storage-এ copy করে না → cache eviction-এ media হারায়। Sync-এর আগে অবশ্যই durable copy দরকার।
2. সব media ref **absolute device path**; অন্য device-এ restore-এ path remap লাগবে।
3. `inbox` share image `cacheDir`-এ থাকে (ephemeral)।
4. কোনো media checksum/size/refcount নেই; orphan cleanup শুধু cover replace-এ (`deleteIfOrphan`); note delete-এ box entry মুছে কিন্তু ফাইল না (voice), image/video তো copy-ই হয়নি।
5. ভয়েস recording bitrate 96 kbps AAC — sync-friendly; ছবি unconstrained (large)।

---

## 7. Existing backup / export code (verified)

| Service | Payload | Behaviour | Gap |
|---|---|---|---|
| `collection_backup_service.dart` | `{schema, app:'lifeos', scope:'collection_studio', exportedAt, categories[], items[], templates[]}` | JSON file export (`exports/`), clipboard copy; import = merge-by-id, existing id skip, `error` tolerant | image path-only; no checksum/encryption/remote; no tombstone; no conflict UI |
| `task_backup_service.dart` | `{schema:1, app:'lifeos', scope:'task_manager', exportedAt, tasks[], profiles[], covers[], templates[]}` | merge import, `overwrite` শুধু extension records replace; live tasks never deleted | cover/attachment path-only; no revisions; no cloud |
| `backup_sheet.dart` (Collection UI) | — | save file / copy JSON | same |
| `task_settings_sheet.dart` (Task UI) | — | export/import triggers | same |

কোনো GitHub client, auth, manifest, chunked upload, integrity check, restore preview, rollback কোড নেই।

---

## 8. Deen ContentRepository (public content)

- `repoBase = https://raw.githubusercontent.com/mdtouajhasanshounto/islamic_data/main/` (public GitHub, no auth)।
- `manifest.json` → `{files:[{path,kind,version,count,source}], bundleVersion}`।
- Per-file version guard: `content_meta['v:<path>'] >= file.version` হলে skip; নাহলে `_fetch` → strict JSON decode → `content_data.put(path, raw)`।
- `force: true` = full re-download; `ready`/`downloadedAt`/`bundleVersion` meta-তে।
- **Backup scope থেকে বাদ**: এগুলো public source-এর duplicate, re-downloadable।
- Risk: `deen_review`, `memorization`, `deen_arabic` (`read:`/`mem:`), `deen_meta.bookmarks` — সবই **content item id**-তে keyed। Content bundle update-এ id বদলালে user progress orphan হবে; Phase 2-তে content-id stability/mapping contract দরকার।

---

## 9. Module relationship map

```
Tasks ── expenseSaved ──► Expenses (Money)
Tasks ── id ──► task_profiles / task_covers / task_versions / task_trash / task_filters
Tasks ── 't_<id>' ──► ai_trees
Tasks ── relatedTaskIds ──► Tasks
Notes ── 'n_<id>' ──► ai_trees (blueprint + source)
Notes ── id ──► note_meta (tags/links/private/_vault) / notes_media / notes_versions
Notes ── links[] / scanMentions('@Title') ──► Notes
Notes ──► Expenses (notes_screen:1527)
Inbox ──► Notes / Tasks (convert actions)
Collection items ── categoryId ──► categories
Collection items ── cardTemplateId ──► templates (design copy embedded in item.cardDesign)
Collection items ── coverImagePath / cardDesign.layer.imagePath ──► collection_studio/covers
Deen: amal_log.routine_amal ── amalId ──► amal_routines
Deen: deen_review.items / memorization / deen_arabic / deen_meta.bookmarks ── public content ids
Deen: deen_arabic.teacher_count ──► DeenProgress summary
Prices ──► Shopping List / Inventory / Timeline (read-only derivation)
market_items.custom ──► Shopping List / Inventory item suggestions
```

Cross-module writes: Tasks→Expenses, Notes→Expenses, Inbox→Notes/Tasks, clipboard→Tasks (`clipboard_inbox_screen:139`)। এগুলো sync-এ **event ordering** দরকার (Phase 2 decision)।

---

## 10. AI & API-key configuration

- Toggle: `settings.ai_online_enabled` (default **false**), `settings.ai_provider` (`gemini`|`openai`) — `AiSettings`।
- Keys: শুধু compile-time `String.fromEnvironment('LIFEOS_GEMINI_KEY')` / `'LIFEOS_OPENAI_KEY'`; build-এ dart-define; repo root `googleai.key` gitignored (value কখনো Hive/log/report-এ নেই)।
- Endpoints: `generativelanguage.googleapis.com/v1beta/models/gemini-flash-lite-latest:generateContent` (key query param), `api.openai.com/v1/chat/completions` → `gpt-4o-mini` (Bearer header)।
- Learned data: `learned_fixes` (words/emoji) offline fallback; `ai_trees` blueprint।
- কোনো key/token Hive-এ নেই; কোনো OAuth/token store/secure-storage dependency নেই।
- Security note: Gemini key URL query-তে যায় (`?key=`) → proxy/log-এ leak surface (backup-এর বাইরে, কিন্তু Phase 4-এ GitHub auth design-এ খেয়াল রাখতে হবে)।

---

## 11. Native layer (Kotlin)

| Store | Table/key | Content | Class |
|---|---|---|---|
| `EventStore` (`device_events.db`, SQLite) | `events(id,ts,type,pkg,extra)` | app usage/screen/power/notification events, call-log derived rows | C (device-local, high sensitivity) |
| | `app_lock(pkg,pin_hash,smart_minutes)` | per-app lock **PIN hash** | D (device-bound) |
| | `unlocks(pkg,last_ts)` | unlock timestamps | C |
| | `attempts(id,pkg,ts,ok)` | failed-attempt log | C |
| `SharedPreferences("lifeos_monitor")` | `running` | monitor service flag | C |
| `NoteMedia.kt` | `<files>/lifeos_media` | recordings; FileProvider share | A* (media) |
| `MainActivity.kt` | share-intent temp | `SEND`/`SEND_MULTIPLE`/`VIEW` image → cache path | A (media, ephemeral) |

`AndroidManifest`: INTERNET, CAMERA, RECORD_AUDIO, READ_CALL_LOG, PACKAGE_USAGE_STATS, POST_NOTIFICATIONS, SCHEDULE_EXACT_ALARM, FOREGROUND_SERVICE(+SPECIAL_USE), RECEIVE_BOOT_COMPLETED। Boot receiver আছে → future sync scheduling hook সম্ভব, কিন্তু কোনো WorkManager/connectivity package নেই।

---

## 12. Sync-relevant gap analysis (Phase 3 input)

| Box group | Stable ID | created | updated | revision | tombstone |
|---|---|---|---|---|---|
| `tasks` | `id` (string) | ✅ `createdAt` | ❌ | ❌ | partial (`task_trash`) |
| `notes` | `id` | ✅ | ✅ | ❌ | ❌ |
| `expenses` | `id` | ❌ (শুধু `date`) | ❌ | ❌ | ❌ |
| `habits` | `id` | ✅ | ❌ | ❌ | ❌ |
| `inbox` | `id` (millis string) | ✅ `receivedAt` | ❌ | ❌ | ❌ (`processed` flag) |
| `debts` | `id` | ❌ (date) | ❌ | ❌ | ❌ |
| `prices` | `id` | ✅ `time` | ❌ | ❌ | ❌ |
| `qr_history` | ❌ | `time` | ❌ | ❌ | ❌ |
| `nova_history` | `id` | `at` | ❌ | ❌ | ❌ |
| `clipboard` | `id` | `at` | ❌ (putAt star/type) | ❌ | ❌ |
| `shopping_list` / `inventory` | `id` | `addedAt`/`updatedAt` | partial | ❌ | ❌ |
| Deen logs | composite day key | `ts` (salah only) | — | ❌ | ❌ |
| Deen aggregates | single key (`v1`/`items`/`known`...) | — | ❌ | ❌ | ❌ |
| Collection (3) | `id` | ✅ | ✅ | ❌ | ❌ |
| Task ext. | `taskId`/`id` | ✅ (mostly) | ✅ profile/cover | ❌ | `task_trash` |
| `learned_fixes` | map keys | ❌ | ❌ | ❌ | ❌ |

Additional structural findings:
1. **Hive auto-increment keys** (`add()`) device-local → cross-device identity শুধু embedded `id`। `qr_history`/`clipboard`-এ même `id` আছে, কিন্তু key হিসেবে ব্যবহার হয় না।
2. **Double encoding**: `task_versions` value = JSON **string** of list → serializer-এ second parse লাগবে।
3. **Aggregate single-key records** (`amal_routines.v1`, `deen_review.items`, `deen_arabic.known/hard/mem`, `market_items.custom`, `learned_fixes.words/emoji`) → field/list-level merge ছাড়া whole-value conflict।
4. **Timestamps inconsistent**: কয়েকটায় ISO string, কয়েকটায় millis int (`addedAt`, `updatedAt` inventory) — normalizer দরকার।
5. **Dual tag source**: `Note.tags` vs `note_meta.tags`।
6. **Content-id coupling**: Deen progress ↔ public content ids (orphan risk)।
7. **Secrets in scope**: `clipboard.*`, `settings.last_clipboard_text`, `note_meta._vault.pin` (unsalted SHA-256 of short PIN → trivially brute-forceable), native `pin_hash`।
8. **No secure storage / crypto / connectivity / scheduler dependency** in `pubspec.yaml` — Phase 4/7/10-এ নতুন dependency decision লাগবে।
9. **Media**: notes image/video cache-path-only; absolute paths; no checksums; no media index।
10. **No migration framework** beyond two feature-local `Schema.migrate()`; box-level version শুধু Collection/Task meta-তে।

---

## 13. Proposed sync scope (audit recommendation → Phase 2-এ অনুমোদন লাগবে)

| Module | Sync | Encrypt | Notes |
|---|---|---|---|
| Money: `expenses`, `money_settings`, `debts`, `prices`, `shopping_list`, `inventory`, `market_items.custom` | ✅ | ✅ | prices history large হতে পারে → batching |
| Tasks: `tasks` + 7 task boxes | ✅ | ✅ | covers/attachments media 별도 |
| Notes: `notes`, `note_meta` (PIN বাদে), `notes_media` meta + files, `notes_versions`, `ai_trees` | ✅ | ✅ | `_vault` exclude/re-derive |
| Habits | ✅ | ✅ | list merge |
| Inbox | ⚠️ optional | ✅ | `path` ephemeral; sync না করাই ভালো (Phase 2 decision) |
| Clipboard (`clipboard`, `last_clipboard_text`) | ❌ default | — | secret; user-opt-in ছাড়া নয় |
| Deen progress (9 boxes) | ✅ | ✅ | `deen_settings.lat/lng` optional/exclude |
| Public content (`content_data`, `content_meta`) | ❌ | — | re-download |
| Collection Studio (3 + covers/exports) | ✅ | ✅ | exports derived → exclude |
| Settings prefs (`theme_index`, `home_mode`, `show_fish`) | ⚠️ optional | — | device preference |
| `learned_fixes` | ✅ | ✅ | small |
| Native SQLite (`device_events.db`, app-lock, attempts) | ❌ | — | device-local, D |
| `collection_meta`, `task_meta`, `__seeded__` | ❌ | — | rebuildable metadata |

---

## 14. Critical-rule check (বর্তমান অবস্থা)

| Rule | Status |
|---|---|
| existing user data delete নয় | ✅ এই audit-এ কোনো write নেই |
| Hive migration ছাড়া storage replace নয় | ✅ কোনো migration চালানো হয়নি |
| API key upload নয় | ✅ key কোথাও persist হয় না |
| internet-নির্ভর local functionality নয় | ✅ বর্তমান app offline-first |
| GitHub confirm ছাড়া "backup success" নয় | ✅ কোনো cloud code নেই, claim-ও নেই |
| conflict silently discard নয় | ⚠️ existing import-এ skip-only merge (conflict ধরা হয় না) |
| public Islamic content duplicate নয় | ✅ content box আলাদা, backup scope-এ বাদ |
| AI/theme/routing architecture preserve | ✅ অপরিবর্তিত |

---

## 15. Verification & next step

- এই phase-এ `flutter analyze`/`flutter test` চালানো হয়নি (কোনো code change নেই; শেষ verified state: analyze-এ 17 pre-existing unrelated issue, task_manager suite 43/43 pass)।
- Report artifact: `docs/sync/phase1_audit.md` (এই ফাইল) — শুধু documentation, runtime impact নেই।
- **পরবর্তী:** Phase 2 architecture design review — SyncManager/SyncQueue/SyncRepository/GitHubClient/BackupSerializer/RestoreManager/ConflictResolver/IntegrityChecker/EncryptionService/SyncScheduler-এর দায়িত্ব, record envelope (id/schemaVersion/module/createdAt/updatedAt/revision/deviceId/tombstone/attachments) কোথায় থাকবে (existing record না বদলে sidecar approach), media upload strategy, auth flow, এবং per-box conflict policy।
