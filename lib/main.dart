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
import 'package:lifeos/features/collection_studio/repositories/collection_boxes.dart';
import 'package:lifeos/features/collection_studio/repositories/collection_migrations.dart';
import 'package:lifeos/features/task_manager/repositories/task_manager_boxes.dart';
import 'package:lifeos/features/task_manager/repositories/task_manager_migrations.dart';
import 'package:lifeos/services/ai_fix_store.dart';
import 'package:lifeos/services/deen_notifications.dart';
import 'package:lifeos/services/shared_inbox.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();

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
    AiFixStore.init(),
    CollectionBoxes.openAll(),
    TaskManagerBoxes.openAll(),
    initializeDateFormatting('bn'),
  ]);

  // Both migrations only touch their own extension metadata boxes and must
  // stay after the corresponding openAll() calls above.
  await Future.wait([CollectionSchema.migrate(), TaskManagerSchema.migrate()]);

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
  SharedInbox.startMonitoring();
}
