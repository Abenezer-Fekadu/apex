package app.apexdash.apex

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInstaller
import android.net.ConnectivityManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

/** Hosts Flutter and hands downloaded updates to Android's package installer. */
class MainActivity : FlutterActivity() {
    private val statusAction = "app.apexdash.apex.INSTALL_STATUS"
    private var pending: MethodChannel.Result? = null

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
                PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                    @Suppress("DEPRECATION")
                    val prompt = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                    if (prompt == null) finish("Android did not show its install prompt.") else startActivity(prompt)
                }
                PackageInstaller.STATUS_SUCCESS, PackageInstaller.STATUS_FAILURE_ABORTED -> finish(null)
                PackageInstaller.STATUS_FAILURE_STORAGE -> finish("There is not enough free space to install the update.")
                PackageInstaller.STATUS_FAILURE_CONFLICT ->
                    finish("This update is signed with a different key, so Android refused it.")
                else -> finish("Android could not install the update.")
            }
        }
    }

    private fun finish(error: String?) {
        val result = pending ?: return
        pending = null
        Updated.expect(this, false)
        if (error == null) result.success(null) else result.error("install", error, null)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        Updated.clear(this)
        ContextCompat.registerReceiver(this, receiver, IntentFilter(statusAction), ContextCompat.RECEIVER_NOT_EXPORTED)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "apex/watch")
            .setMethodCallHandler { call, result -> WatchControl.handle(this, call, result) }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "apex/updates").setMethodCallHandler { call, result ->
            when (call.method) {
                "device" -> result.success(
                    mapOf("abi" to Build.SUPPORTED_ABIS[0], "dir" to File(cacheDir, "updates").path),
                )
                "metered" -> result.success(
                    (getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager).isActiveNetworkMetered,
                )
                "install" -> {
                    finish(null)
                    pending = result
                    Updated.expect(this, true)
                    install(File(call.arguments as String))
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        unregisterReceiver(receiver)
        super.onDestroy()
    }

    private fun install(apk: File) = thread {
        try {
            val installer = packageManager.packageInstaller
            val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
            params.setAppPackageName(packageName)
            params.setSize(apk.length())
            if (Build.VERSION.SDK_INT >= 31) {
                // Android 12+ may then update without asking again; it still prompts when it wants to.
                params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
            }
            val id = installer.createSession(params)
            installer.openSession(id).use { session ->
                session.openWrite("apex.apk", 0, apk.length()).use { out ->
                    apk.inputStream().use { it.copyTo(out) }
                    session.fsync(out)
                }
                // Mutable: the installer adds the status to this intent.
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                    if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
                val status = Intent(statusAction).setPackage(packageName)
                session.commit(PendingIntent.getBroadcast(this, id, status, flags).intentSender)
            }
        } catch (e: Exception) {
            Handler(Looper.getMainLooper()).post { finish("Android could not start the install.") }
        }
    }
}
