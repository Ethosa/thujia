package com.vpnmastery.vpn_mastery

import android.Manifest
import android.app.Activity
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.TrafficStats
import android.net.Uri
import android.net.VpnService
import android.net.wifi.WifiInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.FileProvider
import androidx.core.view.WindowCompat
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

class MainActivity : FlutterFragmentActivity() {
    private val methodChannelName = "com.vpnmastery.vpn_mastery/vpn"
    private var secureScreenCount = 0
    private val eventChannelName = "com.vpnmastery.vpn_mastery/vpn_status"
    private val pendingChannelName = "com.vpnmastery.vpn_mastery/pending_action"
    private val prepareRequestCode = 0x564E
    private val notifRequestCode = 0x4E4F
    /** Every caller waiting on the VPN consent dialog; one dialog at a time. */
    private val pendingPrepareResults = mutableListOf<MethodChannel.Result>()
    private val pendingNotifResults = mutableListOf<MethodChannel.Result>()
    private var notifRequestInFlight = false
    private val startHandler = Handler(Looper.getMainLooper())
    @Volatile
    private var startToken = 0L
    /** Which VPN core currently owns the session. */
    @Volatile
    private var activeCoreId: String? = null
    @Volatile
    private var trafficBaseRx = -1L
    @Volatile
    private var trafficBaseTx = -1L
    @Volatile
    private var trafficLastAt = 0L

    /** Rate limit for the /sys/class/net fallback scan. */
    private val SYSFS_SCAN_INTERVAL_MS = 5_000L

    @Volatile
    private var sysfsScanAt = 0L
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    @Volatile private var validatedUnderlyingNetwork: Network? = null
    private var validatedFingerprint: String? = null

    /**
     * PackageManager lookups, icon rasterising and diag snapshots are far too
     * slow for the platform (UI) thread — one icon is a drawable decode plus a
     * PNG compress, and a 300-app picker froze the whole window. All of it runs
     * here and answers back on the main thread.
     */
    private val worker: java.util.concurrent.ExecutorService by lazy {
        Executors.newFixedThreadPool(2) { r ->
            Thread(r, "thujia-ui-worker").apply { isDaemon = true }
        }
    }
    private val iconCache = ConcurrentHashMap<String, ByteArray>()

    /// App icons are a few KB each; an unbounded map of them is a slow leak
    /// on devices with hundreds of packages.
    private fun cacheIcon(pkg: String, png: ByteArray) {
        if (iconCache.size >= 240) iconCache.clear()
        iconCache[pkg] = png
    }

    private fun <T> replyOnMain(result: MethodChannel.Result, block: () -> T) {
        val value = try {
            block()
        } catch (t: Throwable) {
            DiagLog.e("MainActivity", "worker failed: ${t.message}")
            startHandler.post { runCatching { result.error("WORKER", t.message, null) } }
            return
        }
        startHandler.post { runCatching { result.success(value) } }
    }

    private fun runOnWorker(block: () -> Unit) {
        worker.execute {
            runCatching(block).onFailure {
                DiagLog.e("MainActivity", "worker failed: ${it.message}")
            }
        }
    }

    private val statusReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            val value = intent?.getStringExtra("status") ?: return
            runOnUiThread {
                runCatching { VpnMasteryService.statusSink?.success(value) }
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        PendingAppAction.capture(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        PendingAppAction.capture(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        DiagLog.init(this)
        VpnNotifications.cancelOthers(this, activeCoreId)

        val filter = IntentFilter("com.vpnmastery.vpn_mastery.STATUS")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(statusReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            registerReceiver(statusReceiver, filter)
        }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, eventChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    VpnMasteryService.statusSink = events
                    events?.success(VpnStatusStore.read(this@MainActivity))
                }

                override fun onCancel(arguments: Any?) {
                    VpnMasteryService.statusSink = null
                }
            })

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, pendingChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    PendingAppAction.sink = events
                }

                override fun onCancel(arguments: Any?) {
                    PendingAppAction.sink = null
                }
            })

        registerNetworkWatch()

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, methodChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "prepare" -> {
                        if (pendingPrepareResults.isNotEmpty()) {
                            // Consent dialog already open: answer with its result
                            // instead of orphaning the earlier caller.
                            pendingPrepareResults.add(result)
                            return@setMethodCallHandler
                        }
                        val intent = VpnService.prepare(this)
                        if (intent == null) {
                            result.success(true)
                            requestNotificationPermissionIfNeeded(null)
                        } else {
                            pendingPrepareResults.add(result)
                            try {
                                @Suppress("DEPRECATION")
                                startActivityForResult(intent, prepareRequestCode)
                            } catch (t: Throwable) {
                                DiagLog.e("MainActivity", "VPN consent dialog: ${t.message}")
                                finishPrepare(false)
                            }
                        }
                    }
                    "requestNotificationPermission" -> {
                        requestNotificationPermissionIfNeeded(result)
                    }
                    "setSecureScreen" -> {
                        val secure = call.argument<Boolean>("secure") ?: false
                        secureScreenCount = (secureScreenCount + if (secure) 1 else -1)
                            .coerceAtLeast(0)
                        if (secureScreenCount > 0) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                        result.success(null)
                    }
                    "getSecurePref" -> {
                        val key = call.argument<String>("key")
                        if (key == null ||
                            !key.matches(Regex("[A-Za-z0-9_.-]{1,64}"))
                        ) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        result.success(SecurePrefs.get(this, key))
                    }
                    "setSecurePref" -> {
                        val key = call.argument<String>("key")
                        if (key == null ||
                            !key.matches(Regex("[A-Za-z0-9_.-]{1,64}"))
                        ) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        val ok = SecurePrefs.set(
                            this,
                            key,
                            call.argument<String>("value"),
                        )
                        result.success(ok)
                    }
                    "copySensitive" -> {
                        val text = call.argument<String>("text").orEmpty()
                        if (text.isEmpty()) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        val cm = getSystemService(ClipboardManager::class.java)
                        val clip = ClipData.newPlainText("Thujia", text)
                        if (Build.VERSION.SDK_INT >= 33) {
                            // Android 13+ hides the preview and keeps this
                            // clipboard item out of the visible history.
                            clip.description.extras = PersistableBundle().apply {
                                putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true)
                            }
                        }
                        cm.setPrimaryClip(clip)
                        result.success(null)
                    }
                    "start" -> {
                        val config = call.argument<String>("config")
                        val title = call.argument<String>("title") ?: "Thujia"
                        val coreId = call.argument<String>("coreId") ?: "singbox"
                        val notifText = call.argument<String>("text")
                        val stopLabel = call.argument<String>("stopLabel")
                        val subtext = call.argument<String>("subtext")
                        if (config.isNullOrBlank()) {
                            result.error("NO_CONFIG", "Missing VPN config", null)
                            return@setMethodCallHandler
                        }
                        val cfg = config
                        if (coreId != "singbox" &&
                            coreId != "xray" &&
                            coreId != "amneziaWg" &&
                            coreId != "trusttunnel" &&
                            coreId != "olcrtc" &&
                            coreId != "qwdtt" &&
                            coreId != "csqtt" &&
                            coreId != "openflux" &&
                            coreId != "mihomo"
                        ) {
                            result.error(
                                "CORE_UNAVAILABLE",
                                "Core '$coreId' is not bundled",
                                null,
                            )
                            return@setMethodCallHandler
                        }
                        // Honor libbox tun-over-SOCKS never delivers app TCP.
                        // Isolated hev (olcrtc/mihomo/…) owns the TUN.
                        VpnCoreControl.stopAll(this, keepCoreId = coreId)
                        activeCoreId = coreId
                        LastVpnSession.save(
                            this,
                            config = cfg,
                            title = title,
                            coreId = coreId,
                            text = notifText,
                            stopLabel = stopLabel,
                            subtext = subtext,
                        )
                        val token = ++startToken
                        val startDelayMs = when (coreId) {
                            "xray", "amneziaWg", "trusttunnel", "olcrtc",
                            "qwdtt", "csqtt", "openflux", "mihomo",
                            -> 350L
                            else -> 150L
                        }
                        DiagLog.i(
                            "MainActivity",
                            "start queued core=$coreId token=$token delay=${startDelayMs}ms",
                        )
                        startHandler.postDelayed({
                            if (token != startToken) {
                                DiagLog.i(
                                    "MainActivity",
                                    "start cancelled stale token=$token current=$startToken",
                                )
                                return@postDelayed
                            }
                            VpnCoreControl.start(
                                this,
                                config = cfg,
                                title = title,
                                coreId = coreId,
                                text = notifText,
                                stopLabel = stopLabel,
                                subtext = subtext,
                            )
                        }, startDelayMs)
                        result.success(null)
                    }
                    "stop" -> {
                        startToken++
                        startHandler.removeCallbacksAndMessages(null)
                        activeCoreId = null
                        VpnCoreControl.stopAll(this)
                        result.success(null)
                    }
                    "updateNotification" -> {
                        val title = call.argument<String>("title")
                        val text = call.argument<String>("text")
                        val subtext = call.argument<String>("subtext")
                        val pingMs = call.argument<Int>("pingMs")
                        val connectedAtMs = VpnNotifications.longExtra(
                            call.argument<Any>("connectedAtMs"),
                        )
                        val coreId = call.argument<String>("coreId") ?: activeCoreId
                        if (coreId.isNullOrBlank()) {
                            DiagLog.i("MainActivity", "updateNotification skipped: no active core")
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        // Only the live core — broadcasting spawned leftover tray rows.
                        startService(
                            VpnCoreControl.updateNotificationIntent(
                                this,
                                coreId = coreId,
                                title = title,
                                text = text,
                                subtext = subtext,
                                pingMs = pingMs,
                                connectedAtMs = connectedAtMs,
                            ),
                        )
                        result.success(null)
                    }
                    "showVpnAlert" -> {
                        val title = call.argument<String>("title") ?: getString(R.string.tile_label)
                        val text = call.argument<String>("text").orEmpty()
                        VpnNotifications.showAlert(this, title, text)
                        result.success(null)
                    }
                    "cancelVpnAlert" -> {
                        VpnNotifications.cancelAlert(this)
                        result.success(null)
                    }
                    "areNotificationsEnabled" -> {
                        result.success(VpnNotifications.areEnabled(this))
                    }
                    "openNotificationSettings" -> {
                        VpnNotifications.openSettings(this)
                        result.success(null)
                    }
                    "status" -> result.success(VpnStatusStore.read(this))
                    "hasUnderlyingNetwork" -> result.success(hasUnderlyingNetwork())
                    "trafficSnapshot" -> runOnWorker {
                        // /proc/net/dev is a disk read: never do it on the
                        // platform thread, which also drives the UI.
                        val snapshot = tunTrafficBytes()
                        replyOnMain(result) { snapshot }
                    }
                    "takeAppConnectionCounts" -> result.success(VpnMasteryService.takeAppConnectionCounts())
                    "setAppAnalysisEnabled" -> {
                        VpnMasteryService.appAnalysisEnabled = call.argument<Boolean>("enabled") == true
                        if (!VpnMasteryService.appAnalysisEnabled) VpnMasteryService.takeAppConnectionCounts()
                        result.success(null)
                    }
                    "version" -> result.success(VpnMasteryService.bundledLibboxVersion(this))
                    "aboutInfo" -> {
                        runOnWorker {
                            replyOnMain(result) { aboutInfo() }
                        }
                    }
                    "coresInfo" -> {
                        runOnWorker {
                            val rows = coresInfo()
                            replyOnMain(result) { rows }
                        }
                    }
                    "listInstalledApps" -> {
                        runOnWorker {
                            replyOnMain(result) { listInstalledApps() }
                        }
                    }
                    "getAppIcon" -> {
                        val pkg = call.argument<String>("packageName") ?: ""
                        if (pkg.isEmpty()) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        iconCache[pkg]?.let {
                            result.success(it)
                            return@setMethodCallHandler
                        }
                        runOnWorker {
                            replyOnMain(result) {
                                appIconPng(pkg)?.also { cacheIcon(pkg, it) }
                            }
                        }
                    }
                    "getDiagLogs" -> {
                        runOnWorker {
                            replyOnMain(result) { DiagLog.snapshot() }
                        }
                    }
                    "clearDiagLogs" -> {
                        DiagLog.clear()
                        result.success(null)
                    }
                    "exportDiagLogs" -> {
                        runOnWorker {
                            replyOnMain(result) {
                                DiagLog.writeHeader(this)
                                DiagLog.exportToFile(this)
                            }
                        }
                    }
                    "shareDiagLogs" -> {
                        runOnWorker {
                            val path = try {
                                DiagLog.writeHeader(this, mapOf("event" to "manual_share"))
                                DiagLog.exportToFile(this)
                            } catch (e: Exception) {
                                startHandler.post {
                                    runCatching { result.error("SHARE", e.message, null) }
                                }
                                return@runOnWorker
                            }
                            // File work happened off the UI thread; the chooser
                            // itself belongs on it.
                            startHandler.post {
                                val launched = runCatching {
                                    val uri: Uri = FileProvider.getUriForFile(
                                        this,
                                        "$packageName.fileprovider",
                                        File(path),
                                    )
                                    val send = Intent(Intent.ACTION_SEND).apply {
                                        type = "text/plain"
                                        putExtra(Intent.EXTRA_SUBJECT, "Thujia VPN diagnostics")
                                        putExtra(Intent.EXTRA_STREAM, uri)
                                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                    }
                                    startActivity(Intent.createChooser(send, "Share diagnostics"))
                                }
                                if (launched.isFailure) {
                                    runCatching {
                                        result.error(
                                            "SHARE",
                                            launched.exceptionOrNull()?.message,
                                            null,
                                        )
                                    }
                                } else {
                                    runCatching { result.success(path) }
                                }
                            }
                        }
                    }
                    "setDiagLogSettings" -> {
                        DiagLog.configure(
                            enabled = call.argument<Boolean>("enabled") != false,
                            verbose = call.argument<Boolean>("verbose") == true,
                        )
                        result.success(null)
                    }
                    "appendDiagLog" -> {
                        val level = call.argument<String>("level") ?: "I"
                        val tag = call.argument<String>("tag") ?: "flutter"
                        val message = call.argument<String>("message") ?: ""
                        when (level) {
                            "E" -> DiagLog.e(tag, message)
                            "W" -> DiagLog.w(tag, message)
                            "D" -> DiagLog.d(tag, message)
                            else -> DiagLog.i(tag, message)
                        }
                        result.success(null)
                    }
                    "urlTestThrough" -> {
                        val config = call.argument<String>("config")
                        val url = call.argument<String>("url")
                        val coreId = call.argument<String>("coreId") ?: "xray"
                        val port = call.argument<Int>("listenPort") ?: 18765
                        val measureSpeed = call.argument<Boolean>("measureSpeed") ?: false
                        val measureLatency = call.argument<Boolean>("measureLatency") ?: true
                        if (config.isNullOrBlank() || url.isNullOrBlank()) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        val receiver = object : android.os.ResultReceiver(
                            android.os.Handler(android.os.Looper.getMainLooper()),
                        ) {
                            override fun onReceiveResult(resultCode: Int, resultData: android.os.Bundle?) {
                                val ms = resultData?.getInt("ms", -1) ?: -1
                                val hasMbps = resultData?.containsKey("mbps") == true
                                if (ms < 0 && !hasMbps) {
                                    result.success(null)
                                    return
                                }
                                val out = hashMapOf<String, Any>()
                                if (ms >= 0) out["ms"] = ms
                                if (hasMbps) out["mbps"] = resultData!!.getDouble("mbps")
                                result.success(out)
                            }
                        }
                        startService(
                            Intent(this, probeServiceClass(coreId)).apply {
                                action = ProbeService.ACTION_URL_TEST
                                putExtra(ProbeService.EXTRA_CONFIG, config)
                                putExtra(ProbeService.EXTRA_URL, url)
                                putExtra(ProbeService.EXTRA_ENGINE, coreId)
                                putExtra(ProbeService.EXTRA_PORT, port)
                                putExtra(ProbeService.EXTRA_MEASURE_SPEED, measureSpeed)
                                putExtra(ProbeService.EXTRA_MEASURE_LATENCY, measureLatency)
                                putExtra(ProbeService.EXTRA_RECEIVER, receiver)
                            },
                        )
                    }
                    "urlTestThroughBatch" -> {
                        val config = call.argument<String>("config")
                        val url = call.argument<String>("url")
                        val coreId = call.argument<String>("coreId") ?: "xray"
                        val portsRaw = call.argument<List<*>>("listenPorts")
                        val ports = portsRaw
                            ?.mapNotNull { (it as? Number)?.toInt() }
                            ?.toIntArray()
                            ?: intArrayOf()
                        val measureSpeed = call.argument<Boolean>("measureSpeed") ?: false
                        val measureLatency = call.argument<Boolean>("measureLatency") ?: true
                        if (config.isNullOrBlank() || url.isNullOrBlank() || ports.isEmpty()) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        val receiver = object : android.os.ResultReceiver(
                            android.os.Handler(android.os.Looper.getMainLooper()),
                        ) {
                            override fun onReceiveResult(resultCode: Int, resultData: android.os.Bundle?) {
                                val ms = resultData?.getIntArray("ms") ?: IntArray(0)
                                val mbps = resultData?.getDoubleArray("mbps")
                                val out = hashMapOf<String, Any>(
                                    "ms" to ms.toList(),
                                )
                                if (mbps != null) out["mbps"] = mbps.toList()
                                result.success(out)
                            }
                        }
                        startService(
                            Intent(this, probeServiceClass(coreId)).apply {
                                action = ProbeService.ACTION_URL_TEST_BATCH
                                putExtra(ProbeService.EXTRA_CONFIG, config)
                                putExtra(ProbeService.EXTRA_URL, url)
                                putExtra(ProbeService.EXTRA_ENGINE, coreId)
                                putExtra(ProbeService.EXTRA_PORTS, ports)
                                putExtra(ProbeService.EXTRA_MEASURE_SPEED, measureSpeed)
                                putExtra(ProbeService.EXTRA_MEASURE_LATENCY, measureLatency)
                                putExtra(ProbeService.EXTRA_RECEIVER, receiver)
                            },
                        )
                    }
                    "probeStop" -> {
                        startService(
                            Intent(this, ProbeService::class.java).apply {
                                action = ProbeService.ACTION_STOP
                            },
                        )
                        startService(
                            Intent(this, ProbeBoxService::class.java).apply {
                                action = ProbeService.ACTION_STOP
                            },
                        )
                        result.success(null)
                    }
                    "urlTestThroughSocks" -> {
                        val coreId = call.argument<String>("coreId") ?: ""
                        val config = call.argument<String>("config")
                        val url = call.argument<String>("url")
                        val socksPort = call.argument<Int>("socksPort") ?: 10811
                        val useLive = call.argument<Boolean>("useLiveSocks") ?: false
                        val measureSpeed = call.argument<Boolean>("measureSpeed") ?: false
                        if (config.isNullOrBlank() || url.isNullOrBlank()) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        Thread {
                            val pair = if (useLive) {
                                SidecarSocksProbe.liveProbe(
                                    url,
                                    socksPort,
                                    measureSpeed,
                                    LocalProxyAuth.of(
                                        call.argument<String>("proxyUser"),
                                        call.argument<String>("proxyPass"),
                                    ),
                                )
                            } else {
                                SidecarSocksProbe.probe(
                                    this, coreId, config, socksPort, url, measureSpeed,
                                )
                            }
                            runOnUiThread {
                                val ms = pair.first
                                val mbps = pair.second
                                if (ms == null && mbps == null) {
                                    result.success(null)
                                } else {
                                    val out = hashMapOf<String, Any>()
                                    if (ms != null) out["ms"] = ms
                                    if (mbps != null) out["mbps"] = mbps
                                    result.success(out)
                                }
                            }
                        }.start()
                    }
                    "openUri" -> {
                        val uri = call.argument<String>("uri")
                        if (uri.isNullOrBlank()) {
                            result.error("NO_URI", "Missing uri", null)
                            return@setMethodCallHandler
                        }
                        try {
                            startActivity(
                                Intent(Intent.ACTION_VIEW, Uri.parse(uri)).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                },
                            )
                            DiagLog.i(
                                "MainActivity",
                                "openUri ${ThujiaMeta.redactUriUserInfo(uri)}",
                            )
                            result.success(true)
                        } catch (e: Exception) {
                            DiagLog.e("MainActivity", "openUri failed: ${e.message}")
                            result.error("OPEN_URI", e.message, null)
                        }
                    }
                    "supportedAbis" -> {
                        result.success(Build.SUPPORTED_ABIS.toList())
                    }
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("NO_APK", "Missing APK path", null)
                            return@setMethodCallHandler
                        }
                        val apk = File(path)
                        if (!apk.isFile) {
                            result.error("NO_APK", "APK not found: $path", null)
                            return@setMethodCallHandler
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                            !packageManager.canRequestPackageInstalls()
                        ) {
                            try {
                                startActivity(
                                    Intent(
                                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                        Uri.parse("package:$packageName"),
                                    ).apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) },
                                )
                                result.success("permission")
                            } catch (e: Exception) {
                                result.error("INSTALL_PERMISSION", e.message, null)
                            }
                            return@setMethodCallHandler
                        }
                        try {
                            val uri = FileProvider.getUriForFile(
                                this,
                                "$packageName.fileprovider",
                                apk,
                            )
                            startActivity(
                                Intent(Intent.ACTION_VIEW).apply {
                                    setDataAndType(
                                        uri,
                                        "application/vnd.android.package-archive",
                                    )
                                    addFlags(
                                        Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                            Intent.FLAG_ACTIVITY_NEW_TASK,
                                    )
                                },
                            )
                            DiagLog.i("MainActivity", "installApk ${apk.name}")
                            result.success("started")
                        } catch (e: Exception) {
                            DiagLog.e("MainActivity", "installApk failed: ${e.message}")
                            result.error("INSTALL_APK", e.message, null)
                        }
                    }
                    "takePendingAction" -> {
                        result.success(PendingAppAction.take())
                    }
                    "isIgnoringBatteryOptimizations" -> {
                        val pm = getSystemService(PowerManager::class.java)
                        result.success(
                            pm?.isIgnoringBatteryOptimizations(packageName) == true,
                        )
                    }
                    "openBatteryOptimizationSettings" -> {
                        val direct = Intent(
                            Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                        ).apply {
                            data = Uri.parse("package:$packageName")
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        try {
                            startActivity(direct)
                        } catch (_: Exception) {
                            startActivity(
                                Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                            )
                        }
                        result.success(null)
                    }
                    "openVpnSettings" -> {
                        try {
                            startActivity(
                                Intent(Settings.ACTION_VPN_SETTINGS)
                                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                            )
                        } catch (_: Exception) {
                            startActivity(
                                Intent(Settings.ACTION_SETTINGS)
                                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                            )
                        }
                        result.success(null)
                    }
                    "wifiSnapshot" -> result.success(wifiSnapshot())
                    else -> result.notImplemented()
                }
            }
    }

    /** libXray stays in `:probe`; libbox HY2/WG in `:probeBox`. */
    private fun probeServiceClass(coreId: String): Class<out ProbeService> {
        return if (coreId == "xray") ProbeService::class.java else ProbeBoxService::class.java
    }

    private fun requestNotificationPermissionIfNeeded(result: MethodChannel.Result?) {
        if (VpnNotifications.areEnabled(this)) {
            result?.success(true)
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            VpnNotifications.hasPostPermission(this)
        ) {
            // Permission granted but the user disabled notifications in Settings.
            result?.success(false)
            return
        }
        if (result != null) pendingNotifResults.add(result)
        if (notifRequestInFlight) return
        notifRequestInFlight = true
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            notifRequestCode,
        )
    }

    private fun finishPrepare(granted: Boolean) {
        val waiting = pendingPrepareResults.toList()
        pendingPrepareResults.clear()
        waiting.forEach { runCatching { it.success(granted) } }
    }

    /**
     * Every bundled engine with the version marker written next to its
     * binary next to the version the build *declares*. The two drifted apart
     * (About claimed mihomo 1.19.34 while the shipped .so was 1.19.31), so
     * the mismatch is reported instead of silently believed.
     */
    private fun coresInfo(): List<Map<String, Any?>> {
        val libDir = applicationInfo.nativeLibraryDir?.let { File(it) }
        fun marker(name: String): String {
            libDir?.let { dir ->
                val f = File(dir, "$name.version.txt")
                if (f.isFile) return runCatching { f.readText().trim() }.getOrDefault("")
            }
            return runCatching {
                assets.open("$name.version.txt").bufferedReader().use { it.readText().trim() }
            }.getOrDefault("")
        }
        fun present(lib: String): Boolean {
            libDir ?: return true
            return File(libDir, lib).isFile
        }
        val rows = mutableListOf<Map<String, Any?>>()
        fun add(
            id: String,
            label: String,
            lib: String,
            declared: String,
            markerName: String = lib.removeSuffix(".so"),
            asset: Boolean = false,
        ) {
            val bundled = marker(markerName).ifEmpty { marker(lib) }
            val exists = if (asset) {
                runCatching { assets.open(lib).close() }.isSuccess
            } else {
                present(lib)
            }
            rows.add(
                mapOf(
                    "id" to id,
                    "label" to label,
                    "lib" to lib,
                    "present" to exists,
                    "declared" to declared,
                    "bundled" to bundled,
                ),
            )
        }
        add("singbox", "sing-box", "libbox.so", CoreVersions.SINGBOX, "libbox_version")
        add("xray", "Xray", "libgojni.so", CoreVersions.XRAY, "xray_core_version")
        add("mihomo", "Mihomo", "libmihomo.so", CoreVersions.MIHOMO)
        add("awg", "AmneziaWG", "libam.so", CoreVersions.AMNEZIAWG)
        add(
            "trusttunnel",
            "TrustTunnel",
            "libtrusttunnel_android.so",
            CoreVersions.TRUSTTUNNEL,
        )
        add("olcrtc", "olcRTC", "olcrtc-gojni-arm64.so", CoreVersions.OLCRTC, "olcrtc_version", asset = true)
        add("qwdtt", "qWDTT", "libqwdtt.so", CoreVersions.QWDTT)
        add("csqtt", "CSQTT", "libcsqtt.so", CoreVersions.CSQTT)
        add("openflux", "OpenFlux", "libopenflux.so", CoreVersions.OPENFLUX)
        return rows
    }

    private fun aboutInfo(): Map<String, Any?> {
        val p = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.getPackageInfo(
                packageName,
                PackageManager.PackageInfoFlags.of(0),
            )
        } else {
            @Suppress("DEPRECATION")
            packageManager.getPackageInfo(packageName, 0)
        }
        val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            p.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            p.versionCode.toLong()
        }
        return mapOf(
            "appName" to "Thujia",
            "packageName" to packageName,
            "versionName" to (p.versionName ?: "unknown"),
            "versionCode" to versionCode,
            "libboxVersion" to VpnMasteryService.bundledLibboxVersion(this),
            "singboxVersion" to VpnMasteryService.bundledLibboxVersion(this),
            "xrayVersion" to XrayVpnService.bundledXrayVersion(this),
            "mihomoVersion" to MihomoVpnService.BUNDLED_VERSION,
            "awgVersion" to AwgVpnService.BUNDLED_VERSION,
            "trusttunnelVersion" to TrustTunnelVpnService.BUNDLED_VERSION,
            "olcrtcVersion" to OlcrtcVpnService.bundledVersion(this),
            "androidSdk" to Build.VERSION.SDK_INT,
            "androidRelease" to (Build.VERSION.RELEASE ?: "?"),
            "device" to listOf(Build.MANUFACTURER, Build.MODEL)
                .filter { !it.isNullOrBlank() }
                .joinToString(" ")
                .ifBlank { "unknown" },
            "abi" to (Build.SUPPORTED_ABIS.firstOrNull() ?: "unknown"),
            "abis" to Build.SUPPORTED_ABIS.joinToString(", "),
            "cores" to "sing-box (+Mieru) · Xray · Mihomo · AWG · TrustTunnel · olcRTC · qWDTT · CSQTT",
            "protocols" to "VLESS, VMess, Trojan, SS, HY2, WG, Naive, AnyTLS, TUIC, AWG, TrustTunnel, olcRTC, Mieru, qWDTT, CSQTT, MTProto",
            "processes" to "main · :xray · :awg · :tt · :olcrtc · :qwdtt · :csqtt · :openflux · :mihomo · :probe · :probeBox",
            "flutterEmbedding" to "2",
        )
    }

    /**
     * All installed, enabled apps for per-app VPN bypass.
     * Previously only MAIN/LAUNCHER — missed apps without a home-screen icon.
     */
    private fun listInstalledApps(): List<Map<String, String>> {
        val pm = packageManager
        val self = packageName

        val installed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.getInstalledApplications(PackageManager.ApplicationInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            pm.getInstalledApplications(0)
        }

        return installed
            .asSequence()
            .filter { info ->
                val pkg = info.packageName
                if (pkg == self) return@filter false
                if (!info.enabled) return@filter false
                if (info.flags and ApplicationInfo.FLAG_INSTALLED == 0) return@filter false
                true
            }
            .map { info ->
                val pkg = info.packageName
                val label = try {
                    pm.getApplicationLabel(info)?.toString()?.ifBlank { pkg } ?: pkg
                } catch (_: Exception) {
                    pkg
                }
                mapOf("packageName" to pkg, "label" to label)
            }
            .distinctBy { it["packageName"] }
            .sortedWith(
                compareBy<Map<String, String>> { it["label"]!!.lowercase() }
                    .thenBy { it["packageName"] },
            )
            .toList()
    }

    private fun appIconPng(packageName: String): ByteArray? {
        val drawable = try {
            packageManager.getApplicationIcon(packageName)
        } catch (_: Exception) {
            return null
        }
        return drawableToPng(drawable, 96)
    }

    private fun drawableToPng(drawable: Drawable, size: Int): ByteArray? {
        return try {
            val bitmap = when {
                drawable is BitmapDrawable && drawable.bitmap != null &&
                    drawable.bitmap.width > 0 -> {
                    Bitmap.createScaledBitmap(drawable.bitmap, size, size, true)
                }
                else -> {
                    val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
                    val canvas = Canvas(bmp)
                    drawable.setBounds(0, 0, size, size)
                    drawable.draw(canvas)
                    bmp
                }
            }
            val out = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.PNG, 90, out)
            if (bitmap !== (drawable as? BitmapDrawable)?.bitmap) {
                bitmap.recycle()
            }
            out.toByteArray()
        } catch (_: Exception) {
            null
        }
    }

    override fun onDestroy() {
        // Never leave a Dart future hanging on a dialog that will not answer.
        finishPrepare(false)
        notifRequestInFlight = false
        pendingNotifResults.toList().forEach { runCatching { it.success(false) } }
        pendingNotifResults.clear()
        unregisterNetworkWatch()
        runCatching { unregisterReceiver(statusReceiver) }
        super.onDestroy()
    }

    private fun registerNetworkWatch() {
        if (networkCallback != null) return
        val cm = getSystemService(ConnectivityManager::class.java) ?: return
        validatedUnderlyingNetwork = cm.allNetworks.firstOrNull { network ->
            val caps = cm.getNetworkCapabilities(network) ?: return@firstOrNull false
            caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN) &&
                caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
        }
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                publishUnderlyingIfReady(cm, network)
            }

            override fun onCapabilitiesChanged(
                network: Network,
                networkCapabilities: NetworkCapabilities,
            ) {
                publishUnderlyingIfReady(cm, network)
            }

            override fun onLost(network: Network) {
                if (network != validatedUnderlyingNetwork) return
                validatedUnderlyingNetwork = null
                validatedFingerprint = null
                emitNetworkChanged()
            }
        }
        networkCallback = cb
        val request = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            .build()
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                cm.registerBestMatchingNetworkCallback(request, cb, startHandler)
            } else {
                cm.registerNetworkCallback(request, cb)
            }
        }.onFailure {
            networkCallback = null
            DiagLog.w("MainActivity", "network watch: ${it.message}")
        }
    }

    private fun publishUnderlyingIfReady(cm: ConnectivityManager, network: Network) {
        val caps = cm.getNetworkCapabilities(network) ?: return
        if (!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)) return
        val iface = cm.getLinkProperties(network)?.interfaceName.orEmpty()
        val fingerprint = buildString {
            append(network)
            append('|').append(caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI))
            append('|').append(caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR))
            append('|').append(caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED))
            append('|').append(iface)
        }
        if (network == validatedUnderlyingNetwork && fingerprint == validatedFingerprint) {
            return
        }
        validatedUnderlyingNetwork = network
        validatedFingerprint = fingerprint
        emitNetworkChanged()
    }

    private fun unregisterNetworkWatch() {
        val cb = networkCallback ?: return
        networkCallback = null
        validatedUnderlyingNetwork = null
        validatedFingerprint = null
        val cm = getSystemService(ConnectivityManager::class.java) ?: return
        runCatching { cm.unregisterNetworkCallback(cb) }
    }

    private fun emitNetworkChanged() {
        runOnUiThread {
            runCatching { VpnMasteryService.statusSink?.success("network-changed") }
        }
    }

    /** rx/tx of VpnService TUN; TrafficStats if /proc and sysfs are blocked. */
    private fun tunTrafficBytes(): Map<String, Long> {
        val tun = readTunIfaceBytes()
        if (tun.first + tun.second > 0) {
            trafficBaseRx = -1L
            trafficBaseTx = -1L
            return mapOf("rxBytes" to tun.first, "txBytes" to tun.second)
        }
        val totalRx = TrafficStats.getTotalRxBytes()
        val totalTx = TrafficStats.getTotalTxBytes()
        val unsupported = TrafficStats.UNSUPPORTED.toLong()
        if (totalRx == unsupported || totalTx == unsupported) {
            return mapOf("rxBytes" to 0L, "txBytes" to 0L)
        }
        val now = SystemClock.elapsedRealtime()
        if (trafficBaseRx < 0 || now - trafficLastAt > 4_000L) {
            trafficBaseRx = totalRx
            trafficBaseTx = totalTx
            trafficLastAt = now
            return mapOf("rxBytes" to 0L, "txBytes" to 0L)
        }
        trafficLastAt = now
        return mapOf(
            "rxBytes" to (totalRx - trafficBaseRx).coerceAtLeast(0L),
            "txBytes" to (totalTx - trafficBaseTx).coerceAtLeast(0L),
        )
    }

    private fun readTunIfaceBytes(): Pair<Long, Long> {
        var rx = 0L
        var tx = 0L
        runCatching {
            File("/proc/net/dev").forEachLine { raw ->
                val colon = raw.indexOf(':')
                if (colon <= 0) return@forEachLine
                if (!isTunIface(raw.substring(0, colon))) return@forEachLine
                val cols = parseNetDevCounters(raw, colon) ?: return@forEachLine
                rx += cols.first
                tx += cols.second
            }
        }
        if (rx + tx > 0) return rx to tx
        // Directory listing plus two file reads per interface: only as a
        // last resort, and not while the counters are merely still zero.
        val now = SystemClock.elapsedRealtime()
        if (now - sysfsScanAt in 0 until SYSFS_SCAN_INTERVAL_MS) return 0L to 0L
        sysfsScanAt = now
        runCatching {
            File("/sys/class/net").listFiles()?.forEach { dir ->
                if (!dir.isDirectory || !isTunIface(dir.name)) return@forEach
                val r = File(dir, "statistics/rx_bytes").readText().trim().toLongOrNull() ?: 0L
                val t = File(dir, "statistics/tx_bytes").readText().trim().toLongOrNull() ?: 0L
                rx += r
                tx += t
            }
        }
        return rx to tx
    }

    /**
     * `/proc/net/dev` counters without allocating a token list per line.
     * Field 0 is rx bytes, field 8 is tx bytes; both are followed by more
     * space-separated numbers, so we only walk far enough to read those two.
     */
    private fun parseNetDevCounters(line: String, colon: Int): Pair<Long, Long>? {
        var i = colon + 1
        val n = line.length
        var field = 0
        var rx = 0L
        var tx = 0L
        while (field <= 8) {
            while (i < n && line[i].isWhitespace()) i++
            if (i >= n) break
            var value = 0L
            var digits = 0
            while (i < n) {
                val c = line[i]
                if (c < '0' || c > '9') break
                value = value * 10 + (c - '0')
                i++
                digits++
            }
            if (digits == 0) break
            if (field == 0) rx = value else if (field == 8) tx = value
            field++
        }
        if (field < 9) return null
        return rx to tx
    }

    private fun wifiSnapshot(): Map<String, Any?> {
        val empty = mapOf("onWifi" to false, "ssid" to "")
        return try {
            val cm = getSystemService(ConnectivityManager::class.java) ?: return empty
            val network = cm.activeNetwork ?: return empty
            val caps = cm.getNetworkCapabilities(network) ?: return empty
            val onWifi = caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
            if (!onWifi) {
                return mapOf("onWifi" to false, "ssid" to "")
            }
            var ssid = ""
            val fromCaps = caps.transportInfo as? WifiInfo
            if (fromCaps != null) {
                ssid = cleanSsid(fromCaps.ssid)
            }
            if (ssid.isEmpty()) {
                @Suppress("DEPRECATION")
                val wm = applicationContext.getSystemService(WifiManager::class.java)
                ssid = cleanSsid(wm?.connectionInfo?.ssid)
            }
            mapOf("onWifi" to true, "ssid" to ssid)
        } catch (_: Exception) {
            empty
        }
    }

    /** Check the physical network without sending DNS through a stale VPN. */
    private fun hasUnderlyingNetwork(): Boolean {
        val cm = getSystemService(ConnectivityManager::class.java) ?: return false
        return PhysicalNetwork.isReady(cm)
    }

    private fun cleanSsid(raw: String?): String {
        var s = raw?.trim().orEmpty()
        if (s.length >= 2 && s.startsWith("\"") && s.endsWith("\"")) {
            s = s.substring(1, s.length - 1).trim()
        }
        if (s.equals("<unknown ssid>", ignoreCase = true) ||
            s.equals("unknown ssid", ignoreCase = true)
        ) {
            return ""
        }
        return s
    }

    private fun isTunIface(name: String): Boolean {
        val n = name.trim().lowercase()
        if (n.startsWith("tun") || n.startsWith("wgtunnel")) return true
        if (n == "vpn0" || n.startsWith("vpn0") || Regex("^vpn\\d+$").matches(n)) return true
        return false
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == prepareRequestCode) {
            finishPrepare(resultCode == Activity.RESULT_OK)
            // Ask for notifications only after the VPN dialog: two system
            // dialogs at once hid one of them on Android 13+.
            requestNotificationPermissionIfNeeded(null)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == notifRequestCode) {
            val ok = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            notifRequestInFlight = false
            val waiting = pendingNotifResults.toList()
            pendingNotifResults.clear()
            waiting.forEach { runCatching { it.success(ok) } }
        }
    }
}
