package com.student.schedule

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

data class ExamGuardRecord(
    val guardId: Int,
    val scheduleId: String,
    val week: Int,
    val subjectName: String,
    val courseCode: String,
    val room: String,
    val examTimeText: String,
    val warnAtMillis: Long,
    val enforceAtMillis: Long,
    val examStartMillis: Long,
    val examEndMillis: Long,
    val dismissed: Boolean = false
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("guardId", guardId)
        put("scheduleId", scheduleId)
        put("week", week)
        put("subjectName", subjectName)
        put("courseCode", courseCode)
        put("room", room)
        put("examTimeText", examTimeText)
        put("warnAtMillis", warnAtMillis)
        put("enforceAtMillis", enforceAtMillis)
        put("examStartMillis", examStartMillis)
        put("examEndMillis", examEndMillis)
        put("dismissed", dismissed)
    }

    companion object {
        fun fromJson(obj: JSONObject): ExamGuardRecord = ExamGuardRecord(
            guardId = obj.getInt("guardId"),
            scheduleId = obj.optString("scheduleId", ""),
            week = obj.optInt("week", 0),
            subjectName = obj.optString("subjectName", "Exam"),
            courseCode = obj.optString("courseCode", ""),
            room = obj.optString("room", ""),
            examTimeText = obj.optString("examTimeText", ""),
            warnAtMillis = obj.getLong("warnAtMillis"),
            enforceAtMillis = obj.getLong("enforceAtMillis"),
            examStartMillis = obj.getLong("examStartMillis"),
            examEndMillis = obj.getLong("examEndMillis"),
            dismissed = obj.optBoolean("dismissed", false)
        )
    }
}

data class DndRestoreState(
    val dndActive: Boolean = false,
    val previousInterruptionFilter: Int = 0,
    val restoreAtMillis: Long = 0L
)

object ExamGuardStore {
    private const val PREFS_NAME = "student_schedule_exam_guards_prefs"
    private const val KEY_GUARDS = "scheduled_exam_guards_json"
    private const val KEY_DND_ACTIVE = "dnd_active"
    private const val KEY_DND_PREV_FILTER = "dnd_prev_interruption_filter"
    private const val KEY_DND_RESTORE_AT = "dnd_restore_at_millis"

    @Synchronized
    fun save(context: Context, record: ExamGuardRecord) {
        val all = getAllMutable(context).filter { it.guardId != record.guardId }.toMutableList()
        all.add(record)
        persist(context, all)
    }

    @Synchronized
    fun get(context: Context, guardId: Int): ExamGuardRecord? {
        return getAllMutable(context).firstOrNull { it.guardId == guardId }
    }

    @Synchronized
    fun getAll(context: Context): List<ExamGuardRecord> {
        return getAllMutable(context)
    }

    @Synchronized
    fun markDismissed(context: Context, guardId: Int) {
        val updated = getAllMutable(context).map { record ->
            if (record.guardId == guardId) {
                record.copy(dismissed = true)
            } else {
                record
            }
        }
        persist(context, updated)
    }

    @Synchronized
    fun remove(context: Context, guardId: Int) {
        val filtered = getAllMutable(context).filter { it.guardId != guardId }
        persist(context, filtered)
    }

    @Synchronized
    fun removeExpired(context: Context, nowMillis: Long) {
        val remaining = getAllMutable(context).filter { it.examEndMillis > nowMillis }
        persist(context, remaining)
    }

    @Synchronized
    fun clearAll(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().remove(KEY_GUARDS).commit()
    }

    @Synchronized
    fun replaceAll(context: Context, records: List<ExamGuardRecord>) {
        persist(context, records)
    }

    @Synchronized
    fun getDndState(context: Context): DndRestoreState {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return DndRestoreState(
            dndActive = prefs.getBoolean(KEY_DND_ACTIVE, false),
            previousInterruptionFilter = prefs.getInt(KEY_DND_PREV_FILTER, 0),
            restoreAtMillis = prefs.getLong(KEY_DND_RESTORE_AT, 0L)
        )
    }

    @Synchronized
    fun recordDndActivated(
        context: Context,
        currentInterruptionFilter: Int,
        examEndMillis: Long
    ): DndRestoreState {
        val existing = getDndState(context)
        val nextPrevFilter = if (existing.dndActive) {
            existing.previousInterruptionFilter
        } else {
            currentInterruptionFilter
        }
        val nextRestoreAt = if (existing.dndActive) {
            maxOf(existing.restoreAtMillis, examEndMillis)
        } else {
            examEndMillis
        }

        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit()
            .putBoolean(KEY_DND_ACTIVE, true)
            .putInt(KEY_DND_PREV_FILTER, nextPrevFilter)
            .putLong(KEY_DND_RESTORE_AT, nextRestoreAt)
            .commit()

        return DndRestoreState(
            dndActive = true,
            previousInterruptionFilter = nextPrevFilter,
            restoreAtMillis = nextRestoreAt
        )
    }

    @Synchronized
    fun clearDndState(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit()
            .remove(KEY_DND_ACTIVE)
            .remove(KEY_DND_PREV_FILTER)
            .remove(KEY_DND_RESTORE_AT)
            .commit()
    }

    private fun getAllMutable(context: Context): MutableList<ExamGuardRecord> {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_GUARDS, null) ?: return mutableListOf()
        val result = mutableListOf<ExamGuardRecord>()
        try {
            val arr = JSONArray(raw)
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                result.add(ExamGuardRecord.fromJson(obj))
            }
        } catch (_: Exception) {
            return mutableListOf()
        }
        return result
    }

    private fun persist(context: Context, records: List<ExamGuardRecord>) {
        val arr = JSONArray()
        records.forEach { arr.put(it.toJson()) }
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putString(KEY_GUARDS, arr.toString()).commit()
    }
}
