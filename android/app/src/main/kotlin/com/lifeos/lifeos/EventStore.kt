package com.lifeos.lifeos

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper

class EventStore private constructor(ctx: Context) :
    SQLiteOpenHelper(ctx.applicationContext, "device_events.db", null, 2) {

    companion object {
        @Volatile private var inst: EventStore? = null
        fun get(ctx: Context): EventStore = inst ?: synchronized(this) {
            inst ?: EventStore(ctx.applicationContext).also { inst = it }
        }
    }

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            "CREATE TABLE IF NOT EXISTS events(" +
                "id INTEGER PRIMARY KEY AUTOINCREMENT, " +
                "ts INTEGER NOT NULL, " +
                "type TEXT NOT NULL, " +
                "pkg TEXT, " +
                "extra TEXT)"
        )
        db.execSQL("CREATE INDEX IF NOT EXISTS idx_events_ts ON events(ts)")
        db.execSQL(
            "CREATE TABLE IF NOT EXISTS app_lock(" +
                "pkg TEXT PRIMARY KEY, " +
                "pin_hash TEXT NOT NULL, " +
                "smart_minutes INTEGER NOT NULL DEFAULT 0)"
        )
        db.execSQL(
            "CREATE TABLE IF NOT EXISTS unlocks(" +
                "pkg TEXT PRIMARY KEY, " +
                "last_ts INTEGER NOT NULL)"
        )
        db.execSQL(
            "CREATE TABLE IF NOT EXISTS attempts(" +
                "id INTEGER PRIMARY KEY AUTOINCREMENT, " +
                "pkg TEXT NOT NULL, " +
                "ts INTEGER NOT NULL, " +
                "ok INTEGER NOT NULL)"
        )
        createPhonexTables(db)
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        createPhonexTables(db)
    }

    private fun createPhonexTables(db: SQLiteDatabase) {
        db.execSQL("CREATE TABLE IF NOT EXISTS app_limits(pkg TEXT PRIMARY KEY, minutes INTEGER NOT NULL, action TEXT NOT NULL DEFAULT 'warn')")
        db.execSQL("CREATE TABLE IF NOT EXISTS focus_rules(id INTEGER PRIMARY KEY AUTOINCREMENT, pkg TEXT NOT NULL, start_min INTEGER NOT NULL, end_min INTEGER NOT NULL, days_mask INTEGER NOT NULL DEFAULT 127, enabled INTEGER NOT NULL DEFAULT 1, label TEXT)")
        db.execSQL("CREATE TABLE IF NOT EXISTS phonex_settings(key TEXT PRIMARY KEY, value TEXT)")
    }

    fun insert(ts: Long, type: String, pkg: String? = null, extra: String? = null) {
        try {
            val cv = ContentValues().apply {
                put("ts", ts)
                put("type", type)
                put("pkg", pkg)
                put("extra", extra)
            }
            writableDatabase.insert("events", null, cv)
        } catch (_: Exception) {}
    }

    fun query(from: Long, to: Long): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        try {
            val c = readableDatabase.rawQuery(
                "SELECT id, ts, type, pkg, extra FROM events WHERE ts >= ? AND ts <= ? ORDER BY ts",
                arrayOf(from.toString(), to.toString())
            )
            while (c.moveToNext()) {
                out.add(
                    mapOf(
                        "id" to c.getLong(0),
                        "ts" to c.getLong(1),
                        "type" to c.getString(2),
                        "pkg" to c.getString(3),
                        "extra" to c.getString(4)
                    )
                )
            }
            c.close()
        } catch (_: Exception) {}
        return out
    }

    fun clearBefore(ts: Long) {
        try { writableDatabase.delete("events", "ts < ?", arrayOf(ts.toString())) } catch (_: Exception) {}
    }

    fun clearAllEvents() {
        try { writableDatabase.delete("events", null, null) } catch (_: Exception) {}
    }

    fun setLock(pkg: String, pinHash: String, smartMinutes: Int) {
        try {
            val cv = ContentValues().apply {
                put("pkg", pkg)
                put("pin_hash", pinHash)
                put("smart_minutes", smartMinutes)
            }
            writableDatabase.insertWithOnConflict("app_lock", null, cv, SQLiteDatabase.CONFLICT_REPLACE)
        } catch (_: Exception) {}
    }

    fun removeLock(pkg: String) {
        try { writableDatabase.delete("app_lock", "pkg = ?", arrayOf(pkg)) } catch (_: Exception) {}
    }

    fun lockConfig(pkg: String): Map<String, Any?>? {
        try {
            val c = readableDatabase.rawQuery(
                "SELECT pin_hash, smart_minutes FROM app_lock WHERE pkg = ?",
                arrayOf(pkg)
            )
            if (c.moveToFirst()) {
                val m = mapOf("pin_hash" to c.getString(0), "smart_minutes" to c.getInt(1))
                c.close()
                return m
            }
            c.close()
        } catch (_: Exception) {}
        return null
    }

    fun lockedPackages(): List<String> {
        val out = mutableListOf<String>()
        try {
            val c = readableDatabase.rawQuery("SELECT pkg FROM app_lock", null)
            while (c.moveToNext()) out.add(c.getString(0))
            c.close()
        } catch (_: Exception) {}
        return out
    }

    fun markUnlock(pkg: String, ts: Long) {
        try {
            val cv = ContentValues().apply { put("pkg", pkg); put("last_ts", ts) }
            writableDatabase.insertWithOnConflict("unlocks", null, cv, SQLiteDatabase.CONFLICT_REPLACE)
        } catch (_: Exception) {}
    }

    fun lastUnlock(pkg: String): Long {
        try {
            val c = readableDatabase.rawQuery("SELECT last_ts FROM unlocks WHERE pkg = ?", arrayOf(pkg))
            if (c.moveToFirst()) {
                val v = c.getLong(0)
                c.close()
                return v
            }
            c.close()
        } catch (_: Exception) {}
        return 0L
    }

    fun addAttempt(pkg: String, ts: Long, ok: Boolean) {
        try {
            val cv = ContentValues().apply {
                put("pkg", pkg); put("ts", ts); put("ok", if (ok) 1 else 0)
            }
            writableDatabase.insert("attempts", null, cv)
        } catch (_: Exception) {}
    }

    fun failedAttempts(pkg: String): Int {
        try {
            val c = readableDatabase.rawQuery(
                "SELECT COUNT(*) FROM attempts WHERE pkg = ? AND ok = 0",
                arrayOf(pkg)
            )
            if (c.moveToFirst()) {
                val v = c.getInt(0)
                c.close()
                return v
            }
            c.close()
        } catch (_: Exception) {}
        return 0
    }

    fun clearAttempts(pkg: String) {
        try { writableDatabase.delete("attempts", "pkg = ?", arrayOf(pkg)) } catch (_: Exception) {}
    }

    // ─── PhoneX limits / focus / settings ────────────────────────────────
    fun setAppLimit(pkg: String, minutes: Int, action: String) {
        try {
            if (minutes <= 0) { writableDatabase.delete("app_limits", "pkg = ?", arrayOf(pkg)); return }
            val cv = ContentValues().apply { put("pkg", pkg); put("minutes", minutes); put("action", action) }
            writableDatabase.insertWithOnConflict("app_limits", null, cv, SQLiteDatabase.CONFLICT_REPLACE)
        } catch (_: Exception) {}
    }
    fun appLimit(pkg: String): Map<String, Any?>? {
        try {
            val c = readableDatabase.rawQuery("SELECT minutes, action FROM app_limits WHERE pkg = ?", arrayOf(pkg))
            if (c.moveToFirst()) { val m = mapOf("pkg" to pkg, "minutes" to c.getInt(0), "action" to c.getString(1)); c.close(); return m }
            c.close()
        } catch (_: Exception) {}
        return null
    }
    fun appLimits(): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        try {
            val c = readableDatabase.rawQuery("SELECT pkg, minutes, action FROM app_limits", null)
            while (c.moveToNext()) out.add(mapOf("pkg" to c.getString(0), "minutes" to c.getInt(1), "action" to c.getString(2)))
            c.close()
        } catch (_: Exception) {}
        return out
    }
    fun addFocusRule(pkg: String, startMin: Int, endMin: Int, daysMask: Int, label: String?): Long {
        return try {
            val cv = ContentValues().apply { put("pkg", pkg); put("start_min", startMin); put("end_min", endMin); put("days_mask", daysMask); put("enabled", 1); put("label", label) }
            writableDatabase.insert("focus_rules", null, cv)
        } catch (_: Exception) { -1L }
    }
    fun focusRules(): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        try {
            val c = readableDatabase.rawQuery("SELECT id, pkg, start_min, end_min, days_mask, enabled, label FROM focus_rules ORDER BY start_min", null)
            while (c.moveToNext()) out.add(mapOf("id" to c.getLong(0), "pkg" to c.getString(1), "startMin" to c.getInt(2), "endMin" to c.getInt(3), "daysMask" to c.getInt(4), "enabled" to (c.getInt(5) == 1), "label" to c.getString(6)))
            c.close()
        } catch (_: Exception) {}
        return out
    }
    fun setFocusRuleEnabled(id: Long, enabled: Boolean) {
        try { val cv = ContentValues().apply { put("enabled", if (enabled) 1 else 0) }; writableDatabase.update("focus_rules", cv, "id = ?", arrayOf(id.toString())) } catch (_: Exception) {}
    }
    fun removeFocusRule(id: Long) {
        try { writableDatabase.delete("focus_rules", "id = ?", arrayOf(id.toString())) } catch (_: Exception) {}
    }
    fun phonexSetting(key: String): String? {
        try {
            val c = readableDatabase.rawQuery("SELECT value FROM phonex_settings WHERE key = ?", arrayOf(key))
            if (c.moveToFirst()) { val v = c.getString(0); c.close(); return v }
            c.close()
        } catch (_: Exception) {}
        return null
    }
    fun setPhonexSetting(key: String, value: String?) {
        try {
            if (value == null) { writableDatabase.delete("phonex_settings", "key = ?", arrayOf(key)); return }
            val cv = ContentValues().apply { put("key", key); put("value", value) }
            writableDatabase.insertWithOnConflict("phonex_settings", null, cv, SQLiteDatabase.CONFLICT_REPLACE)
        } catch (_: Exception) {}
    }
    fun phonexSettings(): Map<String, Any?> {
        val out = mutableMapOf<String, Any?>()
        try {
            val c = readableDatabase.rawQuery("SELECT key, value FROM phonex_settings", null)
            while (c.moveToNext()) out[c.getString(0)] = c.getString(1)
            c.close()
        } catch (_: Exception) {}
        return out
    }
}
