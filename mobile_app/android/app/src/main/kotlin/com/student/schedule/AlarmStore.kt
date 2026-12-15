package com.student.schedule

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

data class AlarmRecord(
    val alarmId: Int,
    val scheduleId: String,
    val week: Int,
    val subjectName: String,
    val courseCode: String,
    val room: String,
    val classTimeText: String,
    val tier1AtMillis: Long,
    val tier2AtMillis: Long,
    val classStartMillis: Long,
    val escalationDelayMinutes: Int = 10,
    val tier1Fired: Boolean = false,
    val acknowledged: Boolean = false
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("alarmId", alarmId)
        put("scheduleId", scheduleId)
        put("week", week)
        put("subjectName", subjectName)
        put("courseCode", courseCode)
        put("room", room)
        put("classTimeText", classTimeText)
        put("tier1AtMillis", tier1AtMillis)
        put("tier2AtMillis", tier2AtMillis)
        put("classStartMillis", classStartMillis)
        put("escalationDelayMinutes", escalationDelayMinutes)
        put("tier1Fired", tier1Fired)
        put("acknowledged", acknowledged)
    }

    companion object {
        fun fromJson(obj: JSONObject): AlarmRecord = AlarmRecord(
            alarmId = obj.getInt("alarmId"),
            scheduleId = obj.optString("scheduleId", ""),
            week = obj.optInt("week", 0),
            subjectName = obj.optString("subjectName", "Class"),
            courseCode = obj.optString("courseCode", ""),
            room = obj.optString("room", ""),
            classTimeText = obj.optString("classTimeText", ""),
            tier1AtMillis = obj.getLong("tier1AtMillis"),
            tier2AtMillis = obj.optLong("tier2AtMillis"),
            classStartMillis = obj.optLong("classStartMillis"),
            escalationDelayMinutes = obj.optInt("escalationDelayMinutes", 10),
            tier1Fired = obj.optBoolean("tier1Fired", false),
            acknowledged = obj.optBoolean("acknowledged", false)
        )
    }
}

object AlarmStore {
    private const val PREFS_NAME = "student_schedule_alarms_prefs"
    private const val KEY_ALARMS = "scheduled_alarms_json"

    @Synchronized
    fun save(context: Context, record: AlarmRecord) {
        val all = getAllMutable(context).filter { it.alarmId != record.alarmId }.toMutableList()
        all.add(record)
        persist(context, all)
    }

    @Synchronized
    fun get(context: Context, alarmId: Int): AlarmRecord? {
        return getAllMutable(context).firstOrNull { it.alarmId == alarmId }
    }

    @Synchronized
    fun getAll(context: Context): List<AlarmRecord> {
        return getAllMutable(context)
    }

    @Synchronized
    fun markTier1Fired(context: Context, alarmId: Int, tier2AtMillis: Long) {
        val updated = getAllMutable(context).map { record ->
            if (record.alarmId == alarmId) {
                record.copy(tier1Fired = true, tier2AtMillis = tier2AtMillis)
            } else {
                record
            }
        }
        persist(context, updated)
    }

    @Synchronized
    fun markAcknowledged(context: Context, alarmId: Int) {
        val updated = getAllMutable(context).map { record ->
            if (record.alarmId == alarmId) {
                record.copy(acknowledged = true)
            } else {
                record
            }
        }
        persist(context, updated)
    }

    @Synchronized
    fun updateTier2Time(context: Context, alarmId: Int, tier2AtMillis: Long) {
        val updated = getAllMutable(context).map { record ->
            if (record.alarmId == alarmId) {
                record.copy(tier2AtMillis = tier2AtMillis, acknowledged = false)
            } else {
                record
            }
        }
        persist(context, updated)
    }

    @Synchronized
    fun remove(context: Context, alarmId: Int) {
        val filtered = getAllMutable(context).filter { it.alarmId != alarmId }
        persist(context, filtered)
    }

    @Synchronized
    fun clearAll(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().remove(KEY_ALARMS).apply()
    }

    @Synchronized
    fun replaceAll(context: Context, records: List<AlarmRecord>) {
        persist(context, records)
    }

    private fun getAllMutable(context: Context): MutableList<AlarmRecord> {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_ALARMS, null) ?: return mutableListOf()
        val result = mutableListOf<AlarmRecord>()
        try {
            val arr = JSONArray(raw)
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                result.add(AlarmRecord.fromJson(obj))
            }
        } catch (_: Exception) {
            return mutableListOf()
        }
        return result
    }

    private fun persist(context: Context, records: List<AlarmRecord>) {
        val arr = JSONArray()
        records.forEach { arr.put(it.toJson()) }
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putString(KEY_ALARMS, arr.toString()).apply()
    }
}
