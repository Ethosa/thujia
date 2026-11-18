package com.vpnmastery.vpn_mastery

import org.json.JSONObject
import java.io.File

/** Isolated `:mieru` — official mieru client (GPL-3.0) SOCKS + hev. */
class MieruVpnService : BinaryHevVpnService() {
    companion object {
        const val ACTION_START = "com.vpnmastery.vpn_mastery.MIERU_START"
        const val ACTION_STOP = "com.vpnmastery.vpn_mastery.MIERU_STOP"
        const val ACTION_UPDATE_NOTIF = "com.vpnmastery.vpn_mastery.MIERU_UPDATE_NOTIF"
        const val SOCKS_PORT = 10811
        const val BUNDLED_VERSION = CoreVersions.MIERU
    }

    override val coreId = "mieru"
    override val tag = "MieruVpn"
    override val notificationId = 47
    override val socksPort = SOCKS_PORT
    override val libFileName = "libmieru.so"
    override val readyTimeoutMs = 20_000L
    override val startAction = ACTION_START
    override val stopAction = ACTION_STOP
    override val updateNotifAction = ACTION_UPDATE_NOTIF

    override fun launchBinary(config: String, workDir: File): Process {
        val json = ThujiaMeta.stripClientKeys(JSONObject(config))
        val cfg = File(workDir, "mieru_client.json")
        cfg.writeText(json.toString())
        DiagLog.i(tag, "config ${cfg.absolutePath} bytes=${cfg.length()}")
        return execSidecar(
            workDir,
            listOf("run"),
            mapOf(
                "MIERU_CONFIG_JSON_FILE" to cfg.absolutePath,
                "HOME" to workDir.absolutePath,
            ),
        )
    }
}
