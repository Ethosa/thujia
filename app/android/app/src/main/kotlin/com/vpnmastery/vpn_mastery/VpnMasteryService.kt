package com.vpnmastery.vpn_mastery

import android.content.Intent
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.Process
import android.os.SystemClock
import android.system.OsConstants
import android.util.Log
import io.flutter.plugin.common.EventChannel
import io.nekohasekai.libbox.CommandServer
import io.nekohasekai.libbox.ConnectionOwner
import io.nekohasekai.libbox.InterfaceUpdateListener
import io.nekohasekai.libbox.Libbox
import io.nekohasekai.libbox.LocalDNSTransport
import io.nekohasekai.libbox.NetworkInterfaceIterator
import io.nekohasekai.libbox.Notification as LibboxNotification
import io.nekohasekai.libbox.OverrideOptions
import io.nekohasekai.libbox.SetupOptions
import io.nekohasekai.libbox.StringIterator
import io.nekohasekai.libbox.SystemProxyStatus
import io.nekohasekai.libbox.TunOptions
import io.nekohasekai.libbox.WIFIState
import java.io.File
import java.net.InetSocketAddress
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import io.nekohasekai.libbox.NetworkInterface as LibboxNetworkInterface
import org.amnezia.awg.hevtunnel.TProxyService
import org.json.JSONObject

open class VpnMasteryService : VpnService(), LibboxPlatformDefaults {
    companion object {
        private val appConnections = java.util.concurrent.ConcurrentHashMap<String, java.util.concurrent.atomic.AtomicInteger>()
        @Volatile var appAnalysisEnabled = false

        @JvmStatic
        fun takeAppConnectionCounts(): Map<String, Int> {
            val snapshot = appConnections.mapValues { it.value.get() }
            appConnections.clear()
            return snapshot
        }
        const val ACTION_START = "com.vpnmastery.vpn_mastery.START"
        const val ACTION_STOP = "com.vpnmastery.vpn_mastery.STOP"
        const val ACTION_UPDATE_NOTIF = "com.vpnmastery.vpn_mastery.UPDATE_NOTIF"
        const val EXTRA_CONFIG = "config"
        const val EXTRA_TITLE = "title"
        const val EXTRA_TEXT = "text"
        const val EXTRA_STOP = "stopLabel"
        const val EXTRA_PING_MS = "pingMs"
        const val EXTRA_CORE_ID = "coreId"

        private const val TAG = "VpnMastery"
        private const val NOTIFICATION_ID = VpnNotifications.SINGBOX
        private const val HEV_SOCKS_PORT = 10810
        private const val TUN_IPV4 = "172.19.0.1"
        private const val TUN_PREFIX = 30

        @JvmStatic
        @Volatile
        var statusSink: EventChannel.EventSink? = null

        @Volatile
        private var status: String = "disconnected"

        @JvmStatic
        fun currentStatus(): String = status

        @JvmStatic
        fun libVersion(): String = try {
            val v = Libbox.version()?.trim().orEmpty()
            if (v.isNotEmpty() && v != "unknown") v else ""
        } catch (_: Throwable) {
            ""
        }

        @JvmStatic
        fun bundledLibboxVersion(context: android.content.Context): String {
            val native = libVersion()
            if (native.isNotEmpty()) return native
            return runCatching {
                context.assets.open("libbox_version.txt").bufferedReader().use {
                    it.readText().trim()
                }
            }.getOrNull()?.takeIf { it.isNotEmpty() } ?: "sing-box libbox"
        }

        @Volatile
        private var setupDone = false
        private val setupLock = Any()
    }

    private val main = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "vpn-mastery-core")
    }

    @Volatile
    private var commandServer: CommandServer? = null
    private var tunFd: ParcelFileDescriptor? = null
    @Volatile
    var tunReady = false
    @Volatile
    private var hevRunning = false
    @Volatile
    private var verboseLibbox = false

    /** setBlocking() for the libbox TUN; updated from _thujia_tun per start. */
    @Volatile private var blockOnDrop = false
    @Volatile
    private var hevLogLevel = "warn"
    @Volatile private var hevAuth: LocalProxyAuth? = null
    private var defaultNetwork: Network? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    @Volatile
    private var defaultIsCellular = false
    @Volatile
    private var defaultIsExpensive = false
    private var proxyServer: String = ""
    private var proxyPort: Int = 0
    private var proxyRefusedAt = 0L
    private var proxyRefusedCount = 0
    @Volatile
    private var proxyDeadEmitted = false
    private lateinit var notif: VpnNotifications.Payload
    private val stopPi by lazy {
        VpnNotifications.stopIntent(this, VpnMasteryService::class.java, ACTION_STOP)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        ensureNotif()
        when (intent?.action) {
            ACTION_START -> {
                notif.applyFrom(intent, this)
                val config = intent.getStringExtra(EXTRA_CONFIG)
                val coreId = intent.getStringExtra(EXTRA_CORE_ID) ?: "singbox"
                if (config.isNullOrBlank()) {
                    emit("error:missing config")
                    abortStart()
                } else if (coreId != "singbox" && coreId != "amneziaWg") {
                    DiagLog.e(TAG, "unsupported coreId=$coreId")
                    emit("error:core $coreId not bundled")
                    abortStart()
                } else {
                    startCore(config, coreId)
                }
            }
            ACTION_STOP -> {
                if (VpnNotifications.isUserStop(intent)) emit("stopped:user")
                stopCore()
            }
            // Always-on VPN (boot, or toggled in system settings) starts us
            // with SERVICE_INTERFACE and no config: restore the last session.
            VpnService.SERVICE_INTERFACE, null -> {
                if (commandServer != null || tunReady) return START_NOT_STICKY
                val restored = runCatching { VpnCoreControl.startLast(this) }
                    .onFailure { DiagLog.e(TAG, "always-on restore failed: ${it.message}") }
                    .getOrDefault(false)
                DiagLog.i(TAG, "always-on start: restored=$restored")
                if (!restored) stopSelf(startId)
            }
            ACTION_UPDATE_NOTIF -> {
                if (!tunReady && commandServer == null) {
                    DiagLog.i(TAG, "UPDATE_NOTIF ignored (sing-box not running)")
                    stopSelf()
                } else {
                    notif.applyFrom(intent, this)
                    pushNotif()
                }
            }
        }
        return START_NOT_STICKY
    }

    private fun startCore(config: String, coreId: String = "singbox") {
        emit("connecting")
        tunReady = false
        protectOkCount = 0
        protectFailCount = 0
        startFg()
        // A Service shares the process main thread with the Flutter platform
        // channel, so parsing a 100 KB config here stalled every pending
        // platform reply. Everything below only feeds the worker.
        executor.execute {
            verboseLibbox = ThujiaMeta.verboseLibbox(config)
            hevLogLevel = ThujiaMeta.hevLogLevel(config)
            hevAuth = LocalProxyAuth.fromConfig(config)
            blockOnDrop = parseTunMeta(config).blockOnDrop
            DiagLog.writeHeader(
                this,
                mapOf(
                    "event" to "startCore",
                    "coreId" to coreId,
                    "configBytes" to config.length.toString(),
                    "title" to notif.title,
                    "path" to if (usesHevSocks(config)) "hev+socks" else "libbox-tun",
                    "trace" to ThujiaMeta.trace(config).toString(),
                    "logVerbose" to verboseLibbox.toString(),
                ),
            )
            val preview = config
                .replace(
                    Regex("\"profile_json\"\\s*:\\s*\"(?:[^\"\\\\]|\\\\.)*\""),
                    "\"profile_json\":\"***\"",
                )
                .replace(
                    Regex("\"(password|uuid|private_key|psk|pre_shared_key|auth_str|auth|token|username|short_id)\"\\s*:\\s*\"[^\"]*\""),
                    "\"$1\":\"***\"",
                )
            DiagLog.i(TAG, "config preview=${preview.take(800)}")
            rememberProxyOutbound(config)
            try {
                if (commandServer != null || tunFd != null) {
                    DiagLog.w(
                        TAG,
                        "live TUN/libbox present — close first " +
                            "(do not startOrReloadService on a live fd)",
                    )
                    closeCore()
                    try {
                        Thread.sleep(400)
                    } catch (_: InterruptedException) {
                    }
                }
                tunReady = false
                ensureSetup()
                DiagLog.i(TAG, "libbox setup ok, starting CommandServer")
                val server = commandServer ?: CommandServer(this, this).also {
                    it.start()
                    commandServer = it
                }
                val bypass = parseBypass(config)
                val override = OverrideOptions().apply {
                    autoRedirect = false
                    if (bypass.mode == "include" && bypass.packages.isNotEmpty()) {
                        includePackage = StringList(bypass.packages)
                        excludePackage = StringList(emptyList())
                        DiagLog.i(TAG, "startService includePackage=${bypass.packages.size}")
                    } else {
                        includePackage = StringList(emptyList())
                        val extra =
                            if (bypass.mode == "exclude") bypass.packages else emptyList()
                        val pkgs = (listOf(packageName) + extra).distinct()
                        excludePackage = StringList(pkgs)
                        DiagLog.i(TAG, "startService excludePackage=$pkgs (fresh, not reload)")
                    }
                }
                if (usesHevSocks(config)) {
                    startHevSocks(server, config, override)
                } else {
                    DiagLog.i(TAG, "startService libbox-tun")
                    server.startOrReloadService(stripThujiaMeta(config), override)
                    if (!tunReady) {
                        DiagLog.e(TAG, "TUN not established after startOrReloadService")
                        emit("error:TUN not established")
                        closeCore()
                        main.post {
                            stopFg()
                            stopSelf()
                        }
                        return@execute
                    }
                }
                DiagLog.i(TAG, "service connected, tunReady=true")
                emit("connected")
                main.post { markConnected() }
            } catch (t: Throwable) {
                DiagLog.e(TAG, "start failed: ${t.message}")
                Log.e(TAG, "start failed", t)
                emit("error:${t.message ?: t.javaClass.simpleName}")
                closeCore()
                main.post {
                    stopFg()
                    stopSelf()
                }
            }
        }
    }

    private fun stopCore() {
        DiagLog.i(TAG, "stopCore")
        emit("disconnected")
        executor.execute {
            closeCore()
            main.post {
                stopFg()
                stopSelf()
            }
        }
    }

    private fun closeCore() {
        tunReady = false
        proxyDeadEmitted = false
        proxyRefusedCount = 0
        stopHev()
        unbindUpstream()
        runCatching { commandServer?.closeService() }
        runCatching { commandServer?.close() }
        commandServer = null
        runCatching { tunFd?.close() }
        tunFd = null
        stopNetworkMonitor()
    }

    private fun usesHevSocks(config: String): Boolean {
        return runCatching {
            JSONObject(config).optString("_thujia_path") == "hev+socks"
        }.getOrDefault(false)
    }

    private fun stripThujiaMeta(config: String): String {
        return runCatching { ThujiaMeta.stripClientKeysSafe(config) }
            .getOrElse { t ->
                DiagLog.e(TAG, "stripThujiaMeta failed: ${t.message}")
                throw IllegalArgumentException("invalid VPN config JSON", t)
            }
    }

    private fun upstreamNetwork(cm: ConnectivityManager): Network? {
        return PhysicalNetwork.best(cm)
    }

    /**
     * Follows the default network. A one-shot bind at start left libbox
     * talking to a dead network once mobile data was re-created (phone call
     * on 2G/3G, dual-SIM data switch, Wi-Fi -> LTE): no internet until the
     * user reconnected by hand.
     */
    private val upstream by lazy { UpstreamFollower(this, TAG) }

    private fun unbindUpstream() {
        upstream.stop()
        val cm = getSystemService(ConnectivityManager::class.java) ?: return
        runCatching { cm.bindProcessToNetwork(null) }
    }

    private data class BypassSpec(val mode: String, val packages: List<String>)
    private data class TunMeta(val mtu: Int, val blockOnDrop: Boolean)

    private fun parseBypass(config: String): BypassSpec {
        return runCatching {
            val meta = JSONObject(config).optJSONObject("_thujia_bypass")
                ?: return BypassSpec("off", emptyList())
            val mode = meta.optString("mode", "off")
            val pkgs = meta.optJSONArray("packages") ?: return BypassSpec(mode, emptyList())
            val list = buildList {
                for (i in 0 until pkgs.length()) {
                    val p = pkgs.optString(i)
                    if (p.isNotBlank()) add(p)
                }
            }
            BypassSpec(mode, list)
        }.getOrDefault(BypassSpec("off", emptyList()))
    }

    private fun parseTunMeta(config: String): TunMeta {
        return runCatching {
            val meta = JSONObject(config).optJSONObject("_thujia_tun")
            val mtu = meta?.optInt("mtu", 1420) ?: 1420
            TunMeta(
                mtu.coerceIn(576, 9000),
                meta?.optBoolean("block_on_drop", false) ?: false,
            )
        }.getOrDefault(TunMeta(1420, false))
    }

    private fun rememberProxyOutbound(config: String) {
        proxyRefusedCount = 0
        proxyDeadEmitted = false
        proxyServer = ""
        proxyPort = 0
        runCatching {
            val root = JSONObject(config)
            val outs = root.optJSONArray("outbounds") ?: return
            for (i in 0 until outs.length()) {
                val ob = outs.optJSONObject(i) ?: continue
                val tag = ob.optString("tag")
                val type = ob.optString("type")
                if (type == "direct" || type == "block" || type == "dns" || type == "selector") {
                    continue
                }
                if (tag != "proxy" && i > 0) continue
                val server = ob.optString("server").trim()
                val port = ob.optInt("server_port", 0)
                if (server.isNotEmpty() && port > 0) {
                    if (server == "127.0.0.1" ||
                        server == "::1" ||
                        server == "localhost"
                    ) {
                        DiagLog.i(
                            TAG,
                            "outbound proxy=$server:$port type=$type (loopback wrap)",
                        )
                        return
                    }
                    proxyServer = server
                    proxyPort = port
                    DiagLog.i(TAG, "outbound proxy=$server:$port type=$type")
                    return
                }
            }
        }
    }

    private fun tunMtu(requested: Int): Int {
        var mtu = requested.coerceIn(1280, 9000)
        if (isCellularOrExpensive() && mtu > 1420) {
            DiagLog.i(TAG, "cellular MTU cap $mtu -> 1420")
            mtu = 1420
        }
        return mtu
    }

    private fun isCellularOrExpensive(): Boolean {
        if (defaultIsCellular || defaultIsExpensive) return true
        val cm = getSystemService(ConnectivityManager::class.java) ?: return false
        val net = upstreamNetwork(cm) ?: return false
        val caps = cm.getNetworkCapabilities(net) ?: return false
        return caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) ||
            !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
    }

    private fun noteProxyRefused(line: String) {
        if (proxyDeadEmitted) return
        if (!line.contains("connection refused", ignoreCase = true)) return
        if (line.contains("report handshake success", ignoreCase = true)) return
        val portHit = proxyPort > 0 &&
            (line.contains(":$proxyPort:") || line.contains(":$proxyPort "))
        val hostHit = proxyServer.isNotEmpty() &&
            line.contains(proxyServer, ignoreCase = true)
        if (!portHit && !hostHit) return
        val now = SystemClock.elapsedRealtime()
        if (now - proxyRefusedAt > 5_000L) proxyRefusedCount = 0
        proxyRefusedAt = now
        proxyRefusedCount++
        if (proxyRefusedCount < 8) return
        proxyDeadEmitted = true
        DiagLog.e(
            TAG,
            "proxy $proxyServer:$proxyPort connection refused x$proxyRefusedCount",
        )
        main.post {
            emit("error:proxy connection refused")
            stopCore()
        }
    }

    private fun startHevSocks(
        server: CommandServer,
        config: String,
        override: OverrideOptions,
    ) {
        upstream.start()
        val socksConfig = stripThujiaMeta(config)
        DiagLog.i(
            TAG,
            "path=hev+socks socks=$HEV_SOCKS_PORT excludePackage=$packageName",
        )
        server.startOrReloadService(socksConfig, override)

        val bypass = parseBypass(config)
        val tunMeta = parseTunMeta(config)
        val builder = Builder()
            .setSession(notif.title)
            .setMtu(tunMtu(tunMeta.mtu))
            .setBlocking(tunMeta.blockOnDrop)
            .addAddress(TUN_IPV4, TUN_PREFIX)
            .addRoute("0.0.0.0", 0)
            .addDnsServer("1.1.1.1")
            .addDnsServer("8.8.8.8")
        TunBuilderSupport.addIpv6Catchall(builder, TAG)
        TunBuilderSupport.applyPerApp(builder, packageName, bypass.mode, bypass.packages, TAG)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            builder.setMetered(false)
        }

        val pfd = establishOnMain(builder)
            ?: throw IllegalStateException("VpnService.establish() returned null")
        runCatching { tunFd?.close() }
        tunFd = pfd
        tunReady = true
        DiagLog.i(
            TAG,
            "TUN fd=${pfd.fd} ipv4=$TUN_IPV4 mtu=${tunMeta.mtu} bypass=${bypass.mode}/${bypass.packages.size}",
        )
        startHev(pfd.fd, tunMeta.mtu)
        DiagLog.i(
            TAG,
            "hev start ok → socks 127.0.0.1:$HEV_SOCKS_PORT udp=udp stack=86016",
        )
        defaultNetwork?.let { runCatching { setUnderlyingNetworks(arrayOf(it)) } }
    }

    private fun startHev(tunFd: Int, mtu: Int) {
        runCatching { System.loadLibrary("hev-socks5-tunnel") }
            .onFailure { DiagLog.w(TAG, "loadLibrary hev: ${it.message}") }
        val yaml = buildString {
            appendLine("tunnel:")
            appendLine("  mtu: $mtu")
            appendLine("  ipv4: $TUN_IPV4")
            appendLine("  ipv6: \'${TunBuilderSupport.TUN_IPV6}\'")
            appendLine("socks5:")
            appendLine("  port: $HEV_SOCKS_PORT")
            appendLine("  address: 127.0.0.1")
            appendLine("  udp: 'udp'")
            append(LocalProxyAuth.hevYamlLines(hevAuth))
            appendLine("misc:")
            appendLine("  task-stack-size: 86016")
            appendLine("  tcp-buffer-size: 65536")
            appendLine("  connect-timeout: 5000")
            appendLine("  tcp-read-write-timeout: 300000")
            appendLine("  udp-read-write-timeout: 60000")
            appendLine("  log-level: $hevLogLevel")
        }
        val cfg = File(filesDir, "hev-socks5-tunnel-singbox.yaml")
        cfg.writeText(yaml)
        DiagLog.i(TAG, "hev yaml=${cfg.absolutePath} mtu=$mtu log=$hevLogLevel")
        TProxyService.TProxyStartService(cfg.absolutePath, tunFd)
        hevRunning = true
    }

    private fun stopHev() {
        if (!hevRunning) return
        runCatching { TProxyService.TProxyStopService() }
            .onFailure { DiagLog.w(TAG, "hev stop: ${it.message}") }
        hevRunning = false
    }

    private fun ensureSetup() {
        if (setupDone) return
        synchronized(setupLock) {
            if (setupDone) return
            val base = filesDir
            val work = File(base, "singbox").apply { mkdirs() }
            val temp = File(cacheDir, "singbox").apply { mkdirs() }
            Libbox.setup(
                SetupOptions().apply {
                    basePath = base.absolutePath
                    workingPath = work.absolutePath
                    tempPath = temp.absolutePath
                    fixAndroidStack = true
                    logMaxLines = 2000
                    // Debug-only: extra libbox diagnostics stay out of release builds.
                    debug = (applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0
                },
            )
            setupDone = true
        }
    }

    private fun emit(value: String) {
        status = value
        VpnStatusStore.write(this, value)
        main.post {
            runCatching { statusSink?.success(value) }
        }
    }

    private fun ensureNotif() {
        if (!::notif.isInitialized) notif = VpnNotifications.defaults(this)
    }

    private fun pushNotif() {
        ensureNotif()
        VpnNotifications.startForeground(this, NOTIFICATION_ID, notif, stopPi)
    }

    private fun startFg() {
        pushNotif()
    }

    /** Started via startForegroundService: Android 12+ kills the app if we
     *  stop without ever calling startForeground, so promote, then stop. */
    private fun abortStart() {
        runCatching { pushNotif() }
        stopFg()
        stopSelf()
    }

    private fun markConnected() {
        ensureNotif()
        if (notif.connectedAtMs == 0L) {
            notif.connectedAtMs = System.currentTimeMillis()
        }
        val connecting = getString(R.string.notif_connecting)
        if (notif.text.isBlank() || notif.text == connecting) {
            notif.text = getString(R.string.notif_connected)
        }
        pushNotif()
    }

    private fun stopFg() {
        VpnNotifications.stopForeground(this)
    }

    override fun onDestroy() {
        closeCore()
        // The service is gone; its single worker thread must not keep this
        // instance (and its views/context) alive across reconnects.
        runCatching { executor.shutdownNow() }
        super.onDestroy()
    }

    override fun onRevoke() {
        // Another VPN took over or the user revoked us in settings.
        emit("stopped:revoked")
        stopCore()
    }

    // CommandServerHandler
    override fun serviceStop() = stopCore()
    override fun serviceReload() {}
    override fun getSystemProxyStatus(): SystemProxyStatus =
        SystemProxyStatus().apply {
            available = false
            enabled = false
        }
    override fun setSystemProxyEnabled(enabled: Boolean) {}
    override fun writeDebugMessage(message: String?) {
        val m = message ?: return
        val hot = m.contains("inbound connection", ignoreCase = true) ||
            m.contains("inbound packet", ignoreCase = true) ||
            m.contains("outbound connection to", ignoreCase = true) ||
            m.contains("outbound packet connection to", ignoreCase = true) ||
            m.contains("dns: exchanged", ignoreCase = true) ||
            m.contains("connection: open connection to", ignoreCase = true) ||
            m.contains("connection: connection download finished", ignoreCase = true) ||
            m.contains("connection closed:", ignoreCase = true) ||
            m.contains("] error:", ignoreCase = true) ||
            m.contains("connection refused", ignoreCase = true)
        noteProxyRefused(m)
        if (verboseLibbox || hot) {
            DiagLog.i("libbox", m)
        } else {
            DiagLog.d("libbox", m)
        }
    }

    // PlatformInterface
    override fun usePlatformAutoDetectInterfaceControl(): Boolean = true

    private var protectOkCount = 0
    private var protectFailCount = 0

    override fun autoDetectInterfaceControl(fd: Int) {
        val ok = protect(fd)
        if (ok) {
            protectOkCount++
            // Info for first dials so shared diag exports show bootstrap path.
            if (protectOkCount <= 10 || protectOkCount % 50 == 0) {
                DiagLog.i(TAG, "protect(fd=$fd) ok count=$protectOkCount")
            }
        } else {
            protectFailCount++
            DiagLog.w(TAG, "protect(fd=$fd) FAILED count=$protectFailCount")
        }
    }

    override fun openTun(options: TunOptions): Int {
        val mtu = tunMtu(options.mtu)
        DiagLog.i(TAG, "openTun mtu=$mtu autoRoute=${options.autoRoute}")
        val addrs = mutableListOf<String>()
        val routes = mutableListOf<String>()
        val dnsServers = mutableListOf<String>()
        val includePkgs = mutableListOf<String>()
        val excludePkgs = mutableListOf<String>()

        val builder = Builder()
            .setSession(notif.title)
            .setMtu(mtu)
            .setBlocking(blockOnDrop)

        options.inet4Address.forEachPrefix {
            builder.addAddress(it.address(), it.prefix())
            addrs.add("${it.address()}/${it.prefix()}")
        }
        var hasV6Addr = false
        options.inet6Address.forEachPrefix {
            builder.addAddress(it.address(), it.prefix())
            addrs.add("${it.address()}/${it.prefix()}")
            hasV6Addr = true
        }

        if (options.autoRoute) {
            var hasV4 = false
            options.inet4RouteAddress.forEachPrefix {
                builder.addRoute(it.address(), it.prefix())
                routes.add("${it.address()}/${it.prefix()}")
                hasV4 = true
            }
            if (!hasV4) {
                builder.addRoute("0.0.0.0", 0)
                routes.add("0.0.0.0/0")
            }
            options.inet6RouteAddress.forEachPrefix {
                builder.addRoute(it.address(), it.prefix())
                routes.add("${it.address()}/${it.prefix()}")
            }
            if (!hasV6Addr) {
                DiagLog.i(TAG, "v4-only TUN (no fake IPv6 / ::/0)")
            }
        }

        var hasDns = false
        try {
            options.dnsServerAddress?.forEachString { d ->
                if (d.isNotBlank()) {
                    builder.addDnsServer(d)
                    dnsServers.add(d)
                    hasDns = true
                }
            }
        } catch (t: Throwable) {
            DiagLog.w(TAG, "dnsServerAddress read failed: ${t.message}")
        }
        if (!hasDns) {
            builder.addDnsServer("8.8.8.8")
            builder.addDnsServer("1.1.1.1")
            dnsServers.addAll(listOf("8.8.8.8", "1.1.1.1"))
            DiagLog.i(TAG, "using fallback DNS")
        }

        var included = false
        options.includePackage.forEachString {
            runCatching {
                builder.addAllowedApplication(it)
                includePkgs.add(it)
                included = true
            }
        }
        if (!included) {
            var ownPackageExcluded = false
            options.excludePackage.forEachString {
                runCatching {
                    builder.addDisallowedApplication(it)
                    excludePkgs.add(it)
                    if (it == packageName) ownPackageExcluded = true
                }
            }
            if (!ownPackageExcluded) {
                runCatching {
                    builder.addDisallowedApplication(packageName)
                    excludePkgs.add(packageName)
                }
            }
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            builder.setMetered(false)
        }

        DiagLog.i(TAG, "TUN addrs=$addrs")
        DiagLog.i(TAG, "TUN routes=$routes")
        DiagLog.i(TAG, "TUN dns=$dnsServers")
        DiagLog.i(TAG, "TUN include=$includePkgs exclude=$excludePkgs")

        val pfd = establishOnMain(builder)
            ?: throw IllegalStateException("VpnService.establish() returned null")
        runCatching { tunFd?.close() }
        tunFd = pfd
        tunReady = true
        DiagLog.i(TAG, "TUN established fd=${pfd.fd}")
        defaultNetwork?.let { runCatching { setUnderlyingNetworks(arrayOf(it)) } }
        return pfd.fd
    }

    private fun establishOnMain(builder: Builder): ParcelFileDescriptor? {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            return builder.establish()
        }
        val latch = CountDownLatch(1)
        var result: ParcelFileDescriptor? = null
        var error: Throwable? = null
        main.post {
            try {
                result = builder.establish()
            } catch (t: Throwable) {
                error = t
            } finally {
                latch.countDown()
            }
        }
        if (!latch.await(15, TimeUnit.SECONDS)) {
            throw IllegalStateException("VpnService.establish() timed out on main thread")
        }
        error?.let { throw it }
        return result
    }

    override fun findConnectionOwner(
        ipProtocol: Int,
        sourceAddress: String,
        sourcePort: Int,
        destinationAddress: String,
        destinationPort: Int,
    ): ConnectionOwner {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            throw UnsupportedOperationException("requires API 29+")
        }
        val cm = getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager
        val uid = cm.getConnectionOwnerUid(
            ipProtocol,
            InetSocketAddress(sourceAddress, sourcePort),
            InetSocketAddress(destinationAddress, destinationPort),
        )
        if (uid == Process.INVALID_UID) throw IllegalStateException("connection owner not found")
        val packages = packageManager.getPackagesForUid(uid)?.toList().orEmpty()
        if (appAnalysisEnabled) packages.firstOrNull()?.let { name ->
            appConnections.computeIfAbsent(name) { java.util.concurrent.atomic.AtomicInteger() }.incrementAndGet()
        }
        return ConnectionOwner().apply {
            userId = uid
            userName = packages.firstOrNull().orEmpty()
            setAndroidPackageNames(StringList(packages))
        }
    }

    override fun startDefaultInterfaceMonitor(listener: InterfaceUpdateListener) {
        val cm = getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                publishDefault(cm, network, listener)
            }

            override fun onCapabilitiesChanged(network: Network, networkCapabilities: NetworkCapabilities) {
                publishDefault(cm, network, listener)
            }

            override fun onLost(network: Network) {
                if (network != defaultNetwork) return
                defaultNetwork = null
                // Hand over to whatever is default now instead of telling
                // sing-box there is no network at all.
                val next = cm.activeNetwork?.takeIf { it != network }
                if (next != null && publishDefault(cm, next, listener)) return
                listener.updateDefaultInterface("", -1, false, false)
                runCatching { setUnderlyingNetworks(null) }
            }
        }
        networkCallback = cb
        val request = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_RESTRICTED)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            cm.registerBestMatchingNetworkCallback(request, cb, main)
        } else {
            // Android 8–11: registerNetworkCallback reported every network
            // (Wi-Fi and mobile both up) and the last event won, so sing-box
            // flapped between interfaces. Follow the default network only.
            cm.registerDefaultNetworkCallback(cb, main)
        }
        cm.activeNetwork?.let { publishDefault(cm, it, listener) }
    }

    private fun publishDefault(
        cm: ConnectivityManager,
        network: Network,
        listener: InterfaceUpdateListener,
    ): Boolean {
        val caps = cm.getNetworkCapabilities(network) ?: return false
        if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) return false
        val lp = cm.getLinkProperties(network) ?: return false
        val name = lp.interfaceName ?: return false
        val nif = java.net.NetworkInterface.getByName(name) ?: return false
        defaultNetwork = network
        runCatching { setUnderlyingNetworks(arrayOf(network)) }
        defaultIsCellular = caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)
        defaultIsExpensive = !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
        val expensive = defaultIsExpensive
        val constrained =
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
                !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_CONGESTED)
        listener.updateDefaultInterface(name, nif.index, expensive, constrained)
        return true
    }

    override fun closeDefaultInterfaceMonitor(listener: InterfaceUpdateListener) {
        stopNetworkMonitor()
    }

    private fun stopNetworkMonitor() {
        networkCallback?.let {
            runCatching {
                (getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager)
                    .unregisterNetworkCallback(it)
            }
        }
        networkCallback = null
    }

    override fun getInterfaces(): NetworkInterfaceIterator {
        val cm = getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager
        val items = ArrayList<LibboxNetworkInterface>()
        val systemIfaces = java.net.NetworkInterface.getNetworkInterfaces()?.toList().orEmpty()
        for (network in cm.allNetworks) {
            val lp = cm.getLinkProperties(network) ?: continue
            val caps = cm.getNetworkCapabilities(network) ?: continue
            if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) continue
            val name = lp.interfaceName ?: continue
            val nif = systemIfaces.find { it.name == name } ?: continue
            val item = LibboxNetworkInterface()
            item.name = name
            item.index = nif.index
            runCatching { item.mtu = nif.mtu }
            item.addresses = StringList(
                nif.interfaceAddresses.mapNotNull { ia ->
                    val host = ia.address?.hostAddress?.substringBefore('%') ?: return@mapNotNull null
                    "$host/${ia.networkPrefixLength}"
                },
            )
            item.dnsServer = StringList(lp.dnsServers.mapNotNull { it.hostAddress })
            item.type = when {
                caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> Libbox.InterfaceTypeWIFI
                caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> Libbox.InterfaceTypeCellular
                caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> Libbox.InterfaceTypeEthernet
                else -> Libbox.InterfaceTypeOther
            }
            var flags = 0
            if (caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) {
                flags = flags or OsConstants.IFF_UP or OsConstants.IFF_RUNNING
            }
            if (nif.isLoopback) flags = flags or OsConstants.IFF_LOOPBACK
            if (nif.isPointToPoint) flags = flags or OsConstants.IFF_POINTOPOINT
            if (nif.supportsMulticast()) flags = flags or OsConstants.IFF_MULTICAST
            item.flags = flags
            item.metered = !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
            items.add(item)
        }
        return InterfaceList(items)
    }

    override fun underNetworkExtension(): Boolean = false
    override fun includeAllNetworks(): Boolean = false
    override fun clearDNSCache() {}
    override fun readWIFIState(): WIFIState? = null
    override fun localDNSTransport(): LocalDNSTransport? = null
    override fun sendNotification(notification: LibboxNotification?) {}

    private fun io.nekohasekai.libbox.RoutePrefixIterator.forEachPrefix(
        block: (io.nekohasekai.libbox.RoutePrefix) -> Unit,
    ) {
        while (hasNext()) block(next())
    }

    private fun StringIterator.forEachString(block: (String) -> Unit) {
        while (hasNext()) block(next())
    }

    private class InterfaceList(
        private val values: List<LibboxNetworkInterface>,
    ) : NetworkInterfaceIterator {
        private var index = 0
        override fun hasNext(): Boolean = index < values.size
        override fun next(): LibboxNetworkInterface = values[index++]
    }
}
