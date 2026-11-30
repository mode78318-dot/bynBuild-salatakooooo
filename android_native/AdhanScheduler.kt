package com.sobh.tasbeeh

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import java.util.Calendar

object AdhanScheduler {
    private const val PREFS = "adhan_alarms"

    private fun flags(): Int {
        var f = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= 23) f = f or PendingIntent.FLAG_IMMUTABLE
        return f
    }

    private fun alarmIntent(ctx: Context, id: Int): PendingIntent {
        val i = Intent(ctx, AdhanReceiver::class.java).putExtra("id", id)
        return PendingIntent.getBroadcast(ctx, 7000 + id, i, flags())
    }

    private fun nextTime(hour: Int, minute: Int): Long {
        val c = Calendar.getInstance()
        c.set(Calendar.HOUR_OF_DAY, hour)
        c.set(Calendar.MINUTE, minute)
        c.set(Calendar.SECOND, 0)
        c.set(Calendar.MILLISECOND, 0)
        if (c.timeInMillis <= System.currentTimeMillis() + 5000) {
            c.add(Calendar.DAY_OF_YEAR, 1)
        }
        return c.timeInMillis
    }

    private fun setAlarm(ctx: Context, id: Int, hour: Int, minute: Int) {
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val show = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)
        val showPi = PendingIntent.getActivity(ctx, 6999, show, flags())
        val info = AlarmManager.AlarmClockInfo(nextTime(hour, minute), showPi)
        am.setAlarmClock(info, alarmIntent(ctx, id))
    }

    fun schedule(
        ctx: Context, id: Int, hour: Int, minute: Int,
        sound: String, title: String, body: String
    ) {
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString("a$id", "$hour|$minute|$sound|$title|$body")
            .apply()
        setAlarm(ctx, id, hour, minute)
    }

    fun cancel(ctx: Context, id: Int) {
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .remove("a$id").apply()
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        am.cancel(alarmIntent(ctx, id))
    }

    /** يرجع (sound, title, body) ويعيد جدولة نفس الأذان لليوم التالي. */
    fun fire(ctx: Context, id: Int): Triple<String, String, String>? {
        val raw = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString("a$id", null) ?: return null
        val p = raw.split("|", limit = 5)
        if (p.size < 5) return null
        val h = p[0].toIntOrNull() ?: return null
        val m = p[1].toIntOrNull() ?: return null
        setAlarm(ctx, id, h, m)
        return Triple(p[2], p[3], p[4])
    }

    fun rescheduleAll(ctx: Context) {
        val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        for ((key, value) in prefs.all) {
            if (!key.startsWith("a")) continue
            val id = key.substring(1).toIntOrNull() ?: continue
            val p = (value as? String)?.split("|", limit = 5) ?: continue
            if (p.size < 5) continue
            val h = p[0].toIntOrNull() ?: continue
            val m = p[1].toIntOrNull() ?: continue
            setAlarm(ctx, id, h, m)
        }
    }
}
