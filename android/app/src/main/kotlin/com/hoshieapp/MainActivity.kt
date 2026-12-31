package com.hoshieapp

import android.app.Activity
import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.zip.CRC32
import java.util.zip.ZipEntry
import java.util.zip.ZipFile
import java.util.zip.ZipOutputStream

// Hoshie documents bridge
class MainActivity : FlutterActivity() {
    private var bridge: MethodChannel? = null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.hasExtra("reminderDay") || widgetTarget(intent) != null) {
            bridge?.invokeMethod("reminderTap", null)
        }
    }

    private fun widgetTarget(intent: Intent) = when (intent.action) {
        HOME_ACTION -> "home"
        STATS_ACTION -> "stats"
        ADD_ACTION -> "add"
        ACTIVE_ACTION -> "active"
        UNPAID_ACTION -> "unpaid"
        else -> null
    }

    private fun takeReminder(): Map<String, Any>? {
        widgetTarget(intent)?.let { target ->
            intent.action = null
            return mapOf("widget" to target)
        }
        val day = intent.getStringExtra("reminderDay") ?: return null
        intent.removeExtra("reminderDay")
        val target = mutableMapOf<String, Any>(
            "day" to day, "orderId" to intent.getLongExtra("orderId", 0L)
        )
        if (intent.action?.startsWith("$ORDER_ACTION.") == true) {
            target["widget"] = "order"
        }
        return target
    }
    private var reportTables: List<*>? = null
    private var reportFormat = ""
    private var pending: MethodChannel.Result? = null
    private var work: File? = null
    private var media: File? = null
    private var names = listOf<String>()
    private val imageName = Regex("""(art|avatar|profile)_[0-9]+\.img""")

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hoshie/documents")
            .also { bridge = it }
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "takeReminder" -> result.success(takeReminder())
                        "widgets" -> {
                            HoshieWidgets.save(this, call.arguments as String)
                            result.success(null)
                        }
                        "events" -> {
                            HoshieReminders(this).events(call.argument<String>("events")!!, call.argument<String>("channel")!!)
                            result.success(null)
                        }
                        "reminders" -> result.success(HoshieReminders(this).configure(this, call.arguments as Map<*, *>))
                        "testNotice" -> {
                            HoshieReminders(this).post(call.argument<String>("text")!!, 47192)
                            result.success(null)
                        }
                        "sortKeys" -> {
                            val labels = call.argument<List<String>>("names") ?: emptyList()
                            Thread {
                                val keys = try {
                                    if (android.os.Build.VERSION.SDK_INT >= 29) {
                                        val latin = android.icu.text.Transliterator.getInstance("Han-Latin; Latin-ASCII; Lower")
                                        labels.map { latin.transliterate(it).replace(" ", "") }
                                    } else labels
                                } catch (_: Exception) { labels }
                                runOnUiThread { result.success(keys) }
                            }.start()
                        }
                        "link" -> {
                            val uri = Uri.parse(call.argument<String>("url")!!)
                            require(uri.scheme in setOf("https","http") && !uri.host.isNullOrBlank())
                            startActivity(Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE))
                            result.success(true)
                        }
                        "statisticsExport" -> {
                            if (pending != null) {
                                result.error("busy", null, null)
                            } else {
                                val format = requireNotNull(call.argument<String>("format"))
                                val mime = when (format) {
                                    "csv" -> "text/csv"
                                    "xlsx" -> "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
                                    "json" -> "application/json"
                                    else -> throw IllegalArgumentException("format")
                                }
                                val request = Intent(Intent.ACTION_CREATE_DOCUMENT)
                                    .addCategory(Intent.CATEGORY_OPENABLE)
                                    .setType(mime)
                                    .putExtra(Intent.EXTRA_TITLE, requireNotNull(call.argument<String>("name")))
                                reportTables = requireNotNull(call.argument<List<*>>("tables"))
                                reportFormat = format
                                pending = result
                                startActivityForResult(request, 47203)
                            }
                        }
                        "export", "import" -> {
                            if (pending != null) {
                                result.error("busy", null, null)
                            } else {
                                val dir = File(call.argument<String>("work")!!).canonicalFile
                                require(dir.parentFile == cacheDir.canonicalFile && dir.name.startsWith("hoshie_"))
                                val root = File(call.argument<String>("folder")!!).canonicalFile
                                require(root.path.startsWith(File(applicationInfo.dataDir).canonicalPath + "/"))
                                val export = call.method == "export"
                                val request = Intent(if (export) Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT)
                                request.addCategory(Intent.CATEGORY_OPENABLE)
                                request.type = if (export) "application/zip" else "*/*"
                                if (export) request.putExtra(Intent.EXTRA_TITLE, "Hoshie-${System.currentTimeMillis()}.zip")
                                work = dir
                                media = root
                                names = call.argument<List<String>>("names") ?: emptyList()
                                pending = result
                                startActivityForResult(request, if (export) 47201 else 47202)
                            }
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    if (pending === result) { pending = null; reportTables = null }
                    result.error("document", e.message, null)
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == 47203) {
            val reply = pending ?: return
            val tables = reportTables ?: return
            val format = reportFormat
            reportTables = null
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {
                pending = null
                reply.success(false)
                return
            }
            Thread {
                try {
                    requireNotNull(contentResolver.openOutputStream(uri, "wt")).use {
                        HoshieReport.write(it, format, tables)
                    }
                    runOnUiThread { pending = null; reply.success(true) }
                } catch (e: Exception) {
                    runOnUiThread { pending = null; reply.error("statistics", e.message, null) }
                }
            }.start()
            return
        }
        if (requestCode != 47201 && requestCode != 47202) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val reply = pending ?: return
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pending = null
            reply.success(false)
            return
        }
        val dir = work!!
        val root = media!!
        val files = names
        Thread {
            try {
                if (requestCode == 47201) {
                    val stream = requireNotNull(contentResolver.openOutputStream(uri, "wt"))
                    ZipOutputStream(stream.buffered()).use { zip ->
                        zip.setLevel(1)
                        fun put(name: String, source: File) {
                            zip.putNextEntry(ZipEntry(name))
                            source.inputStream().use { it.copyTo(zip) }
                            zip.closeEntry()
                        }
                        put("hoshie.json", File(dir,"hoshie.json"))
                        for (name in files) {
                            require(imageName.matches(name))
                            put(name,File(root,name))
                        }
                    }
                } else {
                    unpack(uri,dir)
                }
                runOnUiThread { pending = null; reply.success(true) }
            } catch (e: Exception) {
                runOnUiThread { pending = null; reply.error("document", e.message, null) }
            }
        }.start()
    }

    private fun unpack(uri: Uri, dir: File) {
        val inputZip = File(dir,"input.zip")
        val buffer = ByteArray(65536)
        val limit = 4L * 1024 * 1024 * 1024
        requireNotNull(contentResolver.openInputStream(uri)).use { input ->
            inputZip.outputStream().use { out ->
                var bytes = 0L
                while (true) {
                    val n = input.read(buffer)
                    if (n < 0) break
                    bytes += n
                    require(bytes <= limit + 67108864L)
                    out.write(buffer,0,n)
                }
            }
        }
        ZipFile(inputZip).use { zip ->
            require(zip.size() in 1..50001)
            val seen = HashSet<String>()
            var size = 0L
            val entries = zip.entries()
            while (entries.hasMoreElements()) {
                val entry = entries.nextElement()
                val name = entry.name
                require(name == "hoshie.json" || imageName.matches(name))
                require(seen.add(name))
                val max = if (name == "hoshie.json") 33554432L else limit
                require(entry.size in 1L..max && entry.size <= limit-size)
                var count = 0L
                val crc = CRC32()
                zip.getInputStream(entry).use { input ->
                    File(dir,name).outputStream().use { out ->
                        while (true) {
                            val n = input.read(buffer)
                            if (n < 0) break
                            count += n
                            require(count <= entry.size)
                            out.write(buffer,0,n)
                            crc.update(buffer,0,n)
                        }
                    }
                }
                require(count == entry.size && crc.value == entry.crc)
                size += count
            }
            require(seen.contains("hoshie.json"))
        }
        check(inputZip.delete())
    }
}

class HoshieAlarm : android.content.BroadcastReceiver() {
    override fun onReceive(context: android.content.Context, intent: Intent) {
        if (intent.action != null) HoshieWidgets.refresh(context)
        val reminders = HoshieReminders(context)
        reminders.schedule(deliver = intent.action != Intent.ACTION_TIMEZONE_CHANGED &&
            intent.action != Intent.ACTION_TIME_CHANGED)
    }
}

private class HoshieReminders(private val ctx: android.content.Context) {
    private val prefs = ctx.getSharedPreferences("hoshie_calendar", 0)
    private val nm = ctx.getSystemService(android.content.Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
    private val alarms = ctx.getSystemService(android.content.Context.ALARM_SERVICE) as android.app.AlarmManager
    private val channel = "hoshie_calendar"
    private val enabled get() = prefs.getBoolean("enabled", false)
    private val minutes get() = prefs.getInt("minutes", 540)
    private val supportedDays = 0..3650
    private fun readDays(key: String): List<Int> =
        prefs.getStringSet(key, null).orEmpty().mapNotNull { it.toIntOrNull() }
            .filter { it in supportedDays }.distinct().sorted()
    private val leads: List<Int> get() {
        val selected = readDays("leads")
        if (selected.isNotEmpty()) return selected
        val legacy = prefs.getInt("lead", 0)
        return listOf(if (legacy in supportedDays) legacy else 0)
    }

    private fun allowed(): Boolean {
        if (android.os.Build.VERSION.SDK_INT >= 33 &&
            ctx.checkSelfPermission("android.permission.POST_NOTIFICATIONS") != 0) return false
        if (android.os.Build.VERSION.SDK_INT >= 24 && !nm.areNotificationsEnabled()) return false
        if (android.os.Build.VERSION.SDK_INT >= 26 &&
            nm.getNotificationChannel(channel)?.importance == android.app.NotificationManager.IMPORTANCE_NONE) return false
        return true
    }

    private fun ensureChannel() {
        if (android.os.Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(android.app.NotificationChannel(channel,
                prefs.getString("label", "Hoshie") ?: "Hoshie", android.app.NotificationManager.IMPORTANCE_DEFAULT))
        }
    }

    fun events(json: String, label: String) {
        prefs.edit().putString("events", json).putString("label", label).apply()
        schedule(true)
    }

    fun configure(activity: Activity, args: Map<*, *>): Map<String, Any> {
        val edit = prefs.edit()
        for (key in listOf("enabled", "start", "due")) {
            (args[key] as? Boolean)?.let { edit.putBoolean(key, it) }
        }
        (args["minutes"] as? Int)?.let { require(it in 0..1439); edit.putInt("minutes", it) }
        (args["leads"] as? List<*>)?.let { raw ->
            require(raw.isNotEmpty() && raw.all { it is Int && it in supportedDays })
            edit.putStringSet("leads", raw.map { it.toString() }.toSet()).remove("lead")
        }
        (args["customLeads"] as? List<*>)?.let { raw ->
            require(raw.all { it is Int && it in supportedDays && it !in listOf(0, 1, 3, 7) })
            edit.putStringSet("customLeads", raw.map { it.toString() }.toSet())
        }
        if (!prefs.contains("startLeads") && !args.containsKey("startLeads")) {
            edit.putStringSet("startLeads", leads.map { it.toString() }.toSet())
            edit.putStringSet("startCustom", readDays("customLeads").map { it.toString() }.toSet())
        }
        for (key in listOf("startLeads","startCustom")) {
            (args[key] as? List<*>)?.let { raw ->
                require((key == "startCustom" || raw.isNotEmpty()) && raw.all { it is Int && it in supportedDays })
                edit.putStringSet(key, raw.map { it.toString() }.toSet())
            }
        }
        edit.apply()
        if (enabled) ensureChannel()
        if (args["enabled"] == true && android.os.Build.VERSION.SDK_INT >= 33 &&
            ctx.checkSelfPermission("android.permission.POST_NOTIFICATIONS") != 0) {
            activity.requestPermissions(arrayOf("android.permission.POST_NOTIFICATIONS"), 47190)
        }
        if (args["settings"] == true) {
            val intent = if (android.os.Build.VERSION.SDK_INT >= 26) {
                Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, ctx.packageName)
            } else Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + ctx.packageName))
            activity.startActivity(intent)
        }
        schedule(args.isEmpty())
        return mapOf("enabled" to enabled, "allowed" to allowed(), "leads" to leads, "customLeads" to readDays("customLeads"), "minutes" to minutes,
            "startLeads" to readDays("startLeads"), "startCustom" to readDays("startCustom"),
            "start" to prefs.getBoolean("start", true), "due" to prefs.getBoolean("due", true))
    }

    @Suppress("DEPRECATION")
    fun post(text: String, id: Int, day: String? = null, orderId: Long = 0L) {
        check(allowed())
        ensureChannel()
        val target = Intent(ctx, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        if (day != null) target.putExtra("reminderDay", day).putExtra("orderId", orderId)
        val tap = android.app.PendingIntent.getActivity(ctx, id, target,
            android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE)
        val builder = if (android.os.Build.VERSION.SDK_INT >= 26) android.app.Notification.Builder(ctx, channel)
            else android.app.Notification.Builder(ctx)
        nm.notify(if (day == null) null else "hoshie-reminder", id, builder.setSmallIcon(android.R.drawable.ic_popup_reminder)
            .setContentTitle("Hoshie").setContentText(text.lineSequence().first())
            .setStyle(android.app.Notification.BigTextStyle().bigText(text))
            .setContentIntent(tap).setAutoCancel(true).build())
    }

    // One local-time alarm for the next group, even if hundreds of orders exist.
    fun schedule(deliver: Boolean) {
        val alarm = android.app.PendingIntent.getBroadcast(ctx, 47191, Intent(ctx, HoshieAlarm::class.java),
            android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE)
        val previous = prefs.getLong("next", 0L)
        alarms.cancel(alarm)
        if (!enabled) {
            prefs.edit().remove("next").apply()
            nm.cancel(47191)
            if (android.os.Build.VERSION.SDK_INT >= 23) {
                nm.activeNotifications.filter { it.tag == "hoshie-reminder" }
                    .forEach { nm.cancel(it.tag, it.id) }
            }
            return
        }
        val rows = org.json.JSONArray(prefs.getString("events", "[]") ?: "[]")
        val now = System.currentTimeMillis()
        var next = Long.MAX_VALUE
        val due = mutableListOf<org.json.JSONObject>()
        val cal = java.util.Calendar.getInstance(java.util.Locale.US)
        val dueDays = leads
        val startDays = readDays("startLeads").ifEmpty { dueDays }
        for (i in 0 until rows.length()) {
            val row = rows.getJSONObject(i)
            val start = row.getBoolean("start")
            if (!row.optBoolean("artistEvent",false) && !prefs.getBoolean(if (start) "start" else "due", true)) continue
            val fixed = row.optString("fixed", "")
            val day = fixed.ifEmpty { row.getString("day") }
            val offsets = if (fixed.isNotEmpty()) listOf(0) else if (start) startDays else dueDays
            val time = row.optInt("minutes", -1).takeIf { it in 0..1439 } ?: minutes
            val hour = time / 60
            val minute = time % 60
            val year = day.substring(0,4).toInt()
            val month = day.substring(5,7).toInt()-1
            val date = day.substring(8).toInt()
            for (offset in offsets) {
                cal.clear()
                cal.set(year, month, date, hour, minute, 0)
                cal.add(java.util.Calendar.DAY_OF_MONTH, -offset)
                val at = cal.timeInMillis
                if (at > now) next = minOf(next, at)
                else if (deliver && at == previous && now-at < 86400000L) {
                    due.add(row)
                }
            }
        }
        if (next != Long.MAX_VALUE) {
            if (android.os.Build.VERSION.SDK_INT >= 23)
                alarms.setAndAllowWhileIdle(android.app.AlarmManager.RTC_WAKEUP, next, alarm)
            else alarms.set(android.app.AlarmManager.RTC_WAKEUP, next, alarm)
        }
        prefs.edit().putLong("next", if (next == Long.MAX_VALUE) 0L else next).apply()
        if (due.isNotEmpty() && allowed()) {
            for (row in due) {
                val day = row.getString("day")
                val artist = row.optBoolean("artistEvent", false)
                val key = listOf(artist, row.optLong("id"), row.getBoolean("start"), day).hashCode()
                try {
                    post((day + " · " + row.getString("text")).take(4000),
                        key, day, if (artist) 0L else row.optLong("id"))
                } catch (_: SecurityException) {}
            }
        }
    }
}
