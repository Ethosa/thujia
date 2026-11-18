package com.vpnmastery.vpn_mastery

import android.app.Service
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Network
import android.os.Handler
import android.os.Looper
import android.os.IBinder
import android.os.Process
import org.amnezia.awg.backend.BackendException
import org.amnezia.awg.backend.GoBackend
import org.amnezia.awg.backend.NoopTunnelActionHandler
import org.amnezia.awg.backend.Tunnel
import org.amnezia.awg.config.BadConfigException
import org.amnezia.awg.config.Config
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.net.InetAddress
import java.nio.charset.StandardCharsets
import java.util.concurrent.Executors

/**
 * Native AmneziaWG controller in isolated `:awg`.
 * TUN is owned by [org.amnezia.awg.backend.AbstractBackend.VpnService].
 * Expects JSON `{ "awg_conf": "<full wg-quick with junk>" }` from Flutter.
 */
class AwgVpnService : Service() {
    companion object {
        const val ACTION_START = "com.vpnmastery.vpn_mastery.AWG_START"
        const val ACTION_STOP = "com.vpnmastery.vpn_mastery.AWG_STOP"
        const val ACTION_UPDATE_NOTIF = "com.vpnmastery.vpn_mastery.AWG_UPDATE_NOTIF"
        const val EXTRA_CONFIG = "config"
        const val EXTRA_TITLE = "title"
        const val EXTRA_TEXT = "text"
        const val EXTRA_STOP = "stopLabel"
        const val EXTRA_PING_MS = "pingMs"

        private const val TAG = "AwgVpn"
        private const val NOTIFICATION_ID = VpnNotifications.AWG
        private const val STATUS_ACTION = "com.vpnmastery.vpn_mastery.STATUS"
        const val BUNDLED_VERSION = CoreVersions.AMNEZIAWG
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "vpn-mastery-awg")
    }

    private var backend: GoBackend? = null
    private lateinit var notif: VpnNotifications.Payload
    private val stopPi by lazy {
        VpnNotifications.stopIntent(this, AwgVpnService::class.java, ACTION_STOP)
    }
    private var upstreamCallback: ConnectivityManager.NetworkCallback? = null

    private val tunnel = object : Tunnel {
        override fun getName(): String = "thujia-awg"

        override fun onStateChange(newState: Tunnel.State) {
            DiagLog.i(TAG, "tunnel state=$newState")
            when (newState) {
                Tunnel.State.UP -> emit("connected")
                Tunnel.State.DOWN -> emit("disconnected")
            }
        }

        override fun isIpv4ResolutionPreferred(): Boolean = true

        override fun isMetered(): Boolean = false
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        notif = VpnNotifications.defaults(this)
        DiagLog.init(this)
        DiagLog.i(TAG, "onCreate pid=${android.os.Process.myPid()} awgLib=$BUNDLED_VERSION")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        DiagLog.init(this)
        DiagLog.i(TAG, "onStartCommand action=${intent?.action}")
        when (intent?.action) {
            ACTION_START -> {
                notif.applyFrom(intent, this)
                val config = intent.getStringExtra(EXTRA_CONFIG)
                if (config.isNullOrBlank()) {
                    DiagLog.e(TAG, "START missing config")
                    emit("error:missing config")
                    stopSelf()
                } else {
                    startAwg(config)
                }
            }
            ACTION_STOP -> {
                if (VpnNotifications.isUserStop(intent)) emit("stopped:user")
                stopAwg()
            }
            ACTION_UPDATE_NOTIF -> {
                if (backend == null) {
                    DiagLog.i(TAG, "UPDATE_NOTIF ignored (AWG not running)")
                    stopSelf()
                } else {
                    notif.applyFrom(intent, this)
                    pushNotif()
                }
            }
            else -> DiagLog.w(TAG, "unknown action=${intent?.action}")
        }
        return START_NOT_STICKY
    }

    private fun startAwg(configJson: String) {
        emit("connecting")
        pushNotif()
        executor.execute {
            try {
                registerUpstreamWatch()
                // GoBackend already VpnService.protect()s the handshake UDP.
                // Process-wide bind to Wi‑Fi after TUN is up (TECNO/Honor
                // network-available) sent that UDP into the tunnel → rx=0.
                unbindUpstream()
                val root = JSONObject(configJson)
                val awgConf = resolveEndpoints(root.optString("awg_conf"))
                if (awgConf.isBlank() || !awgConf.contains("[Interface]")) {
                    throw IllegalArgumentException("missing awg_conf (bytes=${awgConf.length})")
                }
                val preview = awgConf
                    .lineSequence()
                    .filter { line ->
                        val t = line.trim()
                        t.startsWith("[") ||
                            t.startsWith("Address") ||
                            t.startsWith("DNS") ||
                            t.startsWith("Endpoint") ||
                            t.startsWith("Jc") ||
                            t.startsWith("Jmin") ||
                            t.startsWith("Jmax") ||
                            t.startsWith("S1") ||
                            t.startsWith("S2") ||
                            t.startsWith("H1") ||
                            t.startsWith("H2") ||
                            t.startsWith("H3") ||
                            t.startsWith("H4") ||
                            t.startsWith("I1")
                    }
                    .map { line ->
                        val t = line.trim()
                        if (t.startsWith("I1", ignoreCase = true) && t.length > 56) {
                            "${t.take(56)}…"
                        } else {
                            line
                        }
                    }
                    .take(24)
                    .joinToString(" | ")
                DiagLog.writeHeader(
                    this,
                    mapOf(
                        "event" to "startAwg",
                        "coreId" to "amneziaWg",
                        "confBytes" to awgConf.length.toString(),
                        "process" to ":awg",
                        "awgLib" to BUNDLED_VERSION,
                        "confPreview" to preview,
                    ),
                )
                DiagLog.i(TAG, "parsing awg_conf…")
                val parsed = Config.parse(
                    ByteArrayInputStream(awgConf.toByteArray(StandardCharsets.UTF_8)),
                )
                val dnsLine = awgConf.lineSequence()
                    .map { it.trim() }
                    .firstOrNull { it.startsWith("DNS", ignoreCase = true) }
                val iface = parsed.getInterface()
                val i1Raw = iface.specialJunkI1.orElse(null)
                DiagLog.i(
                    TAG,
                    "parsed peers=${parsed.peers.size} " +
                        "addrs=${iface.addresses.size} " +
                        "dns=${dnsLine ?: "missing"} " +
                        "jc=${iface.junkPacketCount.orElse(null)} " +
                        "h1=${iface.initPacketMagicHeader.orElse(null)} " +
                        "i1chars=${(i1Raw as? CharSequence)?.length ?: 0}",
                )
                val b = GoBackend(applicationContext, NoopTunnelActionHandler())
                backend = b
                DiagLog.i(TAG, "GoBackend.setState UP…")
                b.setState(tunnel, Tunnel.State.UP, parsed)
                DiagLog.i(TAG, "GoBackend.setState UP returned ok")
                listOf(3_000L, 10_000L).forEach { delayMs ->
                    mainHandler.postDelayed({
                        if (backend !== b) return@postDelayed
                        runCatching {
                            val stats = b.getStatistics(tunnel)
                            DiagLog.i(
                                TAG,
                                "handshake stats t=${delayMs}ms rx=${stats.totalRx()} tx=${stats.totalTx()}",
                            )
                        }.onFailure {
                            DiagLog.w(TAG, "handshake stats: ${it.message}")
                        }
                    }, delayMs)
                }
                mainHandler.post { markConnected() }
            } catch (t: Throwable) {
                val detail = when (t) {
                    is BadConfigException ->
                        "BadConfig section=${t.section} location=${t.location} " +
                            "reason=${t.reason} msg=${t.message}"
                    is BackendException ->
                        "BackendException reason=${t.reason} msg=${t.message}"
                    else -> "${t.javaClass.simpleName}: ${t.message}"
                }
                DiagLog.e(TAG, "start failed: $detail", t)
                emit("error:$detail")
                mainHandler.post {
                    stopForegroundCompat()
                    stopSelf()
                }
            }
        }
    }

    /**
     * Handshake DNS must not go through the tunnel. Replace hostname Endpoints
     * with IPv4 before GoBackend.setState.
     */
    private fun resolveEndpoints(conf: String): String {
        val re = Regex("""(?im)^(\s*Endpoint\s*=\s*)(\S+?)(:\d+)\s*$""")
        return re.replace(conf) { m ->
            val host = m.groupValues[2].trim().removePrefix("[").removeSuffix("]")
            val port = m.groupValues[3]
            if (host.matches(Regex("""^\d{1,3}(\.\d{1,3}){3}$"""))) {
                return@replace m.value
            }
            val ip = runCatching {
                InetAddress.getAllByName(host)
                    .firstOrNull { it.hostAddress?.contains(':') != true }
                    ?.hostAddress
            }.onFailure {
                DiagLog.w(
                    TAG,
                    "endpoint resolve threw host=$host ${it.javaClass.simpleName}: ${it.message}",
                )
            }.getOrNull()
            if (ip.isNullOrBlank()) {
                DiagLog.w(TAG, "endpoint resolve failed host=$host")
                m.value
            } else {
                DiagLog.i(TAG, "endpoint resolved $host -> $ip$port")
                "${m.groupValues[1]}$ip$port"
            }
        }
    }

    private fun unbindUpstream() {
        val cm = getSystemService(ConnectivityManager::class.java) ?: return
        runCatching { cm.bindProcessToNetwork(null) }
    }

    private fun registerUpstreamWatch() {
        if (upstreamCallback != null) return
        val cm = getSystemService(ConnectivityManager::class.java) ?: return
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                unbindUpstream()
                DiagLog.i(TAG, "upstream available, cleared process bind")
            }

            override fun onLost(network: Network) {
                unbindUpstream()
                DiagLog.i(TAG, "upstream lost, cleared process bind")
            }
        }
        upstreamCallback = cb
        runCatching { cm.registerDefaultNetworkCallback(cb) }
    }

    private fun unregisterUpstreamWatch() {
        val cb = upstreamCallback ?: return
        upstreamCallback = null
        val cm = getSystemService(ConnectivityManager::class.java) ?: return
        runCatching { cm.unregisterNetworkCallback(cb) }
    }

    private fun stopAwg() {
        DiagLog.i(TAG, "stopAwg")
        unregisterUpstreamWatch()
        unbindUpstream()
        emit("disconnected")
        runCatching {
            backend?.setState(tunnel, Tunnel.State.DOWN, null)
        }.onFailure { DiagLog.e(TAG, "stop setState failed", it) }
        backend = null
        stopForegroundCompat()
        Process.killProcess(Process.myPid())
    }

    private fun emit(value: String) {
        DiagLog.i(TAG, "status=$value")
        VpnStatusStore.write(this, value)
        mainHandler.post {
            runCatching { VpnMasteryService.statusSink?.success(value) }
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

    private fun stopForegroundCompat() {
        VpnNotifications.stopForeground(this)
    }

    override fun onDestroy() {
        DiagLog.i(TAG, "onDestroy")
        runCatching { backend?.setState(tunnel, Tunnel.State.DOWN, null) }
        backend = null
        stopForegroundCompat()
        super.onDestroy()
        Process.killProcess(Process.myPid())
    }
}
