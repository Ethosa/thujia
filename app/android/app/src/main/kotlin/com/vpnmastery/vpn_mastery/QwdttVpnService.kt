package com.vpnmastery.vpn_mastery

import org.json.JSONObject
import java.io.File

/** Isolated `:qwdtt` — SpaceNeuroX client (GPL-3.0) SOCKS + hev. */
class QwdttVpnService : BinaryHevVpnService() {
    companion object {
        const val ACTION_START = "com.vpnmastery.vpn_mastery.QWDTT_START"
        const val ACTION_STOP = "com.vpnmastery.vpn_mastery.QWDTT_STOP"
        const val ACTION_UPDATE_NOTIF = "com.vpnmastery.vpn_mastery.QWDTT_UPDATE_NOTIF"
        const val SOCKS_PORT = 10812
        const val BUNDLED_VERSION = CoreVersions.QWDTT
    }

    override val coreId = "qwdtt"
    override val tag = "QwdttVpn"
    override val notificationId = 48
    override val socksPort = SOCKS_PORT
    override val libFileName = "libqwdtt.so"
    override val readyTimeoutMs = 45_000L
    override val startAction = ACTION_START
    override val stopAction = ACTION_STOP
    override val updateNotifAction = ACTION_UPDATE_NOTIF

    override fun launchBinary(config: String, workDir: File): Process {
        val json = JSONObject(config)
        val peer = json.optString("peer").trim()
        val hashes = json.optString("hashes").trim()
        val password = json.optString("password").trim()
        val workers = json.optInt("workers", 16).coerceIn(4, 108)
        if (peer.isEmpty() || hashes.isEmpty() || password.isEmpty()) {
            throw IllegalStateException("qWDTT needs peer, hashes and password")
        }
        val socks = "127.0.0.1:$socksPort"
        val udp = json.optInt("udp_listen_port", 9000).coerceIn(1024, 65535)
        val auth = LocalProxyAuth.fromConfig(config)
        DiagLog.i(tag, "exec peer=$peer workers=$workers hashes=${hashes.split(',').size} udp=$udp auth=${auth != null}")
        val args = mutableListOf(
            "-mode", "socks",
            "-socks", socks,
            "-listen", "127.0.0.1:$udp",
            "-peer", peer,
            "-vk", hashes,
            "-password", password,
            "-n", workers.toString(),
            "-vk-auth", "anonymous",
            "-captcha-mode", "auto",
        )
        if (auth != null) {
            args += listOf(
                "-socks-auth",
                "-socks-user", auth.username,
                "-socks-pass", auth.password,
            )
        }
        return execSidecar(
            workDir,
            args,
            mapOf("HOME" to workDir.absolutePath),
        )
    }
}
