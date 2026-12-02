package com.vpnmastery.vpn_mastery

import android.content.Intent
import android.net.ConnectivityManager
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.Process
import android.util.Log
import dalvik.system.DexClassLoader
import io.flutter.plugin.common.EventChannel
import org.amnezia.awg.hevtunnel.TProxyService
import org.json.JSONObject
import java.io.File
import java.lang.reflect.Proxy
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

/**
 * olcRTC VPN in isolated process `:olcrtc`.
 *
 * Path (olcbox): gomobile Runtime SOCKS on 127.0.0.1:10809, then
 * VpnService TUN → hevtunnel → SOCKS. libgojni.so is loaded from a
 * private directory so it does not collide with Xray's gomobile library.
 */
class OlcrtcVpnService : VpnService() {
    companion object {
        const val ACTION_START = "com.vpnmastery.vpn_mastery.OLCRTC_START"
        const val ACTION_STOP = "com.vpnmastery.vpn_mastery.OLCRTC_STOP"
        const val ACTION_UPDATE_NOTIF = "com.vpnmastery.vpn_mastery.OLCRTC_UPDATE_NOTIF"
        const val EXTRA_CONFIG = "config"
        const val EXTRA_TITLE = "title"
        const val EXTRA_TEXT = "text"
        const val EXTRA_STOP = "stopLabel"
        const val EXTRA_PING_MS = "pingMs"

        private const val TAG = "OlcrtcVpn"
        private const val NOTIFICATION_ID = VpnNotifications.OLCRTC
        private const val ASSET_DEX = "olcrtc.dex"
        private const val ASSET_SO = "olcrtc-gojni-arm64.so"
        private const val STATUS_ACTION = "com.vpnmastery.vpn_mastery.STATUS"
        private const val SOCKS_PORT = 10809
        private const val TUN_IPV4 = "172.19.0.1"
        private const val TUN_PREFIX = 30
        private const val READY_TIMEOUT_MS = 60_000
        private const val STOP_TIMEOUT_MS = 5_000
        const val BUNDLED_VERSION = CoreVersions.OLCRTC

        @JvmStatic
        @Volatile
        var statusSink: EventChannel.EventSink? = null

        @Volatile
        private var status: String = "disconnected"

        @Volatile
        private var cachedLoader: ClassLoader? = null

        @JvmStatic
        fun currentStatus(): String = status

        @JvmStatic
        fun bundledVersion(context: android.content.Context): String {
            return runCatching {
                context.assets.open("olcrtc_version.txt").bufferedReader().use {
                    it.readText().trim()
                }
            }.getOrNull()?.takeIf { it.isNotEmpty() } ?: BUNDLED_VERSION
        }
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "vpn-mastery-olcrtc")
    }

    private var tunPfd: ParcelFileDescriptor? = null
    private lateinit var notif: VpnNotifications.Payload
    private val stopPi by lazy {
        VpnNotifications.stopIntent(this, OlcrtcVpnService::class.java, ACTION_STOP)
    }
    @Volatile
    private var coreRunning = false
    @Volatile
    private var hevRunning = false
    @Volatile
    private var sessionGen = 0
    private val protectOk = AtomicInteger(0)
    private val protectFail = AtomicInteger(0)

    private var olcLoader: ClassLoader? = null
    private var runtime: Any? = null
    private var runtimeClass: Class<*>? = null
    @Volatile
    private var olcDebug = false
    @Volatile
    private var hevLogLevel = "warn"
    @Volatile
    private var hevAuth: LocalProxyAuth? = null
    @Volatile
    private var socksOnly = false

    override fun onCreate() {
        super.onCreate()
        notif = VpnNotifications.defaults(this)
        DiagLog.init(this)
        DiagLog.i(TAG, "onCreate pid=${Process.myPid()} olcrtc=$BUNDLED_VERSION")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        DiagLog.init(this)
        when (intent?.action) {
            ACTION_START -> {
                notif.applyFrom(intent, this)
                val config = intent.getStringExtra(EXTRA_CONFIG)
                socksOnly = intent.getBooleanExtra(BinaryHevVpnService.EXTRA_SOCKS_ONLY, false)
                if (config.isNullOrBlank()) {
                    emit("error:missing config")
                    stopSelf()
                } else {
                    startOlcrtc(config)
                }
            }
            ACTION_STOP -> {
                if (VpnNotifications.isUserStop(intent)) emit("stopped:user")
                stopOlcrtc()
            }
            ACTION_UPDATE_NOTIF -> {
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

    private fun startOlcrtc(config: String) {
        val gen = ++sessionGen
        emit("connecting")
        val preview = runCatching { JSONObject(config) }.getOrNull()
        olcDebug = ThujiaMeta.trace(config)
        hevLogLevel = ThujiaMeta.hevLogLevel(config)
        DiagLog.writeHeader(
            this,
            mapOf(
                "event" to "startOlcrtc",
                "coreId" to "olcrtc",
                "path" to "hev+socks",
                "socksPort" to SOCKS_PORT.toString(),
                "provider" to (preview?.optString("provider") ?: "?"),
                "transport" to (preview?.optString("transport") ?: "?"),
                "room" to (preview?.optString("room") ?: "?"),
                "trace" to olcDebug.toString(),
                "process" to ":olcrtc",
                "sessionGen" to gen.toString(),
            ),
        )
        startFg()
        executor.execute {
            val t0 = System.currentTimeMillis()
            try {
                closeCore()
                if (gen != sessionGen) return@execute

                protectOk.set(0)
                protectFail.set(0)
                upstream.start()
                if (olcDebug) LogcatTap.start("olcrtc-go")

                val rt = ensureRuntime()
                installProtector(rt)
                configureRuntime(rt, config)

                DiagLog.i(TAG, "olcrtc Runtime.start()")
                invokeNoArg(rt, "start")
                DiagLog.i(TAG, "olcrtc waitReady timeoutMs=$READY_TIMEOUT_MS")
                invokeWaitReady(rt)
                if (gen != sessionGen) {
                    closeCore()
                    return@execute
                }
                coreRunning = true
                DiagLog.i(TAG, "olcrtc ready on 127.0.0.1:$SOCKS_PORT")

                if (socksOnly) {
                    DiagLog.i(TAG, "olcrtc socks-only (TUN in main libbox)")
                    mainHandler.post { pushNotif() }
                    return@execute
                }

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
                // No fixed underlying network: Android then tracks the default
                // network itself, so Wi-Fi <-> mobile switches keep the VPN
                // marked as having internet.

                val pfd = establishOnMain(builder)
                    ?: throw IllegalStateException("VpnService.establish() returned null")
                if (gen != sessionGen) {
                    runCatching { pfd.close() }
                    closeCore()
                    return@execute
                }
                tunPfd = pfd
                DiagLog.i(TAG, "TUN fd=${pfd.fd} ipv4=$TUN_IPV4 mtu=${tunMeta.mtu} gen=$gen")
                startHev(pfd.fd, tunMeta.mtu)
                emit("connected")
                mainHandler.post { markConnected() }
            } catch (t: Throwable) {
                if (gen != sessionGen) return@execute
                val cause = if (t is java.lang.reflect.InvocationTargetException) {
                    t.targetException ?: t
                } else {
                    t
                }
                val raw = cause.message ?: cause.javaClass.simpleName
                val shown = friendlyOlcrtcError(raw)
                val elapsed = System.currentTimeMillis() - t0
                DiagLog.e(
                    TAG,
                    "start failed: $raw elapsedMs=$elapsed " +
                        "protect ok=${protectOk.get()} fail=${protectFail.get()}",
                )
                Log.e(TAG, "start failed", cause)
                emit("error:$shown")
                closeCore()
                mainHandler.post {
                    stopFg()
                    // gomobile ClassLoader is process-wide; a failed load
                    // leaves :olcrtc unusable (1.0.28: next node ClassNotFound
                    // mobile.Mobile on the same pid). Fresh process next START.
                    Process.killProcess(Process.myPid())
                }
            }
        }
    }

    private fun ensureRuntime(): Any {
        runtime?.let { return it }
        val loader = ensureLoader()
        val mobile = loader.loadClass("mobile.Mobile")
        val created = mobile.methods.first { it.name == "new_" && it.parameterCount == 0 }
            .invoke(null)
            ?: throw IllegalStateException("mobile.Mobile.new_() returned null")
        runtime = created
        runtimeClass = created.javaClass
        DiagLog.i(TAG, "loaded ${created.javaClass.name} via DexClassLoader")
        return created
    }

    private fun ensureLoader(): ClassLoader {
        olcLoader?.let { return it }
        cachedLoader?.let {
            olcLoader = it
            return it
        }

        val dexDir = File(filesDir, "olcrtc_dex").apply { mkdirs() }
        val dexFile = File(dexDir, ASSET_DEX)
        copyAssetIfNeeded(ASSET_DEX, dexFile)
        if (!dexFile.setReadOnly()) {
            DiagLog.w(TAG, "setReadOnly failed for ${dexFile.absolutePath}")
        }

        val abi = android.os.Build.SUPPORTED_ABIS.joinToString(",")
        if (!android.os.Build.SUPPORTED_ABIS.contains("arm64-v8a")) {
            throw IllegalStateException("olcRTC native is arm64-v8a only (device abi=$abi)")
        }

        val nativeDir = File(filesDir, "olcrtc_native").apply { mkdirs() }
        val soFile = File(nativeDir, "libgojni.so")
        copyAssetIfNeeded(ASSET_SO, soFile)
        // Do not System.load() here. That binds SONAME libgojni.so to the
        // default PathClassLoader (which also sees Xray's APK copy). ART then
        // refuses DexClassLoader Seq.loadLibrary("gojni"): "already opened by
        // ClassLoader PathClassLoader" (1.0.28 device log). Let gomobile Seq
        // load our private copy through this DexClassLoader only.

        val optDir = File(codeCacheDir, "olcrtc_opt").apply { mkdirs() }
        val boot = ClassLoader.getSystemClassLoader()?.parent
            ?: VpnService::class.java.classLoader?.parent
        val loader = DexClassLoader(
            dexFile.absolutePath,
            optDir.absolutePath,
            nativeDir.absolutePath,
            boot,
        )
        olcLoader = loader
        cachedLoader = loader
        DiagLog.i(TAG, "olcrtc dex=${dexFile.absolutePath} so=${soFile.absolutePath}")
        return loader
    }

    private fun copyAssetIfNeeded(asset: String, dest: File) {
        val expected = assetLength(asset)
        if (expected > 0 && dest.exists() && dest.length() == expected) return
        dest.parentFile?.mkdirs()
        if (dest.exists()) dest.setWritable(true)
        assets.open(asset).use { input ->
            dest.outputStream().use { output -> input.copyTo(output) }
        }
        DiagLog.i(TAG, "copied asset $asset -> ${dest.absolutePath} (${dest.length()} bytes)")
    }

    private fun assetLength(asset: String): Long {
        return runCatching {
            assets.openFd(asset).use { it.length }
        }.getOrElse {
            assets.open(asset).use { it.available().toLong() }
        }
    }

    private fun installProtector(rt: Any) {
        val loader = olcLoader ?: return
        val iface = loader.loadClass("mobile.SocketProtector")
        val proxy = Proxy.newProxyInstance(loader, arrayOf(iface)) { _, method, args ->
            when (method.name) {
                "protect" -> {
                    val fd = (args?.get(0) as Number).toInt()
                    val ok = protect(fd)
                    if (ok) {
                        val n = protectOk.incrementAndGet()
                        if (olcDebug || n == 1 || n % 10 == 0) {
                            DiagLog.i(TAG, "protect ok=$n fail=${protectFail.get()}")
                        }
                    } else {
                        val n = protectFail.incrementAndGet()
                        if (n <= 5 || n % 25 == 0) {
                            DiagLog.w(TAG, "protect($fd) FAILED ok=${protectOk.get()} fail=$n")
                        }
                    }
                    ok
                }
                else -> null
            }
        }
        invokeOne(rt, "setProtector", iface, proxy)
    }

    private fun configureRuntime(rt: Any, config: String) {
        val root = JSONObject(config)
        val provider = root.getString("provider").trim().lowercase()
        var transport = root.getString("transport").trim().lowercase()
        // olcbox docs: wbstream + datachannel does not work in the guest flow.
        if (provider == "wbstream" && transport == "datachannel") {
            DiagLog.w(TAG, "wbstream+datachannel is not a working guest path; using vp8channel")
            transport = "vp8channel"
        }
        invokeString(rt, "setProvider", provider)
        invokeString(rt, "setTransport", transport)
        invokeString(rt, "setRoom", root.getString("room"))
        invokeString(rt, "setKey", root.getString("key"))
        val channel = root.optString("channel")
        if (channel.isNotBlank()) invokeString(rt, "setChannel", channel)
        val token = root.optString("token")
        if (token.isNotBlank()) invokeString(rt, "setProviderToken", token)
        invokeString(rt, "setDNS", root.optString("dns", "1.1.1.1:53"))
        invokeString(rt, "setSocksListenHost", "127.0.0.1")
        invokeNumber(rt, "setSocksPort", root.optInt("socks_port", SOCKS_PORT).toLong())
        val auth = LocalProxyAuth.fromConfig(config)
        hevAuth = null
        if (auth != null) {
            // Fail closed: starting an unauthenticated local SOCKS would be
            // worse than reporting a connect error.
            invokeTwoStrings(rt, "setSocksCredentials", auth.username, auth.password)
            hevAuth = auth
        }
        invokeString(rt, "setDeviceID", deviceId())
        invokeString(rt, "setDeviceIDPath", File(filesDir, "olcrtc_device_id").absolutePath)
        // Engine logs never reached DiagLog without this (1.0.34 welcome timeout).
        runCatching { invokeBoolean(rt, "setDebug", true) }
            .onFailure { DiagLog.w(TAG, "setDebug: ${it.message}") }
            .onSuccess { DiagLog.i(TAG, "olcrtc SetDebug(true)") }
        DiagLog.i(
            TAG,
            "runtime provider=$provider transport=$transport " +
                "room=${root.getString("room")} dns=${root.optString("dns", "1.1.1.1:53")}",
        )
        when (transport) {
            "vp8channel" -> invokeNumbers(
                rt,
                "setVP8Options",
                root.optLong("vp8_fps", 30),
                root.optLong("vp8_batch", 64),
            )
            "seichannel" -> invokeNumbers(
                rt,
                "setSEIOptions",
                root.optLong("sei_fps", 30),
                root.optLong("sei_batch", 64),
                root.optLong("sei_frag", 900),
                root.optLong("sei_ack_ms", 2000),
            )
            "videochannel" -> {
                val codec = root.optString("video_codec", "qrcode")
                val recovery = root.optString("video_qr_recovery", "low")
                val method = rt.javaClass.methods.firstOrNull { it.name == "setVideoOptions" }
                    ?: throw IllegalStateException("setVideoOptions missing")
                method.invoke(
                    rt,
                    root.optLong("video_w", 1920),
                    root.optLong("video_h", 1080),
                    root.optLong("video_fps", 30),
                    root.optLong("video_qr_size", 0),
                    recovery,
                    codec,
                    root.optLong("video_tile_module", 4),
                    root.optLong("video_tile_rs", 0),
                )
            }
        }
    }

    private fun invokeWaitReady(rt: Any) {
        val poller = Thread({
            var n = 0
            while (!Thread.currentThread().isInterrupted) {
                try {
                    Thread.sleep(3000)
                    n++
                    val state = runCatching { invokeNoArgRet(rt, "state") }
                        .getOrNull()?.toString() ?: "?"
                    val running = runCatching { invokeNoArgRet(rt, "isRunning") }
                        .getOrNull()?.toString() ?: "?"
                    DiagLog.i(
                        TAG,
                        "olcrtc wait ${n * 3}s state=$state running=$running " +
                            "protect ok=${protectOk.get()} fail=${protectFail.get()}",
                    )
                } catch (_: InterruptedException) {
                    break
                }
            }
        }, "olcrtc-wait-log")
        poller.isDaemon = true
        poller.start()
        try {
            val method = rt.javaClass.methods.firstOrNull { it.name == "waitReady" }
                ?: throw IllegalStateException("waitReady missing")
            val param = method.parameterTypes.first()
            val arg: Any = if (param == Integer.TYPE) READY_TIMEOUT_MS else READY_TIMEOUT_MS.toLong()
            method.invoke(rt, arg)
        } finally {
            poller.interrupt()
        }
    }

    private fun invokeNoArgRet(rt: Any, name: String): Any? {
        return rt.javaClass.methods.first {
            it.name == name && it.parameterCount == 0
        }.invoke(rt)
    }

    private fun invokeBoolean(rt: Any, name: String, value: Boolean) {
        val method = rt.javaClass.methods.first { it.name == name && it.parameterCount == 1 }
        method.invoke(rt, value)
    }

    private fun friendlyOlcrtcError(raw: String): String {
        return when {
            raw.contains("token required", ignoreCase = true) ->
                "Jitsi meet.jit.si закрыл анонимный XMPP (token required). Нужен self-hosted инстанс, не meet.jit.si."
            raw.contains("join room failed: status 404", ignoreCase = true) ||
                raw.contains("status 404", ignoreCase = true) ->
                "olcRTC: комната не найдена (404). Проверь room id у провайдера."
            raw.contains("read welcome", ignoreCase = true) ||
                raw.contains("read hdr: timeout", ignoreCase = true) ->
                "olcRTC: комната доступна, но хост не ответил на handshake за 15с. Нужен запущенный olcRTC host в этой комнате (обычный звонок Telemost/WB без хоста так и выглядит)."
            else -> raw
        }
    }

    private fun invokeNoArg(rt: Any, name: String) {
        rt.javaClass.methods.first { it.name == name && it.parameterCount == 0 }.invoke(rt)
    }

    private fun invokeString(rt: Any, name: String, value: String) {
        rt.javaClass.methods.first {
            it.name == name && it.parameterCount == 1 && it.parameterTypes[0] == String::class.java
        }.invoke(rt, value)
    }

    private fun invokeOne(rt: Any, name: String, type: Class<*>, value: Any) {
        rt.javaClass.methods.first {
            it.name == name && it.parameterCount == 1 && it.parameterTypes[0].isAssignableFrom(type)
        }.invoke(rt, value)
    }

    private fun invokeTwoStrings(rt: Any, name: String, first: String, second: String) {
        rt.javaClass.methods.first {
            it.name == name &&
                it.parameterCount == 2 &&
                it.parameterTypes.all { type -> type == String::class.java }
        }.invoke(rt, first, second)
    }

    private fun invokeNumber(rt: Any, name: String, value: Long) {
        val method = rt.javaClass.methods.first { it.name == name && it.parameterCount == 1 }
        val boxed: Any = if (method.parameterTypes[0] == Integer.TYPE) value.toInt() else value
        method.invoke(rt, boxed)
    }

    private fun invokeNumbers(rt: Any, name: String, vararg values: Long) {
        val method = rt.javaClass.methods.first { it.name == name && it.parameterCount == values.size }
        val args = Array<Any>(values.size) { i ->
            if (method.parameterTypes[i] == Integer.TYPE) values[i].toInt() else values[i]
        }
        method.invoke(rt, *args)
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
        val cfg = File(filesDir, "hev-socks5-tunnel-olcrtc.yaml")
        cfg.writeText(yaml)
        DiagLog.i(TAG, "hev yaml=${cfg.absolutePath} mtu=$mtu socks=$SOCKS_PORT log=$hevLogLevel")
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
                    if (p.isNotEmpty()) add(p)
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

    private fun stopOlcrtc() {
        val gen = ++sessionGen
        DiagLog.i(TAG, "stopOlcrtc gen=$gen protect ok=${protectOk.get()} fail=${protectFail.get()}")
        emit("disconnected")
        stopFg()
        // Single-thread executor is blocked in WaitReady (60s). Queued
        // closeCore never ran until the guest timed out (1.0.41: wait 15s
        // after STOP). Isolated process: kill now so the next core can start.
        Process.killProcess(Process.myPid())
    }

    private fun closeCore() {
        LogcatTap.stop()
        stopHev()
        runtime?.let { rt ->
            runCatching {
                val method = rt.javaClass.methods.firstOrNull { it.name == "stop" }
                if (method != null && method.parameterCount == 1) {
                    val arg: Any =
                        if (method.parameterTypes[0] == Integer.TYPE) STOP_TIMEOUT_MS
                        else STOP_TIMEOUT_MS.toLong()
                    method.invoke(rt, arg)
                }
            }.onFailure { DiagLog.w(TAG, "runtime stop: ${it.message}") }
        }
        coreRunning = false
        runtime = null
        unbindUpstream()
        runCatching { tunPfd?.close() }
        tunPfd = null
        runCatching { Thread.sleep(200) }
    }

    private fun deviceId(): String {
        val f = File(filesDir, "olcrtc_device_id")
        if (f.exists()) {
            val existing = f.readText().trim()
            if (existing.isNotEmpty()) return existing
        }
        val id = java.util.UUID.randomUUID().toString().replace("-", "")
        runCatching { f.writeText(id) }
        return id
    }

    private val upstream by lazy {
        UpstreamFollower(this, TAG) { network ->
            runCatching {
                setUnderlyingNetworks(network?.let { arrayOf(it) })
            }
        }
    }


    private fun unbindUpstream() {
        upstream.stop()
        val cm = getSystemService(ConnectivityManager::class.java) ?: return
        runCatching { cm.bindProcessToNetwork(null) }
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
        stopOlcrtc()
    }
}
