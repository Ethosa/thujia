package com.vpnmastery.vpn_mastery

import org.json.JSONObject
import java.io.File

/** Isolated `:csqtt` — amurcanov CSQTT (PolyForm Noncommercial) SOCKS + hev. */
class CsqttVpnService : BinaryHevVpnService() {
    companion object {
        const val ACTION_START = "com.vpnmastery.vpn_mastery.CSQTT_START"
        const val ACTION_STOP = "com.vpnmastery.vpn_mastery.CSQTT_STOP"
        const val ACTION_UPDATE_NOTIF = "com.vpnmastery.vpn_mastery.CSQTT_UPDATE_NOTIF"
        const val SOCKS_PORT = 10815
        const val BUNDLED_VERSION = CoreVersions.CSQTT
    }

    override val coreId = "csqtt"
    override val tag = "CsqttVpn"
    override val notificationId = VpnNotifications.CSQTT
    override val socksPort = SOCKS_PORT
    override val libFileName = "libcsqtt.so"
    override val readyTimeoutMs = 45_000L
    override val startAction = ACTION_START
    override val stopAction = ACTION_STOP
    override val updateNotifAction = ACTION_UPDATE_NOTIF

    override fun launchBinary(config: String, workDir: File): Process {
        val json = JSONObject(config)
        val peer = json.optString("peer").trim()
        val hashes = json.optString("hashes").trim()
        val password = json.optString("password").trim()
        val workers = json.optInt("workers", 18).coerceIn(9, 126)
        if (peer.isEmpty() || hashes.isEmpty() || password.isEmpty()) {
            throw IllegalStateException("CSQTT needs peer, hashes and password")
        }
        val socks = "127.0.0.1:$socksPort"
        val udp = json.optInt("udp_listen_port", 9010).coerceIn(1024, 65535)
        DiagLog.i(tag, "exec peer=$peer workers=$workers hashes=${hashes.split(',').size} udp=$udp")
        return execSidecar(
            workDir,
            listOf(
                "-peer", peer,
                "-n", workers.toString(),
                "-listen", "127.0.0.1:$udp",
                "-vk", hashes,
                "-vk-hash-mode", "manual",
                "-password", password,
                "-vk-auth-mode", "vkcalls",
                "-captcha-mode", "auto",
                "-obfs", "video",
                "-turn-transport", "udp",
                "-fingerprint", "firefox",
                "-socks", socks,
            ),
            mapOf("HOME" to workDir.absolutePath),
        )
    }
}
