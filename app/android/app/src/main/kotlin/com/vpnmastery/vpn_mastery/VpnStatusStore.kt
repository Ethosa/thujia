package com.vpnmastery.vpn_mastery

import android.app.ActivityManager
import android.content.Context
import java.io.File

/** Cross-process VPN status (main ↔ :xray). */
object VpnStatusStore {
    private const val FILE = "vpn_ui_status.txt"

    fun write(context: Context, status: String) {
        // One-shot events (stopped:user …) are not a state to replay.
        if (status.startsWith("stopped:")) return
        runCatching {
            File(context.applicationContext.filesDir, FILE).writeText(status)
        }
    }

    fun read(context: Context): String {
        val app = context.applicationContext
        return runCatching {
            val f = File(app.filesDir, FILE)
            if (!f.exists()) return "disconnected"
            val status = f.readText().trim().ifEmpty { "disconnected" }
            // Reboot, or the process was killed while up: the file still says
            // connected but no tunnel process of ours is alive any more.
            if ((status == "connected" || status == "connecting") && !tunnelAlive(app)) {
                return "disconnected"
            }
            status
        }.getOrDefault("disconnected")
    }

    /** Isolated VPN processes; :probe / :probeBox never own the tunnel. */
    private val tunnelProcesses = setOf(
        ":xray", ":awg", ":tt", ":olcrtc", ":mieru", ":qwdtt", ":openflux", ":csqtt", ":mihomo",
    )

    private fun tunnelAlive(context: Context): Boolean = runCatching {
        if (VpnMasteryService.currentStatus() != "disconnected") return true
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val pkg = context.packageName
        am.runningAppProcesses.orEmpty().any { proc ->
            tunnelProcesses.any { proc.processName == pkg + it }
        }
    }.getOrDefault(true)
}
