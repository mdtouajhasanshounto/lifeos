# LIFEOS TASKFLOW — Phase 4 Final Report

**তারিখ:** ১৭ ডিসেম্বর ২০২৬
**ভিত্তি:** Phase 3 complete অবস্থার কোড। Phase 3-এর test/analyze নিজের PC-তে চালিয়ে নিশ্চিত করা এখনো বাকি ছিল; সেই সতর্কতা মাথায় রেখেই Phase 4 বানানো হয়েছে। Phase 5 শুরু করা হয়নি। কোনো commit/push হয়নি।

**বসানোর ক্রম:** আগে `lifeos-taskflow-phase3-complete.zip`, তারপর এই Phase 4 ZIP।

## Calendar features completed

- দিন / সপ্তাহ / মাস view, আগের-পরের navigation, "আজ" shortcut, আজকের তারিখে আলাদা border।
- Deadline অনুযায়ী task; title, priority, completion, list, status, deadline/time দেখায়।
- ওভারডিউ লাল চিহ্নে আলাদা; তারিখ ছাড়া কাজ আলাদা অংশে, কোনো তারিখ বানিয়ে দেওয়া হয় না।
- তারিখে tap করে সেই দিনের কাজ; task-এ tap করলে Details; মেনু থেকে Editor, তারিখ বদল (সময় অপরিবর্তিত থাকে), complete/reopen।
- বাছা তারিখে নতুন কাজ যোগ (ওই দিনের রাত ১১:৫৯ deadline)।
- সব mutation `TaskOperations` দিয়ে: `createTask`, `reschedule`, `setCompleted`।

## Kanban features completed

- কলাম: বাকি (To Do), চলছে (In Progress), আটকে (Blocked — বিদ্যমান status বলে আলাদা কলাম), শেষ (Done)।
- প্রতিটি কলামে task সংখ্যা, খালি কলামে empty state, overdue চিহ্ন, অনুভূমিক scroll।
- Long-press drag করে কলাম বদল; বিকল্প হিসেবে কার্ডের মেনুতে "সরাও" অপশন।
- কার্ডে Details, Edit, complete/reopen, status বদল, priority বদল।
- সব mutation engine দিয়ে: নতুন `TaskOperations.moveToStatus` (done হলে complete, অন্য কলামে গেলে reopen করে status), `setCompleted`, `updateMetadata`। Task কখনো নতুন করে তৈরি হয় না; id, history, profile, cover, metadata অপরিবর্তিত।

## Filters and search (দুই view-তেই)

Search, তালিকা, প্রজেক্ট, অগ্রাধিকার, অবস্থা, ট্যাগ, ওভারডিউ, শেষ হয়েছে, তারিখের পরিসর, আর "ফিল্টার মুছো" reset। Filter কোনো record বদলায় না।

## Navigation changes

Taskflow Workspace-এ দুটি নতুন tab: **ক্যালেন্ডার** ও **কানবান**। আগের পাঁচ tab অপরিবর্তিত। Global theme বদলানো হয়নি; `AppTheme`-ই ব্যবহার হয়েছে। নতুন dependency নেই, নতুন Hive field/box/typeId নেই।

## Changed and created files

নতুন:
- `lib/features/task_manager/screens/taskflow_calendar_screen.dart`
- `lib/features/task_manager/screens/taskflow_kanban_screen.dart`
- `lib/features/task_manager/services/taskflow_board_service.dart` (grouping, column mapping, filter — pure logic)
- `lib/features/task_manager/widgets/taskflow_filter_bar.dart`
- `lib/features/task_manager/widgets/taskflow_task_card.dart`
- `test/features/task_manager/taskflow_phase4_test.dart` (১০টি test)

বদলানো:
- `lib/features/task_manager/screens/taskflow_workspace_screen.dart` (দুটি tab)
- `lib/features/task_manager/services/task_operations.dart` (`moveToStatus`, status constant)

## Tests, analyze, formatting, git — সৎ হিসাব

১০টি Phase 4 test লেখা হয়েছে: calendar grouping, সপ্তাহ/মাস হিসাব, overdue, reschedule-এ id/metadata সংরক্ষণ, kanban mapping, moveToStatus complete/reopen, filter, calendar/kanban widget, 720x1600-তে tab navigation।

**এখানে test, analyze, format চালানো হয়নি, তাই pass বলা হচ্ছে না।** ZIP-এ git history না থাকায় git status/diff দেওয়া যায়নি। নিজের PC-তে:

```powershell
dart format lib/features/task_manager/screens/taskflow_calendar_screen.dart lib/features/task_manager/screens/taskflow_kanban_screen.dart lib/features/task_manager/services/taskflow_board_service.dart lib/features/task_manager/widgets/taskflow_filter_bar.dart lib/features/task_manager/widgets/taskflow_task_card.dart lib/features/task_manager/screens/taskflow_workspace_screen.dart lib/features/task_manager/services/task_operations.dart test/features/task_manager/taskflow_phase4_test.dart
flutter analyze
flutter test test/features/task_manager
git diff --check
git diff --stat
git status --short
```

## Remaining risks

- ফোনে drag-and-drop ও 720x1600 layout runtime যাচাই বাকি।
- Phase 3-এর test ফল এখনো অজানা; Phase 4 তার ওপর দাঁড়িয়ে।
- Dependency-aware reschedule: বিদ্যমান engine-এর `reschedule`-ই ব্যবহার হয়েছে, আলাদা নিয়ম যোগ করা হয়নি।

## Confirmation

- Phase 5 শুরু করা হয়নি।
- কোনো commit বা push করা হয়নি।
- Notification, Pomodoro, AI Planner, Voice, নতুন sync — কিছুই যোগ হয়নি।
