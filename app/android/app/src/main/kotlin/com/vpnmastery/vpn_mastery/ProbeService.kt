package com.vpnmastery.vpn_mastery

import android.app.Service
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.ResultReceiver
import android.os.SystemClock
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
import io.nekohasekai.libbox.NetworkInterface as LibboxNetworkInterface
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.InetSocketAddress
import java.net.Proxy
import java.net.Socket
import java.net.URL
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * Isolated process for through-proxy URL tests. Never takes TUN.
 * Loads either libXray or libbox — never both in this process.
 * [ProbeBoxService] runs the same code in `:probeBox` so libbox (HY2 / WG)
 * can ping while `:probe` holds libXray.
 */
open class ProbeService : Service(), LibboxPlatformDefaults {
    companion object {
        const val ACTION_URL_TEST = "com.vpnmastery.vpn_mastery.PROBE_URL_TEST"
        const val ACTION_URL_TEST_BATCH = "com.vpnmastery.vpn_mastery.PROBE_URL_TEST_BATCH"
        const val ACTION_STOP = "com.vpnmastery.vpn_mastery.PROBE_STOP"
        const val EXTRA_CONFIG = "config"
        const val EXTRA_URL = "url"
        const val EXTRA_ENGINE = "engine"
        const val EXTRA_PORT = "listenPort"
        const val EXTRA_PORTS = "listenPorts"
        const val EXTRA_RECEIVER = "receiver"
        const val EXTRA_MEASURE_SPEED = "measureSpeed"
        const val EXTRA_MEASURE_LATENCY = "measureLatency"

        private const val TAG = "Probe"
        private const val OK = 0
        private const val FAIL = 1
        private const val SPEED_URL = "https://speed.cloudflare.com/__down?bytes=1048576"
        private const val SPEED_MAX_BYTES = 1048576
        private const val VERIFY_URL = "https://www.gstatic.com/generate_204"
        private const val VERIFY_FALLBACK_URL = "https://cp.cloudflare.com/generate_204"

        @Volatile
        private var setupDone = false
        private val setupLock = Any()
    }

    protected open val prepareXrayOnCreate: Boolean = true

    private val executor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "thujia-probe").apply { isDaemon = true }
    }
    private val httpPool = Executors.newFixedThreadPool(48) { r ->
        Thread(r, "thujia-probe-http").apply { isDaemon = true }
    }
    private val boxLock = Any()
    private val xrayEnvLock = Any()

    @Volatile
    private var loadedEngine: String? = null
    @Volatile
    private var xrayEnvReady = false
    /** Set when the engine changed underneath a batch; kill after replying. */
    @Volatile
    private var pendingRecycle = false
    private var commandServer: CommandServer? = null
    private var xrayLoaded: LibXraySupport.Loaded? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        DiagLog.init(this)
        bindUnderlyingNetwork()
        if (prepareXrayOnCreate) {
            LibXraySupport.prepare(this)
        }
        DiagLog.i(TAG, "onCreate pid=${android.os.Process.myPid()} xrayPrepare=$prepareXrayOnCreate")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        DiagLog.init(this)
        when (intent?.action) {
            ACTION_STOP -> {
                // Do not queue this behind the single-thread executor: a 30 s
                // batch would keep running and Cancel / route-pause would look
                // dead until it finished. This process owns no TUN and stages
                // nothing on disk, so the kill is the cheapest correct stop —
                // and it must not race closeAll() against a live batch.
                stopSelf()
                Thread({
                    android.os.Process.killProcess(android.os.Process.myPid())
                }, "thujia-probe-stop").apply { isDaemon = true }.start()
            }
            ACTION_URL_TEST -> {
                val config = intent.getStringExtra(EXTRA_CONFIG).orEmpty()
                val url = intent.getStringExtra(EXTRA_URL).orEmpty()
                val engine = intent.getStringExtra(EXTRA_ENGINE) ?: "xray"
                val port = intent.getIntExtra(EXTRA_PORT, 18765)
                val measureSpeed = intent.getBooleanExtra(EXTRA_MEASURE_SPEED, false)
                val measureLatency = intent.getBooleanExtra(EXTRA_MEASURE_LATENCY, true)
                val receiver = if (Build.VERSION.SDK_INT >= 33) {
                    intent.getParcelableExtra(EXTRA_RECEIVER, ResultReceiver::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(EXTRA_RECEIVER)
                }
                if (config.isBlank() || url.isBlank()) {
                    reply(receiver, null, null)
                } else {
                    executor.execute {
                        val pair = runCatching {
                            urlTest(engine, config, url, port, measureSpeed, measureLatency)
                        }
                            .onFailure { DiagLog.e(TAG, "urlTest failed", it) }
                            .getOrNull()
                        reply(receiver, pair?.first, pair?.second)
                        recycleIfPending()
                    }
                }
            }
            ACTION_URL_TEST_BATCH -> {
                val config = intent.getStringExtra(EXTRA_CONFIG).orEmpty()
                val url = intent.getStringExtra(EXTRA_URL).orEmpty()
                val engine = intent.getStringExtra(EXTRA_ENGINE) ?: "xray"
                val ports = intent.getIntArrayExtra(EXTRA_PORTS) ?: intArrayOf()
                val measureSpeed = intent.getBooleanExtra(EXTRA_MEASURE_SPEED, false)
                val measureLatency = intent.getBooleanExtra(EXTRA_MEASURE_LATENCY, true)
                val receiver = if (Build.VERSION.SDK_INT >= 33) {
                    intent.getParcelableExtra(EXTRA_RECEIVER, ResultReceiver::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(EXTRA_RECEIVER)
                }
                if (config.isBlank() || url.isBlank() || ports.isEmpty()) {
                    replyBatch(receiver, IntArray(0), null)
                } else {
                    executor.execute {
                        val pair = runCatching {
                            urlTestBatch(engine, config, url, ports, measureSpeed, measureLatency)
                        }
                            .onFailure { DiagLog.e(TAG, "urlTestBatch failed", it) }
                            .getOrNull()
                        replyBatch(receiver, pair?.first ?: IntArray(ports.size) { -1 }, pair?.second)
                        recycleIfPending()
                    }
                }
            }
        }
        return START_NOT_STICKY
    }

    private fun reply(receiver: ResultReceiver?, ms: Int?, mbps: Double?) {
        val data = Bundle().apply {
            putInt("ms", ms ?: -1)
            if (mbps != null && mbps > 0) putDouble("mbps", mbps)
        }
        val ok = (ms != null && ms >= 0) || (mbps != null && mbps > 0)
        receiver?.send(if (ok) OK else FAIL, data)
    }

    private fun replyBatch(receiver: ResultReceiver?, ms: IntArray, mbps: DoubleArray?) {
        val data = Bundle().apply {
            putIntArray("ms", ms)
            if (mbps != null) putDoubleArray("mbps", mbps)
        }
        receiver?.send(OK, data)
    }

    /**
     * The engine changed mid-session, so this process holds the wrong runtime
     * (libXray or libbox) and must be replaced. Called *after* the reply so the
     * Dart side never waits for a full batch timeout on a dead process.
     */
    private fun recycleIfPending() {
        if (!pendingRecycle) return
        pendingRecycle = false
        DiagLog.w(TAG, "recycling probe process for engine switch")
        closeAll()
        Thread({
            android.os.Process.killProcess(android.os.Process.myPid())
        }, "thujia-probe-recycle").apply { isDaemon = true }.start()
    }

    private fun urlTestBatch(
        engine: String,
        config: String,
        url: String,
        ports: IntArray,
        measureSpeed: Boolean,
        measureLatency: Boolean,
    ): Pair<IntArray, DoubleArray?> {
        bindUnderlyingNetwork()
        val current = loadedEngine
        if (current != null && current != engine) {
            DiagLog.w(TAG, "engine switch $current -> $engine, recycle process")
            // Reply first: killing the process here dropped the ResultReceiver
            // and left the Dart future waiting for the full 28 s batch timeout.
            pendingRecycle = true
            return IntArray(ports.size) { -1 } to null
        }
        loadedEngine = engine
        val ms = IntArray(ports.size) { -1 }
        val mbps = DoubleArray(ports.size) { -1.0 }
        if (engine == "xray") {
            val controller = startXray(config)
            try {
                waitForPorts(ports, engine)
                probePortsParallel(url, ports, measureSpeed, measureLatency, ms, mbps)
            } finally {
                LibXraySupport.stopController(controller)
                waitPortClosed(ports[0], 400L)
            }
        } else {
            startSingbox(config)
            try {
                waitForPorts(ports, engine)
                probePortsParallel(url, ports, measureSpeed, measureLatency, ms, mbps)
            } finally {
                stopInstance()
            }
        }
        DiagLog.i(TAG, "batch $engine n=${ports.size} alive=${ms.count { it >= 0 }}")
        return ms to mbps
    }

    private fun probePortsParallel(
        url: String,
        ports: IntArray,
        measureSpeed: Boolean,
        measureLatency: Boolean,
        ms: IntArray,
        mbps: DoubleArray,
    ) {
        fun runWave(indexes: IntArray) {
            if (indexes.isEmpty()) return
            val latch = CountDownLatch(indexes.size)
            for (idx in indexes) {
                val port = ports[idx]
                httpPool.execute {
                    try {
                        val pair = probeHttp(url, port, measureSpeed, measureLatency)
                        ms[idx] = pair?.first ?: -1
                        mbps[idx] = pair?.second ?: -1.0
                    } catch (t: Throwable) {
                        DiagLog.w(TAG, "batch port $port: ${t.message}")
                    } finally {
                        latch.countDown()
                    }
                }
            }
            if (!latch.await(10, TimeUnit.SECONDS)) {
                DiagLog.w(TAG, "batch HTTP latch timeout wave=${indexes.size}")
            }
        }
        runWave(IntArray(ports.size) { it })
        // One extra wave for nodes that lost the first handshake.
        for (wave in 0 until 1) {
            val miss = mutableListOf<Int>()
            for (i in ports.indices) {
                val failed = if (measureLatency) ms[i] < 0 else mbps[i] < 0
                if (failed) miss.add(i)
            }
            if (miss.isEmpty()) break
            Thread.sleep(200L + wave * 150L)
            runWave(miss.toIntArray())
        }
    }

    private fun urlTest(
        engine: String,
        config: String,
        url: String,
        port: Int,
        measureSpeed: Boolean,
        measureLatency: Boolean,
    ): Pair<Int?, Double?>? {
        bindUnderlyingNetwork()
        val current = loadedEngine
        if (current != null && current != engine) {
            // Dart serializes xray vs libbox groups. A mixed batch still
            // arriving would drop every in-flight ResultReceiver — reply, then
            // recycle so the caller is not left waiting on a dead process.
            DiagLog.w(TAG, "engine switch $current -> $engine, recycle process")
            pendingRecycle = true
            return null
        }
        loadedEngine = engine
        return if (engine == "xray") {
            urlTestXray(config, url, port, measureSpeed, measureLatency)
        } else {
            synchronized(boxLock) {
                urlTestLibbox(config, url, port, measureSpeed, measureLatency)
            }
        }
    }

    private fun urlTestXray(
        config: String,
        url: String,
        port: Int,
        measureSpeed: Boolean,
        measureLatency: Boolean,
    ): Pair<Int?, Double?>? {
        val controller = startXray(config)
        try {
            waitForPort(port, 1_200L)
            return probeHttp(url, port, measureSpeed, measureLatency)
        } finally {
            LibXraySupport.stopController(controller)
            waitPortClosed(port, 400L)
        }
    }

    private fun urlTestLibbox(
        config: String,
        url: String,
        port: Int,
        measureSpeed: Boolean,
        measureLatency: Boolean,
    ): Pair<Int?, Double?>? {
        startSingbox(config)
        try {
            waitForPort(port, 1_200L)
            return probeHttp(url, port, measureSpeed, measureLatency)
        } finally {
            stopInstance()
        }
    }

    private fun probeHttp(
        url: String,
        port: Int,
        measureSpeed: Boolean,
        measureLatency: Boolean,
    ): Pair<Int?, Double?>? {
        var ms: Int? = null
        if (measureLatency) {
            ms = httpProbe(url, port)
            if (ms == null) {
                Thread.sleep(150)
                ms = httpProbe(url, port)
            }
            if (ms == null) {
                DiagLog.w(TAG, "HEAD failed after retry via :$port")
                return null
            }
            // A 200/302 from the user's test URL is not proof of a working
            // node: the same path must also reach a neutral 204 origin.
            if (!preferHeadForUrl(url)) {
                // Two attempts, not four: a dead node already burned its
                // request budget and a full ping must not spend 14 s per row.
                val verified = httpHead(VERIFY_URL, port)
                    ?: httpGet(VERIFY_FALLBACK_URL, port)
                if (verified == null) {
                    DiagLog.w(TAG, "verify 204 failed via :$port")
                    return null
                }
            }
        }
        var mbps: Double? = null
        if (measureSpeed) {
            mbps = httpDownloadMbps(port)
        }
        if (ms == null && mbps == null) return null
        return ms to mbps
    }

    private fun startXray(config: String): Any {
        val datDir = LibXraySupport.prepare(this)
        val loaded = ensureLibXray()
        synchronized(xrayEnvLock) {
            if (!xrayEnvReady) {
                LibXraySupport.bindGoEnv(this, loaded, datDir)
                xrayEnvReady = true
            }
        }
        val controller = LibXraySupport.startLoopDetached(loaded, config, { msg ->
            DiagLog.i(TAG, "xray status $msg")
        })
        DiagLog.i(TAG, "xray probe started")
        return controller
    }

    private fun startSingbox(config: String) {
        ensureLibboxSetup()
        bindUnderlyingNetwork()
        val stripped = ThujiaMeta.stripClientKeysSafe(config)
        val server = commandServer ?: CommandServer(this, this).also {
            it.start()
            commandServer = it
        }
        val override = OverrideOptions().apply {
            autoRedirect = false
        }
        server.startOrReloadService(stripped, override)
        DiagLog.i(TAG, "sing-box probe started")
    }

    private fun stopInstance() {
        LibXraySupport.stopLoop(xrayLoaded)
        runCatching { commandServer?.closeService() }
    }

    private fun closeAll() {
        stopInstance()
        runCatching { commandServer?.close() }
        commandServer = null
        loadedEngine = null
    }

    private fun bindUnderlyingNetwork() {
        val cm = getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager
        val underlying = cm.allNetworks.firstOrNull { network ->
            val caps = cm.getNetworkCapabilities(network) ?: return@firstOrNull false
            !caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) &&
                (
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                        caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) ||
                        caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
                    )
        }
        if (underlying != null) {
            cm.bindProcessToNetwork(underlying)
        }
    }

    private fun waitForPorts(ports: IntArray, engine: String) {
        if (ports.isEmpty()) return
        val timeout = if (engine == "xray") 2_000L else 3_000L
        val latch = CountDownLatch(ports.size)
        for (port in ports) {
            httpPool.execute {
                try {
                    waitForPort(port, timeout)
                } finally {
                    latch.countDown()
                }
            }
        }
        latch.await(timeout + 400, TimeUnit.MILLISECONDS)
    }

    private fun waitForPort(port: Int, timeoutMs: Long): Boolean {
        val deadline = SystemClock.elapsedRealtime() + timeoutMs
        while (SystemClock.elapsedRealtime() < deadline) {
            try {
                Socket().use { s ->
                    s.connect(InetSocketAddress("127.0.0.1", port), 80)
                }
                return true
            } catch (_: Throwable) {
                Thread.sleep(30)
            }
        }
        DiagLog.w(TAG, "inbound :$port not listening after ${timeoutMs}ms")
        return false
    }

    private fun waitPortClosed(port: Int, timeoutMs: Long) {
        val deadline = SystemClock.elapsedRealtime() + timeoutMs
        while (SystemClock.elapsedRealtime() < deadline) {
            try {
                Socket().use { s ->
                    s.connect(InetSocketAddress("127.0.0.1", port), 50)
                }
                Thread.sleep(20)
            } catch (_: Throwable) {
                return
            }
        }
    }

    private fun httpProbe(url: String, port: Int): Int? {
        val path = runCatching { URL(url).path.lowercase() }.getOrDefault("")
        val preferHead = path.contains("generate_204") || path.contains("generate204")
        if (preferHead) {
            sanitizeThroughMs(httpHead(url, port))?.let { return it }
        }
        return sanitizeThroughMs(httpGet(url, port))
    }

    private fun sanitizeThroughMs(ms: Int?): Int? {
        // Match Dart minThroughPingMs — do not mark real nearby nodes as dead.
        if (ms == null || ms < 5) return null
        return ms
    }

    private fun preferHeadForUrl(url: String): Boolean {
        val path = runCatching { URL(url).path.lowercase() }.getOrDefault("")
        return path.contains("generate_204") || path.contains("generate204")
    }

    private fun httpHead(url: String, port: Int): Int? {
        val proxy = Proxy(Proxy.Type.HTTP, InetSocketAddress("127.0.0.1", port))
        val conn = (URL(url).openConnection(proxy) as HttpURLConnection).apply {
            connectTimeout = 3500
            readTimeout = 3500
            instanceFollowRedirects = false
            requestMethod = "HEAD"
            setRequestProperty("User-Agent", "Thujia-probe")
        }
        val t0 = SystemClock.elapsedRealtime()
        return try {
            conn.connect()
            val code = runCatching { conn.responseCode }.getOrDefault(0)
            val ms = (SystemClock.elapsedRealtime() - t0).toInt()
            conn.disconnect()
            DiagLog.i(TAG, "HEAD $url code=$code ms=$ms via :$port")
            // Align with desktop: 200–499 means the path reached an origin.
            if (if (preferHeadForUrl(url)) code == 204 else code in 200..399) ms else null
        } catch (t: Throwable) {
            DiagLog.w(TAG, "HEAD failed: ${t.message}")
            runCatching { conn.disconnect() }
            null
        }
    }

    private fun httpGet(url: String, port: Int): Int? {
        val proxy = Proxy(Proxy.Type.HTTP, InetSocketAddress("127.0.0.1", port))
        val conn = (URL(url).openConnection(proxy) as HttpURLConnection).apply {
            connectTimeout = 3500
            readTimeout = 3500
            instanceFollowRedirects = false
            requestMethod = "GET"
            setRequestProperty("User-Agent", "Thujia-probe")
        }
        val t0 = SystemClock.elapsedRealtime()
        return try {
            conn.connect()
            val code = runCatching { conn.responseCode }.getOrDefault(0)
            val ms = (SystemClock.elapsedRealtime() - t0).toInt()
            // TTFB only — do not download HTML bodies (t.me / Instagram).
            runCatching { conn.disconnect() }
            DiagLog.i(TAG, "GET $url code=$code ms=$ms via :$port")
            if (if (preferHeadForUrl(url)) code == 204 else code in 200..399) ms else null
        } catch (t: Throwable) {
            DiagLog.w(TAG, "GET failed: ${t.message}")
            runCatching { conn.disconnect() }
            null
        }
    }

    private fun httpDownloadMbps(port: Int): Double? {
        val proxy = Proxy(Proxy.Type.HTTP, InetSocketAddress("127.0.0.1", port))
        val conn = (URL(SPEED_URL).openConnection(proxy) as HttpURLConnection).apply {
            connectTimeout = 4000
            readTimeout = 8000
            instanceFollowRedirects = false
            requestMethod = "GET"
            setRequestProperty("User-Agent", "ThujiaSpeed/1.0")
        }
        return try {
            conn.connect()
            val code = runCatching { conn.responseCode }.getOrDefault(0)
            if (code !in 200..399) {
                conn.disconnect()
                return null
            }
            var total = 0
            var t0 = 0L
            conn.inputStream.use { input ->
                val buf = ByteArray(16 * 1024)
                while (total < SPEED_MAX_BYTES) {
                    val n = input.read(buf)
                    if (n <= 0) break
                    if (t0 == 0L) t0 = SystemClock.elapsedRealtime()
                    total += n
                }
            }
            conn.disconnect()
            if (t0 == 0L || total < 16 * 1024) return null
            val elapsed = (SystemClock.elapsedRealtime() - t0).coerceAtLeast(1)
            // Megabits/s; timer starts at first body byte (not TLS).
            val mbps = (total.toDouble() * 8.0) / (elapsed / 1000.0) / 1_000_000.0
            DiagLog.i(TAG, "SPEED bytes=$total ms=$elapsed mbit=$mbps via :$port")
            mbps
        } catch (t: Throwable) {
            DiagLog.w(TAG, "SPEED failed: ${t.message}")
            runCatching { conn.disconnect() }
            null
        }
    }

    private fun ensureLibXray(): LibXraySupport.Loaded {
        xrayLoaded?.let { return it }
        val loaded = LibXraySupport.load(this, optName = "probe_xray_opt")
        xrayLoaded = loaded
        return loaded
    }

    private fun ensureLibboxSetup() {
        if (setupDone) return
        synchronized(setupLock) {
            if (setupDone) return
            val work = File(filesDir, "singbox_probe").apply { mkdirs() }
            val temp = File(cacheDir, "singbox_probe").apply { mkdirs() }
            Libbox.setup(
                SetupOptions().apply {
                    basePath = filesDir.absolutePath
                    workingPath = work.absolutePath
                    tempPath = temp.absolutePath
                    fixAndroidStack = true
                    logMaxLines = 80
                    debug = false
                },
            )
            setupDone = true
        }
    }

    override fun onDestroy() {
        closeAll()
        // These pools live in the probe process, but a stopped service must
        // not pin them for the rest of the process lifetime.
        runCatching { executor.shutdownNow() }
        runCatching { httpPool.shutdownNow() }
        super.onDestroy()
    }

    // CommandServerHandler
    override fun serviceStop() {}
    override fun serviceReload() {}
    override fun getSystemProxyStatus(): SystemProxyStatus =
        SystemProxyStatus().apply {
            available = false
            enabled = false
        }
    override fun setSystemProxyEnabled(enabled: Boolean) {}
    override fun writeDebugMessage(message: String?) {
        val m = message ?: return
        if (m.contains("error", ignoreCase = true)) DiagLog.w("libbox-probe", m)
    }

    // PlatformInterface — no TUN; process is bound to the underlying network.
    override fun usePlatformAutoDetectInterfaceControl(): Boolean = true
    override fun autoDetectInterfaceControl(fd: Int) {}
    override fun openTun(options: TunOptions): Int {
        throw IllegalStateException("probe has no TUN")
    }
    override fun findConnectionOwner(
        ipProtocol: Int,
        sourceAddress: String,
        sourcePort: Int,
        destinationAddress: String,
        destinationPort: Int,
    ): ConnectionOwner {
        throw UnsupportedOperationException("connection owner not used")
    }
    override fun startDefaultInterfaceMonitor(listener: InterfaceUpdateListener) {}
    override fun closeDefaultInterfaceMonitor(listener: InterfaceUpdateListener) {}
    override fun getInterfaces(): NetworkInterfaceIterator = InterfaceList(emptyList())
    override fun underNetworkExtension(): Boolean = false
    override fun includeAllNetworks(): Boolean = false
    override fun clearDNSCache() {}
    override fun readWIFIState(): WIFIState? = null
    override fun localDNSTransport(): LocalDNSTransport? = null
    override fun sendNotification(notification: LibboxNotification?) {}

    private class InterfaceList(
        private val values: List<LibboxNetworkInterface>,
    ) : NetworkInterfaceIterator {
        private var index = 0
        override fun hasNext(): Boolean = index < values.size
        override fun next(): LibboxNetworkInterface = values[index++]
    }
}
