# LIFEOS TASKFLOW — Phase 3 Final Report

**তারিখ:** ১৭ ডিসেম্বর ২০২৬
**ভিত্তি:** পাঠানো ZIP-এর কোডের বিপরীতে Phase 3 prompt মিলিয়ে audit, তারপর বাকি অংশ বাস্তবায়ন। Phase 4 শুরু করা হয়নি। কোনো commit/push হয়নি।

## Changed / created files

| ফাইল | পরিবর্তন |
|---|---|
| `lib/features/task_manager/services/task_operations.dart` | নতুন `createTask`, `addSubtask`, `deleteSubtree`, `addHistory`; `updateMetadata`-তে title/description/category/deadline/estimatedMinutes যোগ |
| `lib/screens/tasks_screen.dart` | subtask যোগ, delete, Money expense-link — তিনটাই Central Engine দিয়ে |
| `lib/features/task_manager/screens/task_quick_capture_sheet.dart` | বাংলা/Banglish natural-language parser (`TaskBrain`) বসানো; manual পছন্দ parser-এর ওপরে; তৈরি engine দিয়ে |
| `lib/features/task_manager/screens/task_edit_screen.dart` | সব metadata engine দিয়ে; AI subtask engine দিয়ে; সরাসরি `task.save()` সরানো |
| `lib/features/task_manager/screens/taskflow_workspace_screen.dart` | My Lists-এ সাজানোর ব্যবস্থা: সাজানো ক্রম / নাম / অগ্রগতি / নতুন আগে |
| `test/features/task_manager/taskflow_phase3_test.dart` | নতুন ৬টি test (নিচে) |

## Screens and workflows implemented

- Taskflow Workspace: ওভারভিউ (আজ/ওভারডিউ/সামনের ৭ দিন/অগ্রগতি/quick action), তালিকা (বানানো/সম্পাদনা/খোঁজা/আর্কাইভ/সাজানো), প্রজেক্ট (linked list/task), লক্ষ্য (linked project/task, progress), সব কাজ (list/tree, search, priority/status/tag filter)।
- Quick capture: form-এর পাশাপাশি বাংলা/Banglish লেখা থেকে deadline, priority, category, recurrence, expected cost ও shopping item বোঝে; যেমন "কাল সকালে জরুরি পড়া শেষ করব"। Cloud AI draft আগের মতোই ঐচ্ছিক ও অনুমতিসাপেক্ষ।
- Task Details: read-only, edit button নেই।
- Edit Center / Task Editor: list, status, tag, dependency, series, priority, category, deadline, recurrence, title, description, estimated time — সব centralized, সব engine দিয়ে। Cover/profile/version সংরক্ষিত।

## Legacy mutation paths centralized

- Tasks screen `_toggleComplete`, Dashboard quick-complete, Workspace, Details, Edit Center bulk complete, Editor reopen — সব `TaskOperations.setCompleted` দিয়ে; UI আগে থেকে `isCompleted` বদলায় না।
- Recurrence-এর একটাই পথ: `TaskOperations.spawnNextOccurrence`, series+deadline অনুযায়ী idempotent। পুরোনো `_spawnNextInstance` নেই।
- Archive/restore/reschedule/metadata/subtask/delete/history — engine দিয়ে।

## Remaining direct Task creation (final audit)

নিচের জায়গাগুলোতে নতুন task সরাসরি Hive box-এ যোগ হয়। এগুলো existing task বদলায় না, শুধু নতুন তৈরি করে, তাই data-loss ঝুঁকি নেই; তবু পুরোপুরি engine-এ নিতে চাইলে পরের ধাপে করা যাবে:

- `lib/screens/clipboard_inbox_screen.dart`
- `lib/screens/qr_scanner_screen.dart`
- `lib/widgets/command_sheet.dart`
- `lib/widgets/screenshot_review_sheet.dart`

## Tests

নতুন লেখা ৬টি test (`taskflow_phase3_test.dart`): engine create/subtask/delete, metadata persistence, বাংলা parser, Workspace empty state ও tab navigation, populated list/project/goal, 720x1600 layout overflow।

**এই testগুলো এখানে চালানো হয়নি, তাই pass বলা হচ্ছে না।** Analyze, dart format ও git diff-ও এখানে চালানো হয়নি; ZIP-এ git history ছিল না। নিজের PC-তে যাচাইয়ের command:

```powershell
dart format lib/features/task_manager/services/task_operations.dart lib/screens/tasks_screen.dart lib/features/task_manager/screens/task_quick_capture_sheet.dart lib/features/task_manager/screens/task_edit_screen.dart lib/features/task_manager/screens/taskflow_workspace_screen.dart test/features/task_manager/taskflow_phase3_test.dart
flutter analyze
flutter test test/features/task_manager
git diff --check
git diff --stat
git status --short
```

## Remaining risks and deferred work

- Runtime/device test বাকি: Workspace, quick capture parser ও Editor নিজের ফোনে চালিয়ে দেখা দরকার।
- ওপরে বলা ৪ জায়গায় সরাসরি task creation রয়ে গেছে।
- Phase 4 (Calendar ও Kanban) শুরু করা হয়নি; অনুমোদনের অপেক্ষায়।
