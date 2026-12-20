import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lifeos/models/task.dart';
import 'package:lifeos/models/note.dart';
import 'package:lifeos/models/expense.dart';
import 'package:lifeos/models/habit.dart';
import 'package:lifeos/models/inbox_item.dart';
import 'package:lifeos/app.dart';
import 'package:lifeos/core/sync/sync_repository.dart';
import 'package:lifeos/core/sync/wiring/auto_sync_service.dart';
import 'package:lifeos/features/collection_studio/repositories/collection_boxes.dart';
import 'package:lifeos/features/collection_studio/repositories/collection_migrations.dart';
import 'package:lifeos/features/task_manager/repositories/task_manager_boxes.dart';
import 'package:lifeos/features/task_manager/repositories/task_manager_migrations.dart';
import 'package:lifeos/features/task_manager/services/task_reminder_service.dart';
import 'package:lifeos/services/ai_fix_store.dart';
import 'package:lifeos/services/bazar.dart';
import 'package:lifeos/services/deen_notifications.dart';
import 'package:lifeos/services/shared_inbox.dart';
import 'package:lifeos/features/life_tools/home_widget_data.dart';
import 'package:lifeos/features/life_tools/life_tools_notifications.dart';
import 'package:lifeos/features/life_tools/life_tools_store.dart';
import 'package:lifeos/widgets/splash_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final bootStart = DateTime.now();
  await Hive.initFlutter();

  // Splash/flash screen সবার আগে: settings পড়ে logo animation
  // চালু, তারপর বাকি data load — খালি/কালো পর্দা নয়।
  await Hive.openBox('settings');
  SplashGate.bootShown = true;
  runApp(const BootSplashApp());

  // Adapters must be registered before any typed box is opened.
  Hive.registerAdapter(TaskAdapter());
  Hive.registerAdapter(NoteAdapter());
  Hive.registerAdapter(ExpenseAdapter());
  Hive.registerAdapter(HabitAdapter());
  Hive.registerAdapter(InboxItemAdapter());

  // Sidecar bootstrap only reads the tiny flag file when the flag is off.
  await SyncRepository.bootstrap();

  // Independent boxes/services open concurrently. Same data, same ordering
  // guarantees, but no sequential file-I/O queue before the first frame.
  await Future.wait([
    Hive.openBox<Task>('tasks'),
    Hive.openBox<Note>('notes'),
    Hive.openBox<Expense>('expenses'),
    Hive.openBox<Habit>('habits'),
    Hive.openBox<InboxItem>('inbox'),
    Hive.openBox('qr_history'),
    Hive.openBox('nova_history'),
    Hive.openBox('notes_media'),
    Hive.openBox('note_meta'),
    Hive.openBox('notes_versions'),
    Hive.openBox('clipboard'),
    Hive.openBox('money_settings'),
    Hive.openBox('settings'),
    Hive.openBox('ai_trees'),
    Hive.openBox('debts'),
    Hive.openBox('prices'),
    Hive.openBox('market_items'),
    Hive.openBox('shopping_list'),
    Hive.openBox('bazar'),
    Hive.openBox('inventory'),
    Hive.openBox('deen_settings'),
    Hive.openBox('salah_log'),
    Hive.openBox('amal_log'),
    Hive.openBox('amal_routines'),
    Hive.openBox('tasbih_session'),
    Hive.openBox('deen_meta'),
    Hive.openBox('memorization'),
    Hive.openBox('deen_arabic'),
    Hive.openBox('deen_review'),
    Hive.openBox('content_meta'),
    Hive.openBox('content_data'),
    LifeTools.open(),
    AiFixStore.init(),
    CollectionBoxes.openAll(),
    TaskManagerBoxes.openAll(),
    initializeDateFormatting('bn'),
  ]);

  // Both migrations only touch their own extension metadata boxes and must
  // stay after the corresponding openAll() calls above.
  await Future.wait([CollectionSchema.migrate(), TaskManagerSchema.migrate()]);

  // পুরোনো Shopping List একবার বাজারের তালিকায়, দামের ইতিহাস বাজারে
  // merge (নোটের নতুন দামসহ)। পুরোনো box মোছা হয় না।
  BazarStore.migrateLegacy();

  // Animation-টা অন্তত পুরোটা দেখা যাক (load দ্রুত হলেও)।
  final elapsed = DateTime.now().difference(bootStart);
  if (elapsed < SplashGate.duration) {
    await Future<void>.delayed(SplashGate.duration - elapsed);
  }

  runApp(const LifeOSApp());

  // Permission prompts and 7-day prayer re-scheduling are not needed for the
  // first frame; run them as soon as the UI is visible.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(_startDeferredServices());
  });
}

Future<void> _startDeferredServices() async {
  await DeenNotifications.init();
  await DeenNotifications.rescheduleAll();
  // Task reminders share the same plugin; reconcile Hive records with the
  // platform schedule on every startup (covers restart and timezone moves).
  TaskReminderService.markPlatformReady();
  await TaskReminderService.reconcile();
  SharedInbox.startMonitoring();
  // ওষুধ/পানি/জন্মদিন/subscription/document reminder + home widget তথ্য।
  unawaited(LifeToolsNotifications.rescheduleAll());
  unawaited(HomeWidgetData.push());
  // Offline-first auto sync: app খুললে, resume-এ, নেট ফিরলে আর
  // foreground-এ বিরতিতে নিজে নিজে sync (setup + remembered unlock
  // থাকলে)। Setup না থাকলে কিছুই করে না।
  unawaited(AutoSyncService.instance.start());
}
