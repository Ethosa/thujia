package com.vpnmastery.vpn_mastery

import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Build

/** Select an upstream outside the VPN, preferring one Android has validated. */
internal object PhysicalNetwork {
    fun best(cm: ConnectivityManager): Network? {
        val candidates = cm.allNetworks.filter { network ->
            val caps = cm.getNetworkCapabilities(network) ?: return@filter false
            caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN) &&
                caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                cm.getLinkProperties(network)?.interfaceName != null
        }
        val validated = candidates.filter { network ->
            val caps = cm.getNetworkCapabilities(network)
            caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true &&
                !isSuspended(caps)
        }
        val active = cm.activeNetwork
        return validated.firstOrNull { it == active }
            ?: validated.firstOrNull()
            ?: candidates.firstOrNull { it == active }
            ?: candidates.firstOrNull()
    }

    fun isReady(cm: ConnectivityManager): Boolean {
        val network = best(cm) ?: return false
        val caps = cm.getNetworkCapabilities(network) ?: return false
        return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) &&
            !isSuspended(caps)
    }

    /**
     * Mobile data is suspended during a 2G/3G call (and on the non-voice SIM
     * of dual-SIM phones) but stays VALIDATED; reconnecting then only tore
     * the tunnel down in the middle of the call.
     */
    fun isSuspended(caps: NetworkCapabilities): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.P &&
            !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_SUSPENDED)
}
