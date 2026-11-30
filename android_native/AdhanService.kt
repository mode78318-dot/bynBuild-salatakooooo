package com.sobh.tasbeeh

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * يشغّل الأذان بمشغّل صوت خاص على قناة المنبّه، فأزرار رفع/خفض الصوت
 * تغيّر مستوى الصوت فقط ولا توقف الأذان. يتوقف عند انتهائه أو بزر ✕.
 */
class AdhanService : Service() {
    private var player: MediaPlayer? = null

    companion object {
        const val ACTION_STOP = "com.sobh.tasbeeh.STOP_ADHAN"
        private const val CHANNEL = "adhan_player"
        private const val NOTIF_ID = 4242
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopAll()
            return START_NOT_STICKY
        }
        val sound = intent?.getStringExtra("sound") ?: "adhan_normal"
        val title = intent?.getStringExtra("title") ?: "الأذان"
        val body = intent?.getStringExtra("body") ?: ""

        showForeground(title, body)
        play(sound)
        return START_NOT_STICKY
    }

    private fun flags(): Int {
        var f = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= 23) f = f or PendingIntent.FLAG_IMMUTABLE
        return f
    }

    @Suppress("DEPRECATION")
    private fun showForeground(title: String, body: String) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val b: Notification.Builder
        if (Build.VERSION.SDK_INT >= 26) {
            val ch = NotificationChannel(CHANNEL, "الأذان", NotificationManager.IMPORTANCE_DEFAULT)
            ch.setSound(null, null)
            ch.enableVibration(false)
            nm.createNotificationChannel(ch)
            b = Notification.Builder(this, CHANNEL)
        } else {
            b = Notification.Builder(this)
        }
        val stopPi = PendingIntent.getService(
            this, 1,
            Intent(this, AdhanService::class.java).setAction(ACTION_STOP), flags()
        )
        val open = packageManager.getLaunchIntentForPackage(packageName)
        val openPi = PendingIntent.getActivity(this, 2, open, flags())
        b.setSmallIcon(applicationInfo.icon)
            .setContentTitle(title)
            .setContentText(body)
            .setOngoing(true)
            .setContentIntent(openPi)
            .addAction(android.R.drawable.ic_menu_close_clear_cancel, "✕ إيقاف الأذان", stopPi)
        val n = b.build()
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(NOTIF_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        } else {
            startForeground(NOTIF_ID, n)
        }
    }

    private fun play(sound: String) {
        releasePlayer()
        try {
            val resId = resources.getIdentifier(sound, "raw", packageName)
            if (resId == 0) {
                stopAll()
                return
            }
            val mp = MediaPlayer()
            mp.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build()
            )
            val afd = resources.openRawResourceFd(resId)
            mp.setDataSource(afd.fileDescriptor, afd.startOffset, afd.length)
            afd.close()
            mp.setWakeMode(applicationContext, PowerManager.PARTIAL_WAKE_LOCK)
            mp.setOnCompletionListener { stopAll() }
            mp.setOnErrorListener { _, _, _ -> stopAll(); true }
            mp.prepare()
            mp.start()
            player = mp
        } catch (e: Exception) {
            stopAll()
        }
    }

    private fun releasePlayer() {
        try {
            player?.stop()
        } catch (_: Exception) {
        }
        try {
            player?.release()
        } catch (_: Exception) {
        }
        player = null
    }

    @Suppress("DEPRECATION")
    private fun stopAll() {
        releasePlayer()
        stopForeground(true)
        stopSelf()
    }

    override fun onDestroy() {
        releasePlayer()
        super.onDestroy()
    }
}
