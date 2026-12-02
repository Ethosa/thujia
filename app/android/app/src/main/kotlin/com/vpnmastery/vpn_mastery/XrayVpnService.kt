package com.vpnmastery.vpn_mastery

import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.util.Log
import io.flutter.plugin.common.EventChannel
import org.amnezia.awg.hevtunnel.TProxyService
import org.json.JSONObject
import java.io.File
import java.nio.charset.StandardCharsets
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

/**
 * Xray VPN in isolated process `:xray`.
 *
 * Path (v2rayNG-style): VpnService TUN → hevtunnel → 127.0.0.1:10808 SOCKS →
 * libXray. Native Xray TUN inbound is avoided (ClassLoader / protect issues).
 *
 * libXray and libbox each embed a Go runtime — they must not share a
 * ClassLoader. Bindings load from assets/libxray.dex. On STOP we kill this
 * process so the next START does not hit "already opened by ClassLoader".
 */
class XrayVpnService : VpnService() {
    companion object {
        const val ACTION_START = "com.vpnmastery.vpn_mastery.XRAY_START"
        const val ACTION_STOP = "com.vpnmastery.vpn_mastery.XRAY_STOP"
        const val ACTION_UPDATE_NOTIF = "com.vpnmastery.vpn_mastery.XRAY_UPDATE_NOTIF"
        const val EXTRA_CONFIG = "config"
        const val EXTRA_TITLE = "title"
        const val EXTRA_TEXT = "text"
        const val EXTRA_STOP = "stopLabel"
        const val EXTRA_PING_MS = "pingMs"

        private const val TAG = "XrayVpn"
        private const val NOTIFICATION_ID = VpnNotifications.XRAY
        private const val STATUS_ACTION = "com.vpnmastery.vpn_mastery.STATUS"
        private const val SOCKS_PORT = 10808
        // v2rayNG: TUN address is 172.19.0.1/30, hev yaml ipv4 matches.
        private const val TUN_IPV4 = "172.19.0.1"
        private const val TUN_PREFIX = 30

        /// Trace logging can write faster than the 64 KB / 400 ms tail drains
        /// it. Without a ceiling the file fills internal storage on long runs.
        private const val MAX_LOG_FILE_BYTES = 8L * 1024 * 1024

        @JvmStatic
        @Volatile
        var statusSink: EventChannel.EventSink? = null

        @Volatile
        private var status: String = "disconnected"

        // Process-wide cache: after libgojni.so is loaded once, a second
        // DexClassLoader in a new service instance fails with
        // "Shared library ... already opened by ClassLoader".
        @Volatile
        private var cachedLoaded: LibXraySupport.Loaded? = null

        @JvmStatic
        fun currentStatus(): String = status

        /** Best-effort Xray-core version for About (reads asset, no native load). */
        @JvmStatic
        fun bundledXrayVersion(context: android.content.Context): String {
            return runCatching {
                context.assets.open("xray_core_version.txt").bufferedReader().use {
                    it.readText().trim()
                }
            }.getOrNull()?.takeIf { it.isNotEmpty() } ?: "bundled"
        }
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "vpn-mastery-xray")
    }

    private var tunPfd: ParcelFileDescriptor? = null
    private lateinit var notif: VpnNotifications.Payload
    private val stopPi by lazy {
        VpnNotifications.stopIntent(this, XrayVpnService::class.java, ACTION_STOP)
    }
    @Volatile
    private var coreRunning = false
    @Volatile
    private var hevRunning = false
    @Volatile
    private var hevLogLevel = "warn"
    @Volatile private var hevAuth: LocalProxyAuth? = null
    private val protectOk = AtomicInteger(0)
    private val protectFail = AtomicInteger(0)
    /** Bumps on every START/STOP so a stale executor job cannot touch a newer TUN. */
    @Volatile
    private var sessionGen = 0

    private var xrayLoaded: LibXraySupport.Loaded? = null
    @Volatile
    private var accessTailRunning = false
    private var accessTailThread: Thread? = null

    override fun onCreate() {
        super.onCreate()
        notif = VpnNotifications.defaults(this)
        DiagLog.init(this)
        // Go copies environ at init — bind .dat dir before DexClassLoader.
        LibXraySupport.prepare(this)
        DiagLog.i(TAG, "onCreate pid=${android.os.Process.myPid()}")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        DiagLog.init(this)
        when (intent?.action) {
            ACTION_START -> {
                notif.applyFrom(intent, this)
                val config = intent.getStringExtra(EXTRA_CONFIG)
                if (config.isNullOrBlank()) {
                    emit("error:missing config")
                    stopSelf()
                } else {
                    startXray(config)
                }
            }
            ACTION_STOP -> {
                if (VpnNotifications.isUserStop(intent)) emit("stopped:user")
                stopXray()
            }
            ACTION_UPDATE_NOTIF -> {
                // Don't promote a cold process into a second/third FGS tray icon.
                if (!coreRunning) {
                    DiagLog.i(TAG, "UPDATE_NOTIF ignored (core not running)")
                    stopSelf()
                } else {
                    notif.applyFrom(intent, this)
                    pushNotif()
                }
            }
        }
        return START_NOT_STICKY
    }

    private fun ensureLibXray(): LibXraySupport.Loaded {
        xrayLoaded?.let { return it }
        cachedLoaded?.let {
            xrayLoaded = it
            return it
        }
        val loaded = LibXraySupport.load(this)
        xrayLoaded = loaded
        cachedLoaded = loaded
        return loaded
    }

    /**
     * v2rayNG path: libXray SOCKS on 127.0.0.1:10808, VpnService TUN → hevtunnel → SOCKS.
     * Native Xray TUN inbound is avoided (ClassLoader / protect issues).
     */
    private fun startXray(config: String) {
        val gen = ++sessionGen
        emit("connecting")
        hevLogLevel = ThujiaMeta.hevLogLevel(config)
        hevAuth = LocalProxyAuth.fromConfig(config)
        DiagLog.writeHeader(
            this,
            mapOf(
                "event" to "startXray",
                "coreId" to "xray",
                "path" to "hev+socks",
                "socksPort" to SOCKS_PORT.toString(),
                "configBytes" to config.length.toString(),
                "process" to ":xray",
                "sessionGen" to gen.toString(),
            ),
        )
        DiagLog.i(
            TAG,
            "config preview=${config.take(800).replace(
                Regex("\"(password|id|uuid|publicKey|public_key)\"\\s*:\\s*\"[^\"]*\""),
                "\"$1\":\"***\"",
            )}",
        )
        startFg()
        executor.execute {
            try {
                closeCore()
                if (gen != sessionGen) {
                    DiagLog.i(TAG, "start aborted stale gen=$gen current=$sessionGen")
                    return@execute
                }

                protectOk.set(0)
                protectFail.set(0)

                val datDir = LibXraySupport.prepare(this)
                val loaded = ensureLibXray()
                LibXraySupport.bindGoEnv(this, loaded, datDir)
                if (gen != sessionGen) {
                    DiagLog.i(TAG, "start aborted after lib init gen=$gen")
                    return@execute
                }

                val socksConfig = injectAccessLog(stripBypassMeta(config))
                DiagLog.i(TAG, "runXray socks inbound 127.0.0.1:$SOCKS_PORT")
                LibXraySupport.startLoop(loaded, socksConfig, { msg ->
                    DiagLog.i(TAG, "xray status $msg")
                })
                if (gen != sessionGen) {
                    DiagLog.i(TAG, "start aborted after runXray gen=$gen")
                    closeCore()
                    return@execute
                }
                coreRunning = true
                startAccessLogTail(config)

                val bypass = parseBypass(config)
                val tunMeta = parseTunMeta(config)
                val builder = Builder()
                    .setSession(notif.title)
                    .setMtu(tunMeta.mtu)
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
                if (gen != sessionGen) {
                    DiagLog.i(TAG, "start aborted after establish gen=$gen")
                    runCatching { pfd.close() }
                    closeCore()
                    return@execute
                }
                tunPfd = pfd
                val fd = pfd.fd
                DiagLog.i(
                    TAG,
                    "TUN fd=$fd ipv4=$TUN_IPV4 mtu=${tunMeta.mtu} bypass=${bypass.mode}/${bypass.packages.size} gen=$gen",
                )
                startHev(fd, tunMeta.mtu)
                upstream.start()
                DiagLog.i(
                    TAG,
                    "hev start ok → socks 127.0.0.1:$SOCKS_PORT " +
                        "udp=udp stack=86016 tunDns=1.1.1.1,8.8.8.8 via SOCKS",
                )

                emit("connected")
                mainHandler.post { markConnected() }
            } catch (t: Throwable) {
                if (gen != sessionGen) {
                    DiagLog.i(TAG, "start error ignored stale gen=$gen: ${t.message}")
                    return@execute
                }
                DiagLog.e(TAG, "start failed", t)
                Log.e(TAG, "start failed", t)
                emit("error:${t.message ?: t.javaClass.simpleName}")
                closeCore()
                mainHandler.post {
                    stopFg()
                    stopSelf()
                }
            }
        }
    }

    private fun startHev(tunFd: Int, mtu: Int) {
        runCatching { System.loadLibrary("hev-socks5-tunnel") }
            .onFailure { DiagLog.w(TAG, "loadLibrary hev: ${it.message}") }
        // v2rayNG TProxyService.buildConfig() + hev default stack (86016).
        val yaml = buildString {
            appendLine("tunnel:")
            appendLine("  mtu: $mtu")
            appendLine("  ipv4: $TUN_IPV4")
            appendLine("  ipv6: \'${TunBuilderSupport.TUN_IPV6}\'")
            appendLine("socks5:")
            appendLine("  port: $SOCKS_PORT")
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
        val cfg = File(filesDir, "hev-socks5-tunnel.yaml")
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

    private fun accessLogFile(): File = File(filesDir, "xray_access.log")

    private fun errorLogFile(): File = File(filesDir, "xray_error.log")

    /**
     * File access/error logs + DiagLog tail are only for verbose/debug sessions.
     * Always-on tail was flooding the shared diag ring (file lock per line) and
     * stalling the UI whenever Xray loglevel was info/debug.
     */
    private fun injectAccessLog(config: String): String {
        return runCatching {
            val root = JSONObject(config)
            val log = root.optJSONObject("log") ?: JSONObject().also {
                root.put("log", it)
            }
            val verbose = ThujiaMeta.verboseLibbox(config) || ThujiaMeta.trace(config)
            if (verbose) {
                val accessPath = accessLogFile().absolutePath
                val errorPath = errorLogFile().absolutePath
                runCatching { accessLogFile().writeText("") }
                runCatching { errorLogFile().writeText("") }
                log.put("access", accessPath)
                log.put("error", errorPath)
                DiagLog.i(TAG, "xray access log=$accessPath")
                DiagLog.i(TAG, "xray error log=$errorPath")
            } else {
                log.remove("access")
                log.remove("error")
                // Clamp chatty levels — "info" still emits per-connection noise.
                val level = log.optString("loglevel", "warning")
                if (level.equals("debug", true) ||
                    level.equals("info", true) ||
                    level.equals("none", true) ||
                    level.isBlank()
                ) {
                    log.put("loglevel", "warning")
                }
            }
            root.toString()
        }.getOrDefault(config)
    }

    private fun startAccessLogTail(config: String) {
        stopAccessLogTail()
        val verbose = ThujiaMeta.verboseLibbox(config) || ThujiaMeta.trace(config)
        if (!verbose) {
            DiagLog.i(TAG, "xray file log tail skipped (quiet mode)")
            return
        }
        accessTailRunning = true
        val access = accessLogFile()
        val error = errorLogFile()
        val thread = Thread({
            var accessPos = 0L
            var errorPos = 0L
            while (accessTailRunning && !Thread.currentThread().isInterrupted) {
                try {
                    accessPos = drainLogFile(access, accessPos, "xray-access")
                    errorPos = drainLogFile(error, errorPos, "xray-error")
                    Thread.sleep(400)
                } catch (_: InterruptedException) {
                    break
                } catch (t: Throwable) {
                    DiagLog.w(TAG, "access tail: ${t.message}")
                    try { Thread.sleep(800) } catch (_: InterruptedException) { break }
                }
            }
        }, "xray-access-tail")
        accessTailThread = thread
        thread.isDaemon = true
        thread.start()
    }

    private fun drainLogFile(file: File, pos: Long, tag: String): Long {
        if (!file.exists()) return pos
        if (file.length() > MAX_LOG_FILE_BYTES) {
            // The tail is behind a trace-level writer. Drop the backlog rather
            // than let the session fill the device; the shared diag ring keeps
            // everything already forwarded.
            runCatching { file.writeText("") }
            return 0L
        }
        var next = pos
        java.io.RandomAccessFile(file, "r").use { raf ->
            val len = raf.length()
            if (len < next) next = 0L
            if (len > next) {
                raf.seek(next)
                val bytes = ByteArray((len - next).toInt().coerceAtMost(64 * 1024))
                val n = raf.read(bytes)
                if (n > 0) {
                    val chunk = String(bytes, 0, n, StandardCharsets.UTF_8)
                    chunk.lineSequence()
                        .map { it.trim() }
                        .filter { it.isNotEmpty() }
                        .forEach { DiagLog.i(tag, it) }
                    next += n
                }
            }
        }
        return next
    }

    private fun stopAccessLogTail() {
        accessTailRunning = false
        accessTailThread?.interrupt()
        accessTailThread = null
    }

    private fun stripBypassMeta(config: String): String {
        return runCatching { ThujiaMeta.stripClientKeysSafe(config) }
            .getOrElse { t ->
                DiagLog.e(TAG, "stripBypassMeta failed: ${t.message}")
                throw IllegalArgumentException("invalid Xray config JSON", t)
            }
    }

    private fun stopXray() {
        val gen = ++sessionGen
        DiagLog.i(
            TAG,
            "stopXray gen=$gen protect ok=${protectOk.get()} fail=${protectFail.get()}",
        )
        emit("disconnected")
        stopFg()
        // Kill immediately. Queued closeCore skipped kill when another STOP
        // bumped sessionGen (1.0.41: :xray pid lived across 14 gens).
        android.os.Process.killProcess(android.os.Process.myPid())
    }

    private val upstream by lazy {
        UpstreamFollower(this, TAG) { network ->
            runCatching {
                setUnderlyingNetworks(network?.let { arrayOf(it) })
            }
        }
    }

    private fun closeCore() {
        stopAccessLogTail()
        upstream.stop()
        stopHev()
        if (coreRunning || xrayLoaded != null) {
            LibXraySupport.stopLoop(xrayLoaded)
            coreRunning = false
        }
        runCatching { tunPfd?.close() }
        tunPfd = null
        runCatching { Thread.sleep(200) }
    }

    private fun establishOnMain(builder: Builder): ParcelFileDescriptor? {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            return builder.establish()
        }
        val latch = CountDownLatch(1)
        var result: ParcelFileDescriptor? = null
        var error: Throwable? = null
        mainHandler.post {
            try {
                result = builder.establish()
            } catch (t: Throwable) {
                error = t
            } finally {
                latch.countDown()
            }
        }
        if (!latch.await(15, TimeUnit.SECONDS)) {
            throw IllegalStateException("VpnService.establish() timed out")
        }
        error?.let { throw it }
        return result
    }

    private fun emit(value: String) {
        status = value
        VpnStatusStore.write(this, value)
        mainHandler.post {
            runCatching { statusSink?.success(value) }
            runCatching {
                sendBroadcast(
                    Intent(STATUS_ACTION).apply {
                        setPackage(packageName)
                        putExtra("status", value)
                    },
                )
            }
        }
    }

    private fun pushNotif() {
        VpnNotifications.startForeground(this, NOTIFICATION_ID, notif, stopPi)
    }

    private fun startFg() {
        pushNotif()
    }

    private fun markConnected() {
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
        runCatching { executor.shutdownNow() }
        super.onDestroy()
    }

    override fun onRevoke() {
        // Another VPN took over or the user revoked us in settings.
        emit("stopped:revoked")
        stopXray()
    }
}
