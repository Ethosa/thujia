package com.vpnmastery.vpn_mastery

import android.content.Context
import java.io.File

/** Cross-process VPN status (main ↔ :xray). */
object VpnStatusStore {
    private const val FILE = "vpn_ui_status.txt"

    fun write(context: Context, status: String) {
        runCatching {
            File(context.applicationContext.filesDir, FILE).writeText(status)
        }
    }

    fun read(context: Context): String {
        return runCatching {
            val f = File(context.applicationContext.filesDir, FILE)
            if (f.exists()) f.readText().trim() else "disconnected"
        }.getOrDefault("disconnected")
    }
}
