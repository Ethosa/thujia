package com.vpnmastery.vpn_mastery

import android.content.Context
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.VpnService

/**
 * Keeps this process bound to the current default (physical) network.
 * Binding once at start left in-process cores (olcRTC) talking to a dead
 * Wi-Fi after a switch to mobile data, until the user reconnected.
 */
class UpstreamFollower(
    private val context: Context,
    private val tag: String,
    private val onNetwork: ((Network?) -> Unit)? = null,
) {
    private var callback: ConnectivityManager.NetworkCallback? = null

    @Synchronized
    fun start() {
        stop()
        val cm = context.getSystemService(ConnectivityManager::class.java) ?: return
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                val ok = runCatching { cm.bindProcessToNetwork(network) }.getOrDefault(false)
                DiagLog.i(tag, "upstream -> $network bound=$ok")
                runCatching { onNetwork?.invoke(network) }
            }

            override fun onLost(network: Network) {
                // Never stay pinned to a network that is gone (data drops
                // during a call): unbound sockets follow whatever comes next.
                if (cm.boundNetworkForProcess == network) {
                    runCatching { cm.bindProcessToNetwork(null) }
                    DiagLog.i(tag, "upstream lost $network, unbound")
                    runCatching { onNetwork?.invoke(null) }
                }
            }
        }
        // This app is excluded from its own VPN, so the default network seen
        // here is the physical one.
        runCatching { cm.registerDefaultNetworkCallback(cb) }
            .onSuccess { callback = cb }
            .onFailure { DiagLog.w(tag, "upstream follow failed: ${it.message}") }
    }

    @Synchronized
    fun stop() {
        val cb = callback ?: return
        callback = null
        val cm = context.getSystemService(ConnectivityManager::class.java) ?: return
        runCatching { cm.unregisterNetworkCallback(cb) }
    }
}

/** Shared TUN builder rules for the hev-based services. */
object TunBuilderSupport {
    /** ULA address for the hev TUN; hev answers IPv6 flows from it. */
    const val TUN_IPV6 = "fdfe:dcba:9876::1"
    private const val TUN_IPV6_PREFIX = 126

    /**
     * Route all IPv6 into the TUN. Without it IPv6-capable apps bypass the
     * VPN entirely (leak). If the proxy has no IPv6 the flow simply fails
     * inside the tunnel and apps fall back to IPv4.
     */
    fun addIpv6Catchall(builder: VpnService.Builder, tag: String) {
        runCatching {
            builder.addAddress(TUN_IPV6, TUN_IPV6_PREFIX)
            builder.addRoute("::", 0)
        }.onFailure { DiagLog.w(tag, "IPv6 route not added: ${it.message}") }
    }

    /**
     * Android forbids mixing allowed and disallowed apps on one builder.
     * - include: only the listed apps use the VPN (this app never does).
     * - otherwise: every app except this one and the listed ones.
     * An include list where nothing is installed falls back to routing all
     * apps (fail closed) instead of silently leaking.
     */
    fun applyPerApp(
        builder: VpnService.Builder,
        self: String,
        mode: String,
        packages: Collection<String>,
        tag: String,
    ) {
        if (mode == "include") {
            var added = 0
            packages.filter { it.isNotBlank() && it != self }.forEach { pkg ->
                try {
                    builder.addAllowedApplication(pkg)
                    added++
                } catch (_: PackageManager.NameNotFoundException) {
                    DiagLog.w(tag, "per-app: $pkg is not installed")
                }
            }
            if (added > 0) return
            DiagLog.w(tag, "per-app include list has no installed apps: routing all apps")
        }
        runCatching { builder.addDisallowedApplication(self) }
            .onFailure { DiagLog.w(tag, "per-app: cannot exclude self: ${it.message}") }
        if (mode != "exclude") return
        packages.filter { it.isNotBlank() && it != self }.forEach { pkg ->
            try {
                builder.addDisallowedApplication(pkg)
            } catch (_: PackageManager.NameNotFoundException) {
                DiagLog.w(tag, "per-app: $pkg is not installed")
            }
        }
    }
}
