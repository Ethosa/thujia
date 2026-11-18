package com.vpnmastery.vpn_mastery

import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities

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
            cm.getNetworkCapabilities(network)
                ?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true
        }
        val active = cm.activeNetwork
        return validated.firstOrNull { it == active }
            ?: validated.firstOrNull()
            ?: candidates.firstOrNull { it == active }
            ?: candidates.firstOrNull()
    }

    fun isReady(cm: ConnectivityManager): Boolean {
        val network = best(cm) ?: return false
        return cm.getNetworkCapabilities(network)
            ?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true
    }
}
