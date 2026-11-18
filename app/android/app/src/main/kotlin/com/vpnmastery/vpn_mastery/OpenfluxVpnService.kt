package com.vpnmastery.vpn_mastery

import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** Isolated `:openflux` — OpenFlux client (GPL-3.0) SOCKS + hev. */
class OpenfluxVpnService : BinaryHevVpnService() {
    companion object {
        const val ACTION_START = "com.vpnmastery.vpn_mastery.OPENFLUX_START"
        const val ACTION_STOP = "com.vpnmastery.vpn_mastery.OPENFLUX_STOP"
        const val ACTION_UPDATE_NOTIF = "com.vpnmastery.vpn_mastery.OPENFLUX_UPDATE_NOTIF"
        const val SOCKS_PORT = 10816
        const val BUNDLED_VERSION = CoreVersions.OPENFLUX
    }

    override val coreId = "openflux"
    override val tag = "OpenfluxVpn"
    override val notificationId = VpnNotifications.OPENFLUX
    override val socksPort = SOCKS_PORT
    override val libFileName = "libopenflux.so"
    override val readyTimeoutMs = 30_000L
    override val startAction = ACTION_START
    override val stopAction = ACTION_STOP
    override val updateNotifAction = ACTION_UPDATE_NOTIF

    override fun launchBinary(config: String, workDir: File): Process {
        val json = JSONObject(config)
        val secret = json.optString("secret").trim()
        if (secret.length < 16) {
            throw IllegalStateException("OpenFlux secret is too short")
        }
        val socks = json.optInt("socks_port", socksPort).coerceIn(1, 65535)
        val files = writeClientFiles(workDir, json, secret, socks)
        DiagLog.i(tag, "exec socks=127.0.0.1:$socks transports=${json.optJSONArray("transports")?.length() ?: 0}")
        return execSidecar(
            workDir,
            clientArgs(files.first, files.second, json, socks),
            mapOf("HOME" to workDir.absolutePath),
        )
    }
}

internal fun writeClientFiles(
    workDir: File,
    json: JSONObject,
    secret: String,
    socks: Int,
): Pair<File, File> {
    val secretFile = File(workDir, "secret.txt")
    secretFile.writeText(secret)
    val conf = File(workDir, "client.conf")
    conf.writeText(renderClientConf(json, secretFile.absolutePath, socks))
    return conf to secretFile
}

internal fun clientArgs(conf: File, secretFile: File, json: JSONObject, socks: Int): List<String> {
    val context = json.optString("context").trim().ifEmpty { "http://openflux" }
    val codec = json.optString("codec").trim().ifEmpty { "batched" }
    return listOf(
        "--config", conf.absolutePath,
        "--role", "client",
        "--inbound", "socks5",
        "--negotiate",
        "--codec", codec,
        "--socks5", "127.0.0.1:$socks",
        "--encryption-key-file", secretFile.absolutePath,
        "--session-context", context,
    )
}

internal fun renderClientConf(json: JSONObject, secretPath: String, socks: Int): String {
    val context = json.optString("context").trim().ifEmpty { "http://openflux" }
    val codec = json.optString("codec").trim().ifEmpty { "batched" }
    val buf = StringBuilder()
    buf.append("[Interface]\n")
    buf.append("Role = client\n")
    buf.append("Inbound = socks5\n")
    buf.append("Codec = ").append(codec).append('\n')
    buf.append("Socks5 = 127.0.0.1:").append(socks).append('\n')
    buf.append("EncryptionKeyFile = ").append(secretPath).append('\n')
    buf.append("URL = ").append(context).append('\n')
    buf.append("SessionContext = ").append(context).append('\n')
    val transports = json.optJSONArray("transports") ?: JSONArray()
    for (i in 0 until transports.length()) {
        val item = transports.optJSONObject(i) ?: continue
        val type = item.optString("type").trim()
        if (type.isEmpty()) continue
        val name = item.optString("name").trim().ifEmpty { type }
        val priority = item.optInt("priority", 50)
        buf.append("\n[Transport \"").append(name).append("\"]\n")
        buf.append("Type = ").append(type).append('\n')
        buf.append("Priority = ").append(priority).append('\n')
        val dial = item.optString("dial").trim()
        val url = item.optString("url").trim()
        if (dial.isNotEmpty()) buf.append("Dial = ").append(dial).append('\n')
        if (url.isNotEmpty()) buf.append("URL = ").append(url).append('\n')
    }
    return buf.toString()
}
