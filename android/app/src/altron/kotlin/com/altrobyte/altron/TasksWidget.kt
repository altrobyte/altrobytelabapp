package com.altrobyte.altron

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import com.example.altrobytelab.R
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter

/** Home-screen widget with the open tasks (founder, 10 Dec 2026: "screen pe tasks dekh saku"). It signs in with the key
 *  Altron keeps on the phone (prefs "altron"), reads /founder/tasks and shows the first six. Android refreshes it every
 *  30 minutes; a tap on the title refreshes now, a tap on the list opens the app. */
class TasksWidget : AppWidgetProvider() {
    companion object {
        const val REFRESH = "com.altrobyte.altron.TASKS_REFRESH"
        private val IST = ZoneId.of("Asia/Kolkata")
        private val FMT = DateTimeFormatter.ofPattern("d MMM, h:mm a")

        /** Asks Android to update the widgets: a broadcast, so onUpdate runs inside a real receive. */
        fun refreshAll(ctx: Context) {
            val ids = AppWidgetManager.getInstance(ctx).getAppWidgetIds(ComponentName(ctx, TasksWidget::class.java))
            if (ids.isEmpty()) return
            ctx.sendBroadcast(Intent(ctx, TasksWidget::class.java).setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
                .putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids))
        }
    }

    override fun onReceive(ctx: Context, intent: Intent) {
        super.onReceive(ctx, intent)
        if (intent.action == REFRESH) {
            val m = AppWidgetManager.getInstance(ctx)
            onUpdate(ctx, m, m.getAppWidgetIds(ComponentName(ctx, TasksWidget::class.java)))
        }
    }

    override fun onUpdate(ctx: Context, m: AppWidgetManager, ids: IntArray) {
        if (ids.isEmpty()) return
        val pending: PendingResult? = try { goAsync() } catch (_: Exception) { null }
        Thread {
            try {
                val text = try { load(ctx) } catch (e: Exception) { "Could not load tasks. Tap the title to try again." }
                for (id in ids) m.updateAppWidget(id, views(ctx, text))
            } catch (_: Exception) {
            } finally {
                pending?.finish()
            }
        }.start()
    }

    private fun views(ctx: Context, text: String): RemoteViews {
        val v = RemoteViews(ctx.packageName, R.layout.tasks_widget)
        v.setTextViewText(R.id.tasks_list, text)
        val open = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)
        if (open != null) v.setOnClickPendingIntent(R.id.tasks_list,
            PendingIntent.getActivity(ctx, 0, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
        val again = Intent(ctx, TasksWidget::class.java).setAction(REFRESH)
        v.setOnClickPendingIntent(R.id.tasks_title,
            PendingIntent.getBroadcast(ctx, 1, again, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
        return v
    }

    private fun load(ctx: Context): String {
        val p = ctx.getSharedPreferences("altron", Context.MODE_PRIVATE)
        val key = p.getString("key", "") ?: ""
        val api = p.getString("api", "") ?: ""
        if (key.isEmpty() || api.isEmpty()) return "Open the app and turn on Altron once to see your tasks here."
        val login = URL("$api/founder/key-login").openConnection() as HttpURLConnection
        login.requestMethod = "POST"; login.setRequestProperty("X-Founder-Key", key)
        login.connectTimeout = 15000; login.readTimeout = 15000
        if (login.responseCode != 200) return "Sign in again in the app to see your tasks."
        val token = JSONObject(login.inputStream.bufferedReader().readText()).optString("token")
        val c = URL("$api/founder/tasks?status=open").openConnection() as HttpURLConnection
        c.setRequestProperty("Authorization", "Bearer $token")
        c.connectTimeout = 15000; c.readTimeout = 15000
        if (c.responseCode != 200) return "Could not load tasks. Tap the title to try again."
        val tasks = JSONObject(c.inputStream.bufferedReader().readText()).optJSONArray("tasks")
        if (tasks == null || tasks.length() == 0) return "Nothing pending. Enjoy! 🎉"
        val lines = mutableListOf<String>()
        for (i in 0 until minOf(6, tasks.length())) {
            val t = tasks.getJSONObject(i)
            val due = t.optString("due_at", "").let { d ->
                if (d.isEmpty() || d == "null") "" else try {
                    " · " + OffsetDateTime.parse(d).atZoneSameInstant(IST).format(FMT)
                } catch (e: Exception) { "" }
            }
            lines.add("• " + t.optString("title") + due)
        }
        if (tasks.length() > 6) lines.add("+ ${tasks.length() - 6} more")
        return lines.joinToString("\n")
    }
}
