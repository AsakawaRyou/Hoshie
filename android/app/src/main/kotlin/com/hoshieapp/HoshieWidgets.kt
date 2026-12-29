package com.hoshieapp

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

internal const val HOME_ACTION = "com.hoshieapp.WIDGET_HOME"
internal const val STATS_ACTION = "com.hoshieapp.WIDGET_STATS"
internal const val ADD_ACTION = "com.hoshieapp.WIDGET_ADD"
internal const val ACTIVE_ACTION = "com.hoshieapp.WIDGET_ACTIVE"
internal const val UNPAID_ACTION = "com.hoshieapp.WIDGET_UNPAID"

class AgendaWidget : HoshieWidget()
class StatsWidget : HoshieWidget()

abstract class HoshieWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        HoshieWidgets.update(context, manager, ids, this is StatsWidget)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context, manager: AppWidgetManager, id: Int, options: Bundle
    ) {
        onUpdate(context, manager, intArrayOf(id))
    }
}

internal object HoshieWidgets {
    private fun prefs(context: Context) =
        context.getSharedPreferences("hoshie_widgets", Context.MODE_PRIVATE)

    fun save(context: Context, snapshot: String) {
        val store = prefs(context)
        if (store.getString("snapshot", null) == snapshot) return
        store.edit().putString("snapshot", snapshot).apply()
        refresh(context)
    }

    fun refresh(context: Context) {
        // A launcher failure must not interrupt notification scheduling.
        try {
            val manager = AppWidgetManager.getInstance(context)
            for (provider in listOf(AgendaWidget::class.java, StatsWidget::class.java)) {
                val ids = manager.getAppWidgetIds(ComponentName(context, provider))
                if (ids.isNotEmpty()) update(context, manager, ids, provider == StatsWidget::class.java)
            }
        } catch (e: RuntimeException) {
            android.util.Log.w("Hoshie", "Widget refresh failed", e)
        }
    }

    private fun tap(context: Context, action: String, orderId: Long = 0, day: String? = null): PendingIntent {
        val target = Intent(context, MainActivity::class.java)
            .setAction(action)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        if (day != null) {
            // PendingIntent identity ignores extras. Keep different orders and dates distinct.
            target.action = "$action.$orderId.$day"
            target.putExtra("orderId", orderId).putExtra("reminderDay", day)
        }
        return PendingIntent.getActivity(context, 0, target,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    fun update(context: Context, manager: AppWidgetManager, ids: IntArray, stats: Boolean) {
        val raw = prefs(context).getString("snapshot", null)
        val data = runCatching { JSONObject(raw ?: "{}") }.getOrDefault(JSONObject())
        val locale = data.optString("locale")
        val labels = if (locale.isEmpty()) context else context.createConfigurationContext(
            Configuration(context.resources.configuration).apply {
                setLocale(Locale.forLanguageTag(locale))
            }
        )
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        for (id in ids) {
            val layout = if (stats) R.layout.widget_stats else R.layout.widget_agenda
            val views = RemoteViews(context.packageName, layout)
            views.setTextViewText(R.id.widget_title, labels.getString(
                if (stats) R.string.widget_stats_title else R.string.widget_agenda
            ))
            views.setOnClickPendingIntent(R.id.widget_card, tap(context, HOME_ACTION))
            views.setContentDescription(R.id.widget_add, labels.getString(R.string.widget_add))
            views.setOnClickPendingIntent(R.id.widget_add, tap(context, ADD_ACTION))
            val options = manager.getAppWidgetOptions(id)
            val landscape = context.resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
            val height = options.getInt(if (landscape) AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT
                else AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 148)
            if (!data.has("agenda")) {
                views.setViewVisibility(R.id.widget_body, View.GONE)
                views.setViewVisibility(R.id.widget_empty, View.VISIBLE)
                views.setTextViewText(R.id.widget_empty, labels.getString(R.string.widget_open))
            } else if (stats) {
                views.setViewVisibility(R.id.widget_body, View.VISIBLE)
                views.setViewVisibility(R.id.widget_empty, View.GONE)
                views.setTextViewText(R.id.active_label, labels.getString(R.string.widget_active))
                views.setTextViewText(R.id.unpaid_label, labels.getString(R.string.widget_unpaid))
                views.setTextViewText(R.id.active_count, data.optInt("active").toString())
                views.setTextViewText(R.id.unpaid_count, data.optInt("unpaid").toString())
                views.setOnClickPendingIntent(R.id.active_panel, tap(context, ACTIVE_ACTION))
                views.setOnClickPendingIntent(R.id.unpaid_panel, tap(context, UNPAID_ACTION))
                val amounts = data.optJSONObject("paidByMonth")?.optJSONArray(today.take(7))
                val size = amounts?.length() ?: 0
                val limit = if (height >= 150) 2 else 1
                val showSecond = limit == 2 && size > 1
                // Leave room for a second currency on taller widgets.
                val contentHeight = if (showSecond) 148 else 128
                val gapDp = 2 + ((height - contentHeight) / 2 + 4).coerceIn(0, 16)
                val gapPx = (gapDp * context.resources.displayMetrics.density + 0.5f).toInt()
                views.setViewPadding(R.id.amount_panel, 0, gapPx, 0, 0)
                val label = labels.getString(R.string.widget_paid)
                views.setTextViewText(R.id.paid_label, if (size > limit) "$label …" else label)
                views.setTextViewText(R.id.paid_amount, amounts?.optString(0) ?: "—")
                views.setTextViewText(R.id.second_amount, amounts?.optString(1))
                views.setViewVisibility(R.id.second_amount, if (showSecond) View.VISIBLE else View.GONE)
                views.setOnClickPendingIntent(R.id.amount_panel, tap(context, STATS_ACTION))
            } else {
                val rows = data.optJSONArray("agenda")
                val limit = ((height - 50) / 33).coerceIn(1, 5)
                var count = 0
                views.removeAllViews(R.id.widget_body)
                for (i in 0 until (rows?.length() ?: 0)) {
                    val item = rows?.optJSONObject(i) ?: continue
                    val day = item.optString("date")
                    val start = item.optBoolean("start")
                    if (day.length != 10 || (start && day < today)) continue
                    // Reevaluate at each launcher refresh, including after midnight.
                    val badge = when {
                        start -> R.id.event_start
                        day < today -> R.id.event_overdue
                        else -> R.id.event_due
                    }
                    val row = RemoteViews(context.packageName, R.layout.widget_agenda_item)
                    row.setTextViewText(R.id.event_date, if (day == today)
                        labels.getString(R.string.widget_today) else day.substring(5).replace('-', '/'))
                    for (view in listOf(R.id.event_start, R.id.event_due, R.id.event_overdue)) {
                        row.setViewVisibility(view, if (view == badge) View.VISIBLE else View.GONE)
                    }
                    row.setTextViewText(badge, labels.getString(
                        if (start) R.string.widget_start else R.string.widget_due))
                    row.setTextViewText(R.id.event_title, item.optString("title"))
                    val orderId = item.optLong("orderId")
                    if (orderId > 0) {
                        row.setOnClickPendingIntent(R.id.event_row,
                            tap(context, "com.hoshieapp.WIDGET_ORDER", orderId, day))
                    }
                    views.addView(R.id.widget_body, row)
                    if (++count >= limit) break
                }
                views.setViewVisibility(R.id.widget_empty, if (count == 0) View.VISIBLE else View.GONE)
                views.setViewVisibility(R.id.widget_body, if (count == 0) View.GONE else View.VISIBLE)
                views.setTextViewText(R.id.widget_empty, labels.getString(R.string.widget_none))
            }
            manager.updateAppWidget(id, views)
        }
    }
}
