package com.vpnmastery.vpn_mastery

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.net.VpnService
import android.os.Handler
import android.os.Looper
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.atomic.AtomicInteger

/** Start / stop VPN cores from MainActivity or the QS tile. */
object VpnCoreControl {
    private val main = Handler(Looper.getMainLooper())
    private val wrapGen = AtomicInteger(0)

    fun vpnConsented(context: Context): Boolean = VpnService.prepare(context) == null

    fun startLast(context: Context): Boolean {
        val session = LastVpnSession.load(context) ?: return false
        if (!vpnConsented(context)) return false
        val sidecarId = session.sidecarCoreId
        val sidecarCfg = session.sidecarConfig
        // Honor libbox tun-over-SOCKS never delivers app TCP. Isolated hev
        // services own the TUN — even if an older session stored a wrap.
        val coreId = sidecarId?.takeIf { it.isNotBlank() } ?: session.coreId
        val config = sidecarCfg?.takeIf { it.isNotBlank() } ?: session.config
        start(
            context,
            config = config,
            title = session.title,
            coreId = coreId,
            text = session.text,
            stopLabel = session.stopLabel,
            subtext = session.subtext,
        )
        return true
    }

    fun startTunOverSocks(
        context: Context,
        tunConfig: String,
        sidecarCoreId: String,
        sidecarConfig: String,
        title: String,
        text: String?,
        stopLabel: String?,
        subtext: String? = null,
    ) {
        val app = context.applicationContext
        stopAll(app)
        val gen = wrapGen.incrementAndGet()
        app.startForegroundService(
            startIntent(
                app,
                config = sidecarConfig,
                title = title,
                coreId = sidecarCoreId,
                text = text,
                stopLabel = stopLabel,
                subtext = subtext,
                socksOnly = true,
            ),
        )
        val port = wrapSocksPort(sidecarCoreId)
        val waitMs = wrapSocksWaitMs(sidecarCoreId)
        Thread({
            val ready = waitLocalSocks(port, waitMs)
            if (gen != wrapGen.get()) {
                DiagLog.i("VpnCore", "wrap TUN start cancelled gen=$gen")
                return@Thread
            }
            if (!ready) {
                DiagLog.e(
                    "VpnCore",
                    "sidecar $sidecarCoreId SOCKS 127.0.0.1:$port not ready in ${waitMs}ms",
                )
                if (gen == wrapGen.get()) stopAll(app)
                return@Thread
            }
            if (gen != wrapGen.get()) {
                DiagLog.i("VpnCore", "wrap TUN start cancelled gen=$gen")
                return@Thread
            }
            DiagLog.i("VpnCore", "sidecar $sidecarCoreId SOCKS ready, starting TUN")
            app.startForegroundService(
                startIntent(
                    app,
                    config = tunConfig,
                    title = title,
                    coreId = "singbox",
                    text = text,
                    stopLabel = stopLabel,
                    subtext = subtext,
                ),
            )
        }, "thujia-wrap-wait").apply { isDaemon = true }.start()
    }

    fun start(
        context: Context,
        config: String,
        title: String,
        coreId: String,
        text: String?,
        stopLabel: String?,
        subtext: String? = null,
    ) {
        val app = context.applicationContext
        stopAll(app, keepCoreId = coreId)
        val intent = startIntent(app, config, title, coreId, text, stopLabel, subtext)
        app.startForegroundService(intent)
    }

    fun startIntent(
        context: Context,
        config: String,
        title: String,
        coreId: String,
        text: String?,
        stopLabel: String?,
        subtext: String? = null,
        socksOnly: Boolean = false,
    ): Intent {
        val app = context.applicationContext
        val intent = when (coreId) {
            "xray" -> Intent(app, XrayVpnService::class.java).apply {
                action = XrayVpnService.ACTION_START
                putExtra(XrayVpnService.EXTRA_CONFIG, config)
            }
            "amneziaWg" -> Intent(app, AwgVpnService::class.java).apply {
                action = AwgVpnService.ACTION_START
                putExtra(AwgVpnService.EXTRA_CONFIG, config)
            }
            "trusttunnel" -> Intent(app, TrustTunnelVpnService::class.java).apply {
                action = TrustTunnelVpnService.ACTION_START
                putExtra(TrustTunnelVpnService.EXTRA_CONFIG, config)
            }
            "olcrtc" -> Intent(app, OlcrtcVpnService::class.java).apply {
                action = OlcrtcVpnService.ACTION_START
                putExtra(OlcrtcVpnService.EXTRA_CONFIG, config)
            }
            "mieru" -> Intent(app, MieruVpnService::class.java).apply {
                action = MieruVpnService.ACTION_START
                putExtra(BinaryHevVpnService.EXTRA_CONFIG, config)
            }
            "qwdtt" -> Intent(app, QwdttVpnService::class.java).apply {
                action = QwdttVpnService.ACTION_START
                putExtra(BinaryHevVpnService.EXTRA_CONFIG, config)
            }
            "csqtt" -> Intent(app, CsqttVpnService::class.java).apply {
                action = CsqttVpnService.ACTION_START
                putExtra(BinaryHevVpnService.EXTRA_CONFIG, config)
            }
            "openflux" -> Intent(app, OpenfluxVpnService::class.java).apply {
                action = OpenfluxVpnService.ACTION_START
                putExtra(BinaryHevVpnService.EXTRA_CONFIG, config)
            }
            "mihomo" -> Intent(app, MihomoVpnService::class.java).apply {
                action = MihomoVpnService.ACTION_START
                putExtra(BinaryHevVpnService.EXTRA_CONFIG, config)
            }
            else -> Intent(app, VpnMasteryService::class.java).apply {
                action = VpnMasteryService.ACTION_START
                putExtra(VpnMasteryService.EXTRA_CONFIG, config)
                putExtra(VpnMasteryService.EXTRA_CORE_ID, coreId)
            }
        }
        VpnNotifications.putExtras(
            intent,
            title = title,
            text = text,
            subtext = subtext,
            stopLabel = stopLabel,
        )
        if (socksOnly) {
            intent.putExtra(BinaryHevVpnService.EXTRA_SOCKS_ONLY, true)
        }
        return intent
    }

    fun updateNotificationIntent(
        context: Context,
        coreId: String,
        title: String? = null,
        text: String? = null,
        subtext: String? = null,
        pingMs: Int? = null,
        connectedAtMs: Long? = null,
        stopLabel: String? = null,
    ): Intent {
        val app = context.applicationContext
        val intent = when (coreId) {
            "xray" -> Intent(app, XrayVpnService::class.java).apply {
                action = XrayVpnService.ACTION_UPDATE_NOTIF
            }
            "amneziaWg" -> Intent(app, AwgVpnService::class.java).apply {
                action = AwgVpnService.ACTION_UPDATE_NOTIF
            }
            "trusttunnel" -> Intent(app, TrustTunnelVpnService::class.java).apply {
                action = TrustTunnelVpnService.ACTION_UPDATE_NOTIF
            }
            "olcrtc" -> Intent(app, OlcrtcVpnService::class.java).apply {
                action = OlcrtcVpnService.ACTION_UPDATE_NOTIF
            }
            "mieru" -> Intent(app, MieruVpnService::class.java).apply {
                action = MieruVpnService.ACTION_UPDATE_NOTIF
            }
            "qwdtt" -> Intent(app, QwdttVpnService::class.java).apply {
                action = QwdttVpnService.ACTION_UPDATE_NOTIF
            }
            "csqtt" -> Intent(app, CsqttVpnService::class.java).apply {
                action = CsqttVpnService.ACTION_UPDATE_NOTIF
            }
            "openflux" -> Intent(app, OpenfluxVpnService::class.java).apply {
                action = OpenfluxVpnService.ACTION_UPDATE_NOTIF
            }
            "mihomo" -> Intent(app, MihomoVpnService::class.java).apply {
                action = MihomoVpnService.ACTION_UPDATE_NOTIF
            }
            else -> Intent(app, VpnMasteryService::class.java).apply {
                action = VpnMasteryService.ACTION_UPDATE_NOTIF
            }
        }
        VpnNotifications.putExtras(
            intent,
            title = title,
            text = text,
            subtext = subtext,
            stopLabel = stopLabel,
            pingMs = pingMs,
            connectedAtMs = connectedAtMs,
        )
        return intent
    }

    /** [byUser]: stop requested outside the app (tile) — services report
     *  `stopped:user` and Dart will not reconnect. */
    @Volatile
    private var stopByUser = false

    fun stopAll(context: Context, keepCoreId: String? = null, byUser: Boolean = false) {
        wrapGen.incrementAndGet()
        val app = context.applicationContext
        stopByUser = byUser
        // One process-table read for the whole sweep: every stopIsolated()
        // used to ask ActivityManager again, and this runs on the caller's
        // thread (the platform channel) on every connect and disconnect.
        val running = runningProcessNames(app)
        if (keepCoreId != "singbox") {
            app.startService(
                Intent(app, VpnMasteryService::class.java).apply {
                    action = VpnMasteryService.ACTION_STOP
                    if (byUser) putExtra(VpnNotifications.EXTRA_USER_STOP, true)
                },
            )
        }
        if (keepCoreId != "amneziaWg") {
            stopIsolated(app, ":awg", AwgVpnService::class.java, AwgVpnService.ACTION_STOP, running)
        }
        if (keepCoreId != "trusttunnel") {
            stopIsolated(
                app,
                ":tt",
                TrustTunnelVpnService::class.java,
                TrustTunnelVpnService.ACTION_STOP,
                running,
            )
        }
        if (keepCoreId != "olcrtc") {
            stopIsolated(
                app,
                ":olcrtc",
                OlcrtcVpnService::class.java,
                OlcrtcVpnService.ACTION_STOP,
                running,
            )
        }
        if (keepCoreId != "mieru") {
            stopIsolated(
                app,
                ":mieru",
                MieruVpnService::class.java,
                MieruVpnService.ACTION_STOP,
                running,
            )
        }
        if (keepCoreId != "qwdtt") {
            stopIsolated(
                app,
                ":qwdtt",
                QwdttVpnService::class.java,
                QwdttVpnService.ACTION_STOP,
                running,
            )
        }
        if (keepCoreId != "csqtt") {
            stopIsolated(
                app,
                ":csqtt",
                CsqttVpnService::class.java,
                CsqttVpnService.ACTION_STOP,
                running,
            )
        }
        if (keepCoreId != "openflux") {
            stopIsolated(
                app,
                ":openflux",
                OpenfluxVpnService::class.java,
                OpenfluxVpnService.ACTION_STOP,
                running,
            )
        }
        if (keepCoreId != "mihomo") {
            stopIsolated(
                app,
                ":mihomo",
                MihomoVpnService::class.java,
                MihomoVpnService.ACTION_STOP,
                running,
            )
        }
        if (keepCoreId != "xray") {
            stopIsolated(
                app,
                ":xray",
                XrayVpnService::class.java,
                XrayVpnService.ACTION_STOP,
                running,
            )
        }
        VpnNotifications.cancelOthers(app, keepCoreId)
        main.postDelayed({ VpnNotifications.cancelOthers(app, keepCoreId) }, 400L)
    }

    private fun wrapSocksPort(coreId: String): Int = when (coreId) {
        "mieru" -> MieruVpnService.SOCKS_PORT
        "qwdtt" -> QwdttVpnService.SOCKS_PORT
        "csqtt" -> CsqttVpnService.SOCKS_PORT
        "openflux" -> OpenfluxVpnService.SOCKS_PORT
        "mihomo" -> MihomoVpnService.SOCKS_PORT
        "olcrtc" -> 10809
        else -> 10808
    }

    private fun wrapSocksWaitMs(coreId: String): Long = when (coreId) {
        "qwdtt" -> 45_000L
        "csqtt" -> 45_000L
        "openflux" -> 30_000L
        "olcrtc" -> 60_000L
        "mieru" -> 20_000L
        "mihomo" -> 25_000L
        else -> 15_000L
    }

    private fun waitLocalSocks(port: Int, timeoutMs: Long): Boolean {
        val deadline = System.currentTimeMillis() + timeoutMs
        while (System.currentTimeMillis() < deadline) {
            try {
                Socket().use { s ->
                    s.connect(InetSocketAddress("127.0.0.1", port), 250)
                }
                return true
            } catch (_: Exception) {
                try {
                    Thread.sleep(250)
                } catch (_: InterruptedException) {
                    return false
                }
            }
        }
        return false
    }

    private fun stopIsolated(
        context: Context,
        processSuffix: String,
        cls: Class<*>,
        stopAction: String,
        running: Set<String>? = null,
    ) {
        val stopIntent = Intent(context, cls).apply {
            action = stopAction
            if (stopByUser) putExtra(VpnNotifications.EXTRA_USER_STOP, true)
        }
        val up = running?.contains("${context.packageName}$processSuffix")
            ?: isolatedProcessRunning(context, processSuffix)
        if (up) {
            DiagLog.i("VpnCore", "STOP $processSuffix")
            context.startService(stopIntent)
        } else {
            DiagLog.i("VpnCore", "stopService $processSuffix (process not listed)")
        }
        context.stopService(Intent(context, cls))
    }

    /** Null when ActivityManager is unavailable — callers then fall back per process. */
    private fun runningProcessNames(context: Context): Set<String>? = try {
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        am.runningAppProcesses?.mapTo(HashSet()) { it.processName }
    } catch (t: Throwable) {
        DiagLog.w("VpnCore", "process list failed: ${t.message}")
        null
    }

    private fun isolatedProcessRunning(context: Context, processSuffix: String): Boolean {
        val needle = "${context.packageName}$processSuffix"
        return try {
            val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
            am.runningAppProcesses?.any { it.processName == needle } == true
        } catch (t: Throwable) {
            DiagLog.w("VpnCore", "process check failed $processSuffix: ${t.message}")
            true
        }
    }
}
