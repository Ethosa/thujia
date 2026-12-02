package com.vpnmastery.vpn_mastery

import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import io.flutter.plugin.common.EventChannel
import org.amnezia.awg.hevtunnel.TProxyService
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * Isolated-process VPN: native sidecar binary SOCKS → hevtunnel → TUN.
 * Used by qWDTT (GPL-3.0) and CSQTT (PolyForm Noncommercial).
 */
abstract class BinaryHevVpnService : VpnService() {
    abstract val coreId: String
    abstract val tag: String
    abstract val notificationId: Int
    abstract val socksPort: Int
    abstract val libFileName: String
    abstract val readyTimeoutMs: Long
    abstract val startAction: String
    abstract val stopAction: String
    abstract val updateNotifAction: String

    companion object {
        const val EXTRA_CONFIG = "config"
        const val EXTRA_TITLE = "title"
        const val EXTRA_TEXT = "text"
        const val EXTRA_STOP = "stopLabel"
        const val EXTRA_PING_MS = "pingMs"
        const val EXTRA_SOCKS_ONLY = "socksOnly"
        const val STATUS_ACTION = "com.vpnmastery.vpn_mastery.STATUS"
        const val TUN_IPV4 = "172.19.0.1"
        const val TUN_PREFIX = 30

        @JvmStatic
        @Volatile
        var statusSink: EventChannel.EventSink? = null
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "thujia-$coreId")
    }

    private var tunPfd: ParcelFileDescriptor? = null
    private var sidecar: Process? = null
    private lateinit var notif: VpnNotifications.Payload
    private val stopPi by lazy {
        VpnNotifications.stopIntent(this, javaClass, stopAction)
    }
    @Volatile private var coreRunning = false
    @Volatile private var hevRunning = false
    @Volatile private var hevLogLevel = "warn"
    @Volatile private var hevAuth: LocalProxyAuth? = null
    @Volatile private var sessionGen = 0
    @Volatile private var status: String = "disconnected"
    @Volatile private var socksOnly = false

    override fun onCreate() {
        super.onCreate()
        notif = VpnNotifications.defaults(this)
        DiagLog.init(this)
        DiagLog.i(tag, "onCreate pid=${android.os.Process.myPid()} core=$coreId")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        DiagLog.init(this)
        when (intent?.action) {
            startAction -> {
                notif.applyFrom(intent, this)
                val config = intent.getStringExtra(EXTRA_CONFIG)
                socksOnly = intent.getBooleanExtra(EXTRA_SOCKS_ONLY, false)
                if (config.isNullOrBlank()) {
                    emit("error:missing config")
                    stopSelf()
                } else {
                    startSidecarVpn(config)
                }
            }
            stopAction -> {
                if (VpnNotifications.isUserStop(intent)) emit("stopped:user")
                stopSidecarVpn()
            }
            updateNotifAction -> {
                if (!coreRunning) {
                    DiagLog.i(tag, "UPDATE_NOTIF ignored (core not running)")
                    stopSelf()
                } else {
                    notif.applyFrom(intent, this)
                    pushNotif()
                }
            }
        }
        return START_NOT_STICKY
    }

    protected abstract fun launchBinary(config: String, workDir: File): Process

    private fun startSidecarVpn(config: String) {
        val gen = ++sessionGen
        emit("connecting")
        hevLogLevel = ThujiaMeta.hevLogLevel(config)
        hevAuth = LocalProxyAuth.fromConfig(config)
        DiagLog.writeHeader(
            this,
            mapOf(
                "event" to "startSidecar",
                "coreId" to coreId,
                "path" to "hev+socks",
                "socksPort" to socksPort.toString(),
                "lib" to libFileName,
                "process" to ":$coreId",
                "sessionGen" to gen.toString(),
                "trace" to ThujiaMeta.trace(config).toString(),
            ),
        )
        startFg()
        executor.execute {
            try {
                closeCore()
                if (gen != sessionGen) return@execute
                upstream.start()
                val proc = launchBinary(config, filesDir)
                sidecar = proc
                pipeSidecarLogs(proc, gen)
                watchSidecar(proc, gen)
                waitForSocks(readyTimeoutMs)
                if (gen != sessionGen) {
                    closeCore()
                    return@execute
                }
                coreRunning = true
                DiagLog.i(tag, "$coreId socks ready 127.0.0.1:$socksPort")

                if (socksOnly) {
                    DiagLog.i(tag, "$coreId socks-only (TUN in main libbox)")
                    mainHandler.post { pushNotif() }
                    return@execute
                }

                val bypass = parseBypass(config)
                val tunMeta = parseTunMeta(config)
                val mtu = tunMtu(tunMeta.mtu)
                val builder = Builder()
                    .setSession(notif.title)
                    .setMtu(mtu)
                    .setBlocking(tunMeta.blockOnDrop)
                    .addAddress(TUN_IPV4, TUN_PREFIX)
                    .addRoute("0.0.0.0", 0)
                    .addDnsServer("1.1.1.1")
                    .addDnsServer("8.8.8.8")
                TunBuilderSupport.addIpv6Catchall(builder, tag)
                TunBuilderSupport.applyPerApp(builder, packageName, bypass.mode, bypass.packages, tag)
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
                DiagLog.i(tag, "TUN fd=${pfd.fd} mtu=$mtu gen=$gen")
                startHev(pfd.fd, mtu)
                emit("connected")
                mainHandler.post { markConnected() }
            } catch (t: Throwable) {
                if (gen != sessionGen) return@execute
                DiagLog.e(tag, "start failed: ${t.message}")
                emit("error:${t.message ?: t.javaClass.simpleName}")
                closeCore()
                mainHandler.post {
                    stopFg()
                    stopSelf()
                }
            }
        }
    }

    private fun stopSidecarVpn() {
        val gen = ++sessionGen
        DiagLog.i(tag, "stop gen=$gen")
        emit("disconnected")
        stopFg()
        // stopSelf() left the sidecar process alive; every later node switch
        // woke it with ACTION_STOP (1.0.41 TECNO: same pid for the session).
        android.os.Process.killProcess(android.os.Process.myPid())
    }

    private fun nativeBinary(): File {
        val src = File(applicationInfo.nativeLibraryDir, libFileName)
        if (!src.exists()) {
            throw IllegalStateException("$libFileName missing in ${src.parent}")
        }
        // Honor 1.0.36: copy to filesDir looked executable (DAC) but SELinux
        // app_data_file denied exec (error=13). nativeLibraryDir is app_lib_file.
        DiagLog.i(
            tag,
            "binary ${src.absolutePath} bytes=${src.length()} exec=${src.canExecute()}",
        )
        return src
    }

    protected fun binaryFile(): File = nativeBinary()

    private fun redactSidecarCmd(cmd: List<String>): String {
        val out = ArrayList<String>(cmd.size)
        var hideNext = false
        for (part in cmd) {
            if (hideNext) {
                out.add("***")
                hideNext = false
                continue
            }
            val flag = part.lowercase()
            if (flag == "-password" ||
                flag == "--password" ||
                flag == "-vk" ||
                flag == "--vk" ||
                flag == "-socks-pass" ||
                flag == "--socks-pass"
            ) {
                out.add(part)
                hideNext = true
                continue
            }
            out.add(part)
        }
        return out.joinToString(" ")
    }

    /** Exec packaged `lib*.so`. Honor filesDir is noexec; linker64 if needed. */
    protected fun execSidecar(
        workDir: File,
        args: List<String>,
        env: Map<String, String> = emptyMap(),
    ): Process {
        val bin = binaryFile()
        fun start(cmd: List<String>): Process {
            DiagLog.i(tag, "exec ${redactSidecarCmd(cmd)}")
            val pb = ProcessBuilder(cmd)
            pb.directory(workDir)
            pb.redirectErrorStream(true)
            pb.environment().putAll(env)
            return pb.start()
        }
        return try {
            start(listOf(bin.absolutePath) + args)
        } catch (e: IOException) {
            val msg = e.message ?: ""
            if (!msg.contains("Permission denied") && !msg.contains("error=13")) {
                throw e
            }
            val linker = File("/system/bin/linker64")
            if (!linker.exists()) throw e
            DiagLog.w(tag, "direct exec denied, retry linker64 ${bin.name}")
            start(listOf(linker.absolutePath, bin.absolutePath) + args)
        }
    }

    private fun waitForSocks(timeoutMs: Long) {
        val deadline = System.currentTimeMillis() + timeoutMs
        var last: Exception? = null
        while (System.currentTimeMillis() < deadline) {
            sidecar?.let { proc ->
                if (!proc.isAlive) {
                    throw IllegalStateException("$coreId exited before SOCKS was up")
                }
            }
            try {
                Socket().use { s ->
                    s.connect(InetSocketAddress("127.0.0.1", socksPort), 250)
                }
                return
            } catch (e: Exception) {
                last = e
                Thread.sleep(250)
            }
        }
        throw IllegalStateException(
            "$coreId SOCKS 127.0.0.1:$socksPort not ready: ${last?.message}",
        )
    }

    private fun pipeSidecarLogs(proc: Process, gen: Int) {
        Thread({
            runCatching {
                proc.inputStream.bufferedReader().useLines { lines ->
                    for (line in lines) {
                        if (gen != sessionGen) break
                        val t = line.trim()
                        if (t.isNotEmpty()) DiagLog.i("$tag-bin", t.take(500))
                    }
                }
            }
        }, "thujia-$coreId-log").apply { isDaemon = true }.start()
    }

    private fun watchSidecar(proc: Process, gen: Int) {
        Thread({
            val code = runCatching { proc.waitFor() }.getOrDefault(-1)
            if (gen != sessionGen || sidecar !== proc) return@Thread
            DiagLog.e(tag, "$coreId sidecar exit=$code")
            mainHandler.post {
                if (gen != sessionGen) return@post
                emit("disconnected")
                stopSidecarVpn()
            }
        }, "thujia-$coreId-wait").apply { isDaemon = true }.start()
    }

    private fun startHev(tunFd: Int, mtu: Int) {
        runCatching { System.loadLibrary("hev-socks5-tunnel") }
            .onFailure { DiagLog.w(tag, "loadLibrary hev: ${it.message}") }
        val yaml = buildString {
            appendLine("tunnel:")
            appendLine("  mtu: $mtu")
            appendLine("  ipv4: $TUN_IPV4")
            appendLine("  ipv6: \'${TunBuilderSupport.TUN_IPV6}\'")
            appendLine("socks5:")
            appendLine("  port: $socksPort")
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
        val cfg = File(filesDir, "hev-socks5-tunnel-$coreId.yaml")
        cfg.writeText(yaml)
        DiagLog.i(tag, "hev yaml=${cfg.absolutePath} socks=$socksPort")
        TProxyService.TProxyStartService(cfg.absolutePath, tunFd)
        hevRunning = true
    }

    private fun stopHev() {
        if (!hevRunning) return
        runCatching { TProxyService.TProxyStopService() }
            .onFailure { DiagLog.w(tag, "hev stop: ${it.message}") }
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

    private fun tunMtu(requested: Int): Int {
        var mtu = requested.coerceIn(1280, 9000)
        val cm = getSystemService(ConnectivityManager::class.java)
        val net = cm?.activeNetwork
        val caps = net?.let { cm.getNetworkCapabilities(it) }
        val cellular = caps?.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) == true
        if (cellular && mtu > 1420) {
            DiagLog.i(tag, "cellular MTU cap $mtu -> 1420")
            mtu = 1420
        }
        return mtu
    }

    private fun closeCore() {
        stopHev()
        sidecar?.let { proc ->
            runCatching { proc.destroy() }
            runCatching { proc.waitFor(2, TimeUnit.SECONDS) }
            if (proc.isAlive) runCatching { proc.destroyForcibly() }
        }
        sidecar = null
        coreRunning = false
        unbindUpstream()
        runCatching { tunPfd?.close() }
        tunPfd = null
        runCatching { Thread.sleep(150) }
    }

    private val upstream by lazy {
        UpstreamFollower(this, tag) { network ->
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
        VpnNotifications.startForeground(this, notificationId, notif, stopPi)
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
        stopSidecarVpn()
    }
}
