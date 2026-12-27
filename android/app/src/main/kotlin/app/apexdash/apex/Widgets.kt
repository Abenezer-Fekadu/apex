package app.apexdash.apex

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.text.format.DateUtils
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONArray
import org.json.JSONObject

/** Rows written by lib/core/watcher.dart: name, state, at, message, project and deployment ids. */
private fun rows(prefs: SharedPreferences): List<JSONObject> = try {
    val a = JSONArray(prefs.getString("rows", "[]"))
    List(a.length()) { a.getJSONObject(it) }
} catch (_: Exception) {
    emptyList()
}

private fun dot(state: String) = when (state) {
    "READY" -> R.drawable.dot_ready
    "ERROR", "BLOCKED" -> R.drawable.dot_error
    "BUILDING", "INITIALIZING", "QUEUED" -> R.drawable.dot_busy
    else -> R.drawable.dot_idle
}

private fun ago(at: Long) =
    if (at == 0L) "" else DateUtils.getRelativeTimeSpanString(at, System.currentTimeMillis(), DateUtils.MINUTE_IN_MILLIS, DateUtils.FORMAT_ABBREV_RELATIVE)

private fun open(context: Context, row: JSONObject?) = HomeWidgetLaunchIntent.getActivity(
    context,
    MainActivity::class.java,
    Uri.parse(if (row == null) "apex://home" else "apex://deployment/" + row.optString("id")),
)

class StatusWidget : HomeWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray, prefs: SharedPreferences) {
        val rows = rows(prefs)
        for (id in ids) {
            val height = manager.getAppWidgetOptions(id).getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 130)
            val views = RemoteViews(context.packageName, R.layout.widget_status)
            views.setTextViewText(R.id.title, prefs.getString("scope", null) ?: "Apex")
            views.setOnClickPendingIntent(R.id.root, open(context, null))
            views.removeAllViews(R.id.rows)
            for (row in rows.take(((height - 40) / 29).coerceIn(1, 8))) {
                val line = RemoteViews(context.packageName, R.layout.widget_row)
                line.setImageViewResource(R.id.dot, dot(row.optString("state")))
                line.setContentDescription(R.id.dot, row.optString("state").lowercase())
                line.setTextViewText(R.id.name, row.optString("name"))
                line.setTextViewText(R.id.`when`, ago(row.optLong("at")))
                views.addView(R.id.rows, line)
            }
            if (rows.isEmpty()) {
                val line = RemoteViews(context.packageName, R.layout.widget_row)
                line.setViewVisibility(R.id.dot, View.GONE)
                line.setTextViewText(R.id.name, "Open Apex to load your projects")
                views.addView(R.id.rows, line)
            }
            manager.updateAppWidget(id, views)
        }
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: android.os.Bundle) {
        onUpdate(context, manager, intArrayOf(id))
    }
}

class LatestWidget : HomeWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray, prefs: SharedPreferences) {
        val row = rows(prefs).maxByOrNull { it.optLong("at") }
        for (id in ids) {
            val views = RemoteViews(context.packageName, R.layout.widget_latest)
            views.setOnClickPendingIntent(R.id.root, open(context, row))
            if (row != null) {
                val state = row.optString("state")
                views.setImageViewResource(R.id.dot, dot(state))
                views.setTextViewText(R.id.state, state.lowercase().replaceFirstChar { it.uppercase() })
                views.setTextViewText(R.id.name, row.optString("name"))
                views.setTextViewText(R.id.message, row.optString("message"))
                views.setTextViewText(R.id.`when`, ago(row.optLong("at")))
            }
            manager.updateAppWidget(id, views)
        }
    }
}
