package com.sobh.tasbeeh

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

class AdhanReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getIntExtra("id", -1)
        if (id < 0) return
        val data = AdhanScheduler.fire(context, id) ?: return
        val svc = Intent(context, AdhanService::class.java)
            .putExtra("sound", data.first)
            .putExtra("title", data.second)
            .putExtra("body", data.third)
        if (Build.VERSION.SDK_INT >= 26) {
            context.startForegroundService(svc)
        } else {
            context.startService(svc)
        }
    }
}
