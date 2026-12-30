package com.altrobyte.altron

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings

/** Starting Altron's listening from the one app's screen (10 Dec 2026: Caller and Altron are one app). Same steps as
 *  AltronActivity, without closing the screen afterwards. */
object AltronStarter {
    fun askOnce(a: Activity) {
        if (Build.VERSION.SDK_INT >= 33 &&
            a.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            a.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 51)
        }
        val pm = a.getSystemService(Activity.POWER_SERVICE) as PowerManager
        if (!pm.isIgnoringBatteryOptimizations(a.packageName)) {
            try { a.startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:${a.packageName}"))) }
            catch (_: Exception) {}
        }
    }

    fun go(a: Activity, key: String, api: String, talk: Boolean = true, wake: String? = null) {
        val i = Intent(a, WakeService::class.java).putExtra("key", key).putExtra("api", api)
        if (talk) i.action = WakeService.ACTION_TALK
        if (wake != null) i.putExtra("wake", wake)
        if (Build.VERSION.SDK_INT >= 26) a.startForegroundService(i) else a.startService(i)
        TasksWidget.refreshAll(a)
    }

    fun stop(a: Activity) {
        a.stopService(Intent(a, WakeService::class.java))
    }
}
