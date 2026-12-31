package com.hoshieapp

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import android.util.SizeF
import kotlin.math.ceil
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

internal const val HOME_ACTION = "com.hoshieapp.WIDGET_HOME"
internal const val STATS_ACTION = "com.hoshieapp.WIDGET_STATS"
internal const val ADD_ACTION = "com.hoshieapp.WIDGET_ADD"
internal const val ACTIVE_ACTION = "com.hoshieapp.WIDGET_ACTIVE"
internal const val UNPAID_ACTION = "com.hoshieapp.WIDGET_UNPAID"
internal const val ORDER_ACTION = "com.hoshieapp.WIDGET_ORDER"

internal class AgendaSizing(fontScale: Float) {
    private val header = 46
    private val compactRow = maxOf(24, ceil(18 * fontScale).toInt() + 6)
    private val regularRow = maxOf(32, compactRow)

    // Fit three rows in a 120dp card, but give taller cards more breathing room.
    fun heightFor(rows: Int) = header + rows * (if (rows <= 3) compactRow else regularRow)

    fun limit(heightDp: Int): Int {
        val available = (heightDp - header).coerceAtLeast(0)
        return maxOf((available / compactRow).coerceIn(1, 3), available / regularRow)
    }

    // Keep every common phone size even if the launcher reports a much smaller
    // maximum. Reserve four of Android's 16 variants for taller layouts.
    fun variants(items: Int, reportedHeight: Int): List<Int> {
        val last = minOf(items, maxOf(12, limit(reportedHeight)))
        if (last <= 16) return (1..last).toList()
        return (1..12).toList() + (1..4).map { 12 + it * (last - 12) / 4 }
    }
}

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

    private fun snapshot(context: Context): JSONObject {
        val raw = prefs(context).getString("snapshot", null)
        return runCatching { JSONObject(raw ?: "{}") }.getOrDefault(JSONObject())
    }

    private fun localized(context: Context, data: JSONObject): Context {
        val locale = data.optString("locale")
        if (locale.isEmpty()) return context
        return context.createConfigurationContext(
            Configuration(context.resources.configuration).apply {
                setLocale(Locale.forLanguageTag(locale))
            }
        )
    }

    private fun today() = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())

    fun update(context: Context, manager: AppWidgetManager, ids: IntArray, stats: Boolean) {
        val data = snapshot(context)
        val labels = localized(context, data)
        val today = today()
        fun newCard(): RemoteViews {
            val layout = if (stats) R.layout.widget_stats else R.layout.widget_agenda
            val views = RemoteViews(context.packageName, layout)
            views.setTextViewText(R.id.widget_title, labels.getString(
                if (stats) R.string.widget_stats_title else R.string.widget_agenda
            ))
            views.setOnClickPendingIntent(R.id.widget_card, tap(context, HOME_ACTION))
            views.setContentDescription(R.id.widget_add, labels.getString(R.string.widget_add))
            views.setOnClickPendingIntent(R.id.widget_add, tap(context, ADD_ACTION))
            return views
        }
        val rows = data.optJSONArray("agenda")
        val agenda = if (stats) emptyList() else (0 until (rows?.length() ?: 0)).mapNotNull { i ->
            val item = rows?.optJSONObject(i) ?: return@mapNotNull null
            val day = item.optString("date")
            item.takeIf { day.length == 10 && (!it.optBoolean("start") || day >= today) }
        }
        val orderTaps = mutableMapOf<Pair<Long, String>, PendingIntent>()
        fun agendaCard(limit: Int): RemoteViews {
            val card = newCard()
            card.removeAllViews(R.id.widget_body)
            for (item in agenda.take(limit)) {
                val day = item.optString("date")
                val start = item.optBoolean("start")
                val badge = when {
                    start -> R.id.event_start
                    day < today -> R.id.event_overdue
                    else -> R.id.event_due
                }
                val row = RemoteViews(labels.packageName, R.layout.widget_agenda_item)
                row.setTextViewText(R.id.event_date, if (day == today)
                    labels.getString(R.string.widget_today) else day.substring(5).replace('-', '/'))
                for (view in listOf(R.id.event_start, R.id.event_due, R.id.event_overdue)) {
                    row.setViewVisibility(view, if (view == badge) View.VISIBLE else View.GONE)
                }
                row.setTextViewText(badge, labels.getString(
                    if (start) R.string.widget_start else R.string.widget_due))
                val title = item.optString("title")
                val artist = item.optString("artist").trim()
                val label = listOf(title, artist).filter { it.isNotBlank() }.joinToString(" · ")
                row.setTextViewText(R.id.event_title, label)
                val orderId = item.optLong("orderId")
                if (orderId > 0) {
                    val intent = orderTaps.getOrPut(orderId to day) {
                        tap(context, ORDER_ACTION, orderId, day)
                    }
                    row.setOnClickPendingIntent(R.id.event_row, intent)
                }
                card.addView(R.id.widget_body, row)
            }
            card.setViewVisibility(R.id.widget_empty, if (agenda.isEmpty()) View.VISIBLE else View.GONE)
            card.setViewVisibility(R.id.widget_body, if (agenda.isEmpty()) View.GONE else View.VISIBLE)
            card.setTextViewText(R.id.widget_empty, labels.getString(R.string.widget_none))
            return card
        }
        for (id in ids) {
            val views = if (!data.has("agenda")) {
                val views = newCard()
                views.setViewVisibility(R.id.widget_body, View.GONE)
                views.setViewVisibility(R.id.widget_empty, View.VISIBLE)
                views.setTextViewText(R.id.widget_empty, labels.getString(R.string.widget_open))
                views
            } else if (stats) {
                val views = newCard()
                val options = manager.getAppWidgetOptions(id)
                val landscape = context.resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
                val height = options.getInt(if (landscape) AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT
                    else AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 148)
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
                views
            } else if (agenda.size <= 1) {
                agendaCard(agenda.size)
            } else {
                val options = manager.getAppWidgetOptions(id)
                val sizing = AgendaSizing(context.resources.configuration.fontScale)
                val portrait = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
                    .takeIf { it > 0 } ?: 148
                val landscape = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
                    .takeIf { it > 0 } ?: portrait
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    RemoteViews(sizing.variants(agenda.size, maxOf(portrait, landscape)).associate { count ->
                        SizeF(1f, sizing.heightFor(count).toFloat()) to agendaCard(count)
                    })
                } else {
                    val tall = minOf(agenda.size, sizing.limit(portrait))
                    val wide = minOf(agenda.size, sizing.limit(landscape))
                    if (tall == wide) agendaCard(tall)
                    else RemoteViews(agendaCard(wide), agendaCard(tall))
                }
            }
            manager.updateAppWidget(id, views)
        }
    }
}
