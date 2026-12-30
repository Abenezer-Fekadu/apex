package app.apexdash.apex

import android.annotation.SuppressLint
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.Network
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Keeps checking Vercel while the app is closed. Android postpones ordinary background jobs, often until the app is
 * opened again, so this runs as a foreground service and wakes itself with alarms. The checks are in watcher.dart.
 */
class WatchService : Service() {
    companion object {
        private const val TAG = "ApexWatch"
        private const val CHANNEL = "watch"
        private const val ID = 7301
        private const val WAKE = 7302
        const val WAKE_UP = "app.apexdash.apex.WAKE_UP"
        const val HIDDEN = "app.apexdash.apex.HIDDEN"

        /** The service while it runs. */
        private var live: WatchService? = null
        val running get() = live != null

        /** Set when the app asked for the end, so that closing down does not schedule a new start. */
        private var quit = false

        /** The same switches the app saves; read here so a restart works before the app was opened. */
        fun wanted(c: Context): Boolean {
            val p = c.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            return p.getBoolean("flutter.alerts", false) && p.getString("flutter.pace", null) != "saver"
        }

        fun start(c: Context): Boolean = try {
            quit = false
            // Android shows the notification again with every start, so a running service is only asked to check.
            val s = live
            if (s != null && wanted(c)) s.awake()
            else if (wanted(c)) ContextCompat.startForegroundService(c, Intent(c, WatchService::class.java))
            true
        } catch (e: Exception) {
            // Android does not always allow a start from the background. The next alarm tries again.
            Log.w(TAG, "start refused: ${e.javaClass.simpleName}")
            false
        }

        private fun wake(c: Context): PendingIntent {
            val i = Intent(c, WatchReceiver::class.java).setAction(WAKE_UP)
            return PendingIntent.getBroadcast(
                c, WAKE, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        @SuppressLint("ScheduleExactAlarm")
        fun wakeIn(c: Context, ms: Long) {
            val am = c.getSystemService(ALARM_SERVICE) as AlarmManager
            val at = SystemClock.elapsedRealtime() + ms
            val exact = Build.VERSION.SDK_INT < 31 || am.canScheduleExactAlarms()
            if (exact) am.setExactAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, at, wake(c))
            else am.setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, at, wake(c))
        }

        /** The user swiped the notification away, so it stays away while this service runs. */
        fun hidden() {
            live?.hidden = true
        }

        fun stop(c: Context) {
            quit = true
            (c.getSystemService(ALARM_SERVICE) as AlarmManager).cancel(wake(c))
            c.stopService(Intent(c, WatchService::class.java))
        }
    }

    private val main = Handler(Looper.getMainLooper())
    private val round = Runnable { check() }
    private var engine: FlutterEngine? = null
    private var channel: MethodChannel? = null
    private var lock: PowerManager.WakeLock? = null
    private var ready = false
    private var busySince = 0L
    private var offline = false
    private var hidden = false
    private var network: ConnectivityManager.NetworkCallback? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            val type = if (Build.VERSION.SDK_INT >= 34) ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE else 0
            ServiceCompat.startForeground(this, ID, note("Watching your deployments", null, 0), type)
        } catch (e: Exception) {
            Log.w(TAG, "not allowed to run now: ${e.javaClass.simpleName}")
            wakeIn(this, 15 * 60_000L)
            stopSelf()
            return START_NOT_STICKY
        }
        if (!wanted(this)) {
            stop(this)
            stopSelf()
            return START_NOT_STICKY
        }
        live = this
        hidden = false
        awake()
        return START_STICKY
    }

    private fun awake() {
        // Set before the check, so there is always a next one even if this one is cut short.
        wakeIn(this, 5 * 60_000L)
        hold(90_000L)
        if (engine == null) boot() else check()
    }

    private fun boot() {
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(applicationContext)
        loader.ensureInitializationComplete(applicationContext, null)
        val e = FlutterEngine(applicationContext)
        engine = e
        channel = MethodChannel(e.dartExecutor.binaryMessenger, "apex/watch").also { c ->
            c.setMethodCallHandler { call, result ->
                if (call.method == "ready") {
                    ready = true
                    result.success(null)
                    check()
                } else result.notImplemented()
            }
        }
        e.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "package:apex/core/watcher.dart", "watchMain"),
        )
        val cm = getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager
        network = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(n: Network) {
                main.post { if (offline) { offline = false; next(2_000L) } }
            }
        }.also { cm.registerDefaultNetworkCallback(it) }
    }

    private fun check() {
        main.removeCallbacks(round)
        val now = SystemClock.elapsedRealtime()
        if (!ready || (busySince > 0 && now - busySince < 80_000L)) return
        busySince = now
        hold(90_000L)
        channel?.invokeMethod("round", null, object : MethodChannel.Result {
            override fun success(r: Any?) {
                busySince = 0
                val m = r as? Map<*, *> ?: return next(5 * 60_000L)
                if (m["stop"] == true) {
                    stop(this@WatchService)
                    stopSelf()
                    return
                }
                offline = m["offline"] == true
                if (!hidden) {
                    val at = (m["since"] as? Number)?.toLong() ?: 0L
                    val text = note("${m["title"]}", m["text"] as? String, at)
                    (getSystemService(NOTIFICATION_SERVICE) as NotificationManager).notify(ID, text)
                }
                next((m["next"] as? Number)?.toLong() ?: (5 * 60_000L))
            }

            override fun error(code: String, message: String?, details: Any?) {
                busySince = 0
                next(5 * 60_000L)
            }

            override fun notImplemented() = error("", null, null)
        })
    }

    /** Short waits stay awake (a build is running); long ones let the phone sleep and use an alarm. */
    private fun next(ms: Long) {
        main.removeCallbacks(round)
        main.postDelayed(round, ms)
        wakeIn(this, maxOf(ms, 60_000L))
        if (ms < 60_000L) hold(ms + 30_000L) else release()
    }

    @SuppressLint("WakelockTimeout")
    private fun hold(ms: Long) {
        val l = lock ?: (getSystemService(POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "apex:watch")
            .also { it.setReferenceCounted(false); lock = it }
        l.acquire(ms)
    }

    private fun release() {
        lock?.let { if (it.isHeld) it.release() }
    }

    private fun note(title: String, text: String?, since: Long): Notification {
        if (Build.VERSION.SDK_INT >= 26) {
            val c = NotificationChannel(CHANNEL, "Watching", NotificationManager.IMPORTANCE_LOW)
            c.description = "Shown while Apex checks for changes. You can hide it; alerts still arrive."
            c.setShowBadge(false)
            (getSystemService(NOTIFICATION_SERVICE) as NotificationManager).createNotificationChannel(c)
        }
        val open = PendingIntent.getActivity(
            this, 0,
            Intent(this, MainActivity::class.java).setAction(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val gone = PendingIntent.getBroadcast(
            this, 1, Intent(this, WatchReceiver::class.java).setAction(HIDDEN),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return NotificationCompat.Builder(this, CHANNEL)
            .setDeleteIntent(gone)
            .setSmallIcon(R.drawable.ic_stat_apex)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(open)
            .setOngoing(true)
            .setSilent(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(since > 0)
            .setWhen(if (since > 0) since else System.currentTimeMillis())
            .setUsesChronometer(since > 0)
            .setProgress(0, 0, since > 0)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(if (since > 0) NotificationCompat.CATEGORY_PROGRESS else NotificationCompat.CATEGORY_SERVICE)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .build()
    }

    /** Some phones end the whole app when it is swiped away. The alarm brings the checks back. */
    override fun onTaskRemoved(rootIntent: Intent?) {
        if (!quit && wanted(this)) wakeIn(this, 5_000L)
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        live = null
        main.removeCallbacks(round)
        network?.let { (getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager).unregisterNetworkCallback(it) }
        release()
        engine?.destroy()
        engine = null
        if (!quit && wanted(this)) wakeIn(this, 10_000L)
        super.onDestroy()
    }
}

/** Starts the checks again after the phone restarts or Apex updates. */
class WatchReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == WatchService.HIDDEN) return WatchService.hidden()
        if (intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) Updated.tell(context)
        if (intent.action in setOf(Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED, WatchService.WAKE_UP)) {
            if (WatchService.wanted(context) && !WatchService.start(context)) WatchService.wakeIn(context, 5 * 60_000L)
        }
    }
}

/** Android closes Apex to replace it. After an update started in the app, this offers the way back in. */
object Updated {
    private const val CHANNEL = "updated"
    private const val ID = 7303
    private fun prefs(c: Context) = c.getSharedPreferences("updates", Context.MODE_PRIVATE)

    fun expect(c: Context, on: Boolean) {
        prefs(c).edit().putBoolean("installing", on).commit()
    }

    /** Apex is open again, so the way back is not needed. */
    fun clear(c: Context) =
        (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(ID)

    fun tell(c: Context) {
        if (!prefs(c).getBoolean("installing", false)) return
        expect(c, false)
        val nm = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "Apex was updated", NotificationManager.IMPORTANCE_DEFAULT),
            )
        }
        val open = PendingIntent.getActivity(
            c, 2,
            Intent(c, MainActivity::class.java).setAction(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val version = c.packageManager.getPackageInfo(c.packageName, 0).versionName
        nm.notify(
            ID,
            NotificationCompat.Builder(c, CHANNEL)
                .setSmallIcon(R.drawable.ic_stat_apex)
                .setContentTitle("Apex $version is installed")
                .setContentText("Tap to open it and see what's new.")
                .setContentIntent(open)
                .setAutoCancel(true)
                .build(),
        )
    }
}

/** What the notification settings screen asks about this phone. */
object WatchControl {
    /** Screens where phone makers hide "may start by itself". None is documented, so each is only tried. */
    private val autostart = listOf(
        "com.transsion.phonemaster" to "com.cyin.himgr.autostart.AutoStartActivity",
        "com.miui.securitycenter" to "com.miui.permcenter.autostart.AutoStartManagementActivity",
        "com.coloros.safecenter" to "com.coloros.safecenter.permission.startup.StartupAppListActivity",
        "com.coloros.safecenter" to "com.coloros.safecenter.startupapp.StartupAppListActivity",
        "com.oplus.safecenter" to "com.oplus.safecenter.permission.startup.StartupAppListActivity",
        "com.oppo.safe" to "com.oppo.safe.permission.startup.StartupAppListActivity",
        "com.vivo.permissionmanager" to "com.vivo.permissionmanager.activity.BgStartUpManagerActivity",
        "com.iqoo.secure" to "com.iqoo.secure.ui.phoneoptimize.BgStartUpManager",
        "com.huawei.systemmanager" to "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
        "com.hihonor.systemmanager" to "com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
        "com.asus.mobilemanager" to "com.asus.mobilemanager.autostart.AutoStartActivity",
    )

    /** Makers known to stop closed apps unless the user allows them. */
    private val strict = setOf(
        "tecno", "infinix", "itel", "transsion", "xiaomi", "redmi", "poco", "oppo", "realme", "oneplus", "vivo", "iqoo",
        "huawei", "honor", "asus", "samsung", "meizu",
    )

    @SuppressLint("BatteryLife")
    fun handle(a: MainActivity, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> result.success(WatchService.start(a))
            "stop" -> { WatchService.stop(a); result.success(null) }
            "state" -> result.success(
                mapOf(
                    "running" to WatchService.running,
                    "battery" to (a.getSystemService(Context.POWER_SERVICE) as PowerManager)
                        .isIgnoringBatteryOptimizations(a.packageName),
                    "maker" to Build.MANUFACTURER.replaceFirstChar { it.uppercase() },
                    "strict" to (Build.MANUFACTURER.lowercase() in strict || Build.BRAND.lowercase() in strict),
                ),
            )
            "battery" -> result.success(
                open(a, Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:${a.packageName}"))) ||
                    open(a, Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)),
            )
            "watching" -> result.success(
                Build.VERSION.SDK_INT >= 26 && open(
                    a,
                    Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                        .putExtra(Settings.EXTRA_APP_PACKAGE, a.packageName)
                        .putExtra(Settings.EXTRA_CHANNEL_ID, "watch"),
                ),
            )
            "autostart" -> {
                val direct = autostart.any { (p, c) -> open(a, Intent().setComponent(ComponentName(p, c))) }
                if (!direct) {
                    open(a, Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${a.packageName}")))
                }
                result.success(direct)
            }
            else -> result.notImplemented()
        }
    }

    private fun open(a: MainActivity, i: Intent): Boolean = try {
        a.startActivity(i)
        true
    } catch (e: Exception) {
        false // Not on this phone, or its maker keeps the screen private.
    }
}
