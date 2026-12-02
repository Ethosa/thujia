package com.vpnmastery.vpn_mastery

import android.app.Service
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Process
import com.adguard.trusttunnel.AppNotifier
import com.adguard.trusttunnel.VpnService as TrustTunnelEngine
import com.adguard.trusttunnel.VpnState
import com.adguard.trusttunnel.Logger
import com.adguard.trusttunnel.log.FileLogger
import java.io.File
import java.net.InetAddress
import java.util.concurrent.Executors

/**
 * TrustTunnel controller in isolated `:tt`.
 * TUN is owned by [com.adguard.trusttunnel.VpnService].
 * Expects the official INI/TOML client config from Flutter.
 */
class TrustTunnelVpnService : Service(), AppNotifier {
    companion object {
        const val ACTION_START = "com.vpnmastery.vpn_mastery.TT_START"
        const val ACTION_STOP = "com.vpnmastery.vpn_mastery.TT_STOP"
        const val ACTION_UPDATE_NOTIF = "com.vpnmastery.vpn_mastery.TT_UPDATE_NOTIF"
        const val EXTRA_CONFIG = "config"
        const val EXTRA_TITLE = "title"
        const val EXTRA_TEXT = "text"
        const val EXTRA_STOP = "stopLabel"
        const val EXTRA_PING_MS = "pingMs"

        private const val TAG = "TrustTunnelVpn"
        const val NOTIFICATION_ID = VpnNotifications.TRUSTTUNNEL
        private const val STATUS_ACTION = "com.vpnmastery.vpn_mastery.STATUS"
        const val BUNDLED_VERSION = CoreVersions.TRUSTTUNNEL
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "vpn-mastery-tt")
    }
    private var running = false
    private lateinit var notif: VpnNotifications.Payload
    private val stopPi by lazy {
        VpnNotifications.stopIntent(this, TrustTunnelVpnService::class.java, ACTION_STOP)
    }
    @Volatile
    private var startArmed = false
    @Volatile
    private var sawConnecting = false
    @Volatile
    private var recoverySince = 0L
    private var upstreamCallback: ConnectivityManager.NetworkCallback? = null
    private val recoveryTimeoutMs = 12_000L

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        notif = VpnNotifications.defaults(this)
        DiagLog.init(this)
        DiagLog.i(TAG, "onCreate pid=${android.os.Process.myPid()} ttLib=$BUNDLED_VERSION")
        TrustTunnelEngine.initialize(this)
        FileLogger.extraSink = { level, message ->
            val clip = if (message.length > 400) message.take(400) + "…" else message
            when (level) {
                Logger.LogLevel.ERROR -> DiagLog.e("TT_native", clip)
                Logger.LogLevel.WARN -> DiagLog.w("TT_native", clip)
                else -> DiagLog.i("TT_native", clip)
            }
        }
        val queryLog = File(filesDir, "tt_query_log.dat")
        TrustTunnelEngine.setAppNotifier(queryLog, this)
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
                    startTunnel(config)
                }
            }
            ACTION_STOP -> {
                if (VpnNotifications.isUserStop(intent)) emit("stopped:user")
                stopTunnel()
            }
            ACTION_UPDATE_NOTIF -> {
                if (!running) {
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

    private fun startTunnel(config: String) {
        startArmed = true
        sawConnecting = false
        emit("connecting")
        pushNotif()
        DiagLog.writeHeader(
            this,
            mapOf(
                "event" to "startTrustTunnel",
                "coreId" to "trusttunnel",
                "confBytes" to config.length.toString(),
                "process" to ":tt",
                "ttLib" to BUNDLED_VERSION,
            ),
        )
        val preview = config
            .lineSequence()
            .map { it.trim() }
            .filter { line ->
                line.startsWith("[") ||
                    line.startsWith("hostname") ||
                    line.startsWith("addresses") ||
                    line.startsWith("upstream_protocol") ||
                    line.startsWith("custom_sni") ||
                    line.startsWith("has_ipv6") ||
                    line.startsWith("anti_dpi") ||
                    line.startsWith("name")
            }
            .take(16)
            .joinToString(" | ")
        DiagLog.i(TAG, "config preview $preview")
        if (!TrustTunnelEngine.isPrepared(this)) {
            DiagLog.e(TAG, "VPN is not prepared, native start would no-op")
            startArmed = false
            running = false
            emit("error:VPN not prepared")
            stopForegroundCompat()
            stopSelf()
            return
        }
        running = true
        recoverySince = 0L
        registerUpstreamWatch()
        executor.execute {
            try {
                // Native TT uses VpnService.protect(); process bind goes stale
                // after Wi‑Fi/cellular flip ("Machine is not on the network").
                unbindUpstream()
                val resolved = resolveEndpointAddresses(config)
                val ipv6Line = resolved.lineSequence().firstOrNull { it.trim().startsWith("has_ipv6") } ?: "?"
                val addrLine = resolved.lineSequence().firstOrNull { it.trim().startsWith("addresses") } ?: "?"
                DiagLog.i(TAG, "resolved preview $addrLine | $ipv6Line")
                TrustTunnelEngine.start(this, resolved)
            } catch (t: Throwable) {
                DiagLog.e(TAG, "start failed: ${t.message}", t)
                startArmed = false
                running = false
                emit("error:${t.message ?: t.javaClass.simpleName}")
                mainHandler.post {
                    stopForegroundCompat()
                    stopSelf()
                }
            }
        }
    }

    /**
     * Handshake DNS must not go through the TUN. Replace hostname:port in
     * `addresses` with IPv4 before native start (same idea as AWG). If only
     * IPv4 remains, force has_ipv6=false so Honor does not get a ULA + 2000::/3
     * TUN that the native engine then immediately drops.
     */
    private fun resolveEndpointAddresses(config: String): String {
        val re = Regex("""(?m)^addresses\s*=\s*\[(.*?)]\s*$""")
        val match = re.find(config) ?: return config
        val items = match.groupValues[1]
            .split(',')
            .map { it.trim().trim('"') }
            .filter { it.isNotEmpty() }
        if (items.isEmpty()) return config
        var anyIpv6 = false
        val resolved = items.map { addr ->
            val (host, port) = splitHostPort(addr)
            if (host.contains(':')) {
                anyIpv6 = true
                return@map addr
            }
            if (host.matches(Regex("""^\d{1,3}(\.\d{1,3}){3}$"""))) {
                return@map addr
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
                addr
            } else {
                DiagLog.i(TAG, "endpoint resolved $host -> $ip:$port")
                "$ip:$port"
            }
        }
        var out = config.replaceRange(
            match.range,
            "addresses = [${resolved.joinToString(", ") { "\"$it\"" }}]",
        )
        if (!anyIpv6) {
            out = out.replace(
                Regex("""(?m)^has_ipv6\s*=\s*true\s*$"""),
                "has_ipv6 = false",
            )
            out = out.replace(
                """included_routes = ["0.0.0.0/0", "2000::/3"]""",
                """included_routes = ["0.0.0.0/0"]""",
            )
        }
        return out
    }

    private fun splitHostPort(address: String): Pair<String, Int> {
        val trimmed = address.trim()
        if (trimmed.startsWith("[")) {
            val end = trimmed.indexOf(']')
            if (end > 0) {
                val host = trimmed.substring(1, end)
                val rest = trimmed.substring(end + 1)
                val port = if (rest.startsWith(":")) rest.substring(1).toIntOrNull() ?: 443 else 443
                return host to port
            }
        }
        val colon = trimmed.lastIndexOf(':')
        if (colon > 0 && colon == trimmed.indexOf(':')) {
            return trimmed.substring(0, colon) to (trimmed.substring(colon + 1).toIntOrNull() ?: 443)
        }
        return trimmed to 443
    }

    private fun bindUpstream(reason: String) {
        val cm = getSystemService(ConnectivityManager::class.java) ?: return
        val net = upstreamNetwork(cm)
        if (net == null) {
            DiagLog.w(TAG, "no upstream network ($reason)")
            return
        }
        runCatching { cm.bindProcessToNetwork(net) }
            .onSuccess { DiagLog.i(TAG, "bound process to upstream ($reason) net=$net") }
            .onFailure { DiagLog.w(TAG, "bindProcessToNetwork: ${it.message}") }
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
                bindUpstream("network available")
                DiagLog.i(TAG, "upstream available, rebound")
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

    private fun scheduleRecoveryTimeout() {
        mainHandler.removeCallbacks(recoveryTimeoutRunnable)
        mainHandler.postDelayed(recoveryTimeoutRunnable, recoveryTimeoutMs)
    }

    private val recoveryTimeoutRunnable = Runnable {
        if (!running) return@Runnable
        if (recoverySince == 0L) return@Runnable
        val elapsed = System.currentTimeMillis() - recoverySince
        if (elapsed < recoveryTimeoutMs - 500) return@Runnable
        DiagLog.e(TAG, "recovery timeout ${elapsed}ms — forcing reconnect")
        emit("error:recovery timeout")
        stopTunnel()
    }

    private fun upstreamNetwork(cm: ConnectivityManager): Network? {
        return PhysicalNetwork.best(cm)
    }

    private fun stopTunnel() {
        DiagLog.i(TAG, "stopTunnel")
        mainHandler.removeCallbacks(recoveryTimeoutRunnable)
        unregisterUpstreamWatch()
        unbindUpstream()
        startArmed = false
        running = false
        recoverySince = 0L
        TrustTunnelEngine.stop(this)
        emit("disconnected")
        stopForegroundCompat()
        Process.killProcess(Process.myPid())
    }

    override fun onStateChanged(state: Int) {
        val named = runCatching { VpnState.getByCode(state).name }.getOrElse { "code=$state" }
        DiagLog.i(TAG, "engine state=$named")
        when (runCatching { VpnState.getByCode(state) }.getOrNull()) {
            VpnState.CONNECTED -> {
                startArmed = false
                sawConnecting = true
                recoverySince = 0L
                emit("connected")
                mainHandler.post { markConnected() }
            }
            VpnState.CONNECTING,
            VpnState.RECOVERING,
            VpnState.WAITING_RECOVERY,
            VpnState.WAITING_FOR_NETWORK,
            -> {
                sawConnecting = true
                if (named == "RECOVERING" || named == "WAITING_RECOVERY") {
                    if (recoverySince == 0L) {
                        recoverySince = System.currentTimeMillis()
                    }
                    scheduleRecoveryTimeout()
                } else {
                    recoverySince = 0L
                }
                emit("connecting")
            }
            VpnState.DISCONNECTED -> {
                // setAppNotifier echoes lastState=DISCONNECTED and would
                // clobber our "connecting" before native start (1.0.28).
                if (startArmed && !sawConnecting) {
                    DiagLog.i(TAG, "ignore stale DISCONNECTED during start")
                    return
                }
                startArmed = false
                running = false
                emit("disconnected")
                dumpNativeLogTail()
            }
            null -> DiagLog.w(TAG, "unknown engine state=$state")
        }
    }

    private fun dumpNativeLogTail() {
        val log = File(filesDir, "logs/vpn.log")
        if (!log.isFile) {
            DiagLog.w(TAG, "native log missing ${log.absolutePath}")
            return
        }
        val tail = runCatching {
            log.readText(Charsets.UTF_8)
                .split('\u001E')
                .map { it.trim() }
                .filter { it.isNotEmpty() }
                .takeLast(24)
        }.getOrDefault(emptyList())
        if (tail.isEmpty()) {
            DiagLog.w(TAG, "native log empty ${log.length()} bytes")
            return
        }
        tail.forEach { line ->
            val clip = if (line.length > 300) line.take(300) + "…" else line
            DiagLog.i("TT_native", clip)
        }
    }

    override fun onConnectionInfo(info: String) {
        val clip = if (info.length > 180) info.take(180) + "…" else info
        DiagLog.d(TAG, "query $clip")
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
        startArmed = false
        running = false
        runCatching { TrustTunnelEngine.stop(this) }
        stopForegroundCompat()
        super.onDestroy()
        Process.killProcess(Process.myPid())
    }
}
