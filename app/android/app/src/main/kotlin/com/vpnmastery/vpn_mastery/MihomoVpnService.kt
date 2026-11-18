package com.vpnmastery.vpn_mastery

import org.json.JSONObject
import java.io.File

/** Isolated `:mihomo` — MetaCubeX mihomo (GPL-3.0) SOCKS + hev. */
class MihomoVpnService : BinaryHevVpnService() {
    companion object {
        const val ACTION_START = "com.vpnmastery.vpn_mastery.MIHOMO_START"
        const val ACTION_STOP = "com.vpnmastery.vpn_mastery.MIHOMO_STOP"
        const val ACTION_UPDATE_NOTIF = "com.vpnmastery.vpn_mastery.MIHOMO_UPDATE_NOTIF"
        const val SOCKS_PORT = 10813
        const val BUNDLED_VERSION = CoreVersions.MIHOMO
    }

    override val coreId = "mihomo"
    override val tag = "MihomoVpn"
    override val notificationId = 49
    override val socksPort = SOCKS_PORT
    override val libFileName = "libmihomo.so"
    override val readyTimeoutMs = 25_000L
    override val startAction = ACTION_START
    override val stopAction = ACTION_STOP
    override val updateNotifAction = ACTION_UPDATE_NOTIF

    override fun launchBinary(config: String, workDir: File): Process {
        val json = ThujiaMeta.stripClientKeys(JSONObject(config))
        val dir = File(workDir, "mihomo").apply { mkdirs() }
        GeodataSync.copyDat(this, dir)
        val cfg = File(dir, "config.yaml")
        cfg.writeText(ThujiaMeta.yamlSafeJson(json))
        DiagLog.i(tag, "config ${cfg.absolutePath} bytes=${cfg.length()}")
        return execSidecar(
            dir,
            listOf("-d", dir.absolutePath, "-f", cfg.absolutePath),
            mapOf("HOME" to dir.absolutePath),
        )
    }
}
