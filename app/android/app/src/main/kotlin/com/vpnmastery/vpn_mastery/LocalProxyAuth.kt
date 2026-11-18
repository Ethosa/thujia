package com.vpnmastery.vpn_mastery

import org.json.JSONObject
import java.net.Authenticator
import java.net.PasswordAuthentication

/**
 * Username/password on the live core's loopback SOCKS inbound (set by Dart,
 * see local_proxy_auth.dart). Without it any app on the phone could use the
 * tunnel or read the server's exit IP from 127.0.0.1.
 */
data class LocalProxyAuth(val username: String, val password: String) {
    companion object {
        const val META_KEY = "_thujia_socks_auth"
        private val safe = Regex("^[0-9A-Za-z]{1,128}$")

        /** Reads the meta block Dart adds to the live config. */
        fun fromConfig(config: String): LocalProxyAuth? = runCatching {
            val m = JSONObject(config).optJSONObject(META_KEY) ?: return null
            of(m.optString("username"), m.optString("password"))
        }.getOrNull()

        fun of(user: String?, pass: String?): LocalProxyAuth? {
            if (user == null || pass == null) return null
            // Goes into hev YAML unquoted: allow plain tokens only.
            if (!safe.matches(user) || !safe.matches(pass)) return null
            return LocalProxyAuth(user, pass)
        }

        /** hev-socks5-tunnel `socks5:` lines (empty when there is no auth). */
        fun hevYamlLines(auth: LocalProxyAuth?): String =
            if (auth == null) "" else "  username: '${auth.username}'\n  password: '${auth.password}'\n"

        @Volatile private var javaSocks: LocalProxyAuth? = null

        /**
         * Java's SOCKS client (Proxy.Type.SOCKS) asks [Authenticator] for
         * credentials; answer only for loopback proxies.
         */
        @Synchronized
        fun useForJavaSocks(auth: LocalProxyAuth?) {
            if (auth == null || javaSocks == auth) return
            javaSocks = auth
            Authenticator.setDefault(object : Authenticator() {
                override fun getPasswordAuthentication(): PasswordAuthentication? {
                    val a = javaSocks ?: return null
                    val host = requestingHost ?: requestingSite?.hostAddress
                    if (host != "127.0.0.1" && host != "localhost") return null
                    return PasswordAuthentication(a.username, a.password.toCharArray())
                }
            })
        }
    }
}
