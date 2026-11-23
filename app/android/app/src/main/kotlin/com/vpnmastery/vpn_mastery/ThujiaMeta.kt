package com.vpnmastery.vpn_mastery

import org.json.JSONObject

object ThujiaMeta {
    private val clientKeys = listOf(
        "_thujia_bypass",
        "_thujia_tun",
        "_thujia_trace",
        "_thujia_route",
        "_thujia_path",
        LocalProxyAuth.META_KEY,
    )

    fun stripClientKeys(json: JSONObject): JSONObject {
        for (key in clientKeys) json.remove(key)
        return json
    }

    /** Never pass Thujia-only keys to libbox / Xray. Throws on invalid JSON. */
    fun stripClientKeysSafe(config: String): String =
        stripClientKeys(JSONObject(config)).toString()

    /** Hide proxy secrets in diagnostic URIs. */
    fun redactUri(uri: String): String =
        uri.replace(
            Regex(
                "([?&](secret|password|passwd|token|uuid|key|auth|user|username|obfs|" +
                    "obfs-password|obfs_password|psk|short_id|shortId|private_key|private-key)=)[^&]*",
                RegexOption.IGNORE_CASE,
            ),
            "$1***",
        )

    /**
     * Credentials in a share link live in the userinfo, not in the query:
     * `vless://<uuid>@host:443`, `hysteria2://<password>@host`, `ss://<b64>@host`.
     * Blank that part before a URI reaches the diag ring.
     */
    fun redactUriUserInfo(uri: String): String =
        redactUri(uri.replace(Regex("^([a-zA-Z0-9+.-]+://)[^/@?#]*@"), "$1***@"))

    /**
     * Android [JSONObject.toString] emits `\/` for every `/`. Mihomo parses the
     * file as YAML, and `\/` is an unknown YAML escape (`Parse config error`).
     */
    fun yamlSafeJson(json: JSONObject): String =
        json.toString().replace("\\/", "/")

    fun trace(config: String): Boolean = runCatching {
        JSONObject(config).optBoolean("_thujia_trace", false)
    }.getOrDefault(false)

    fun verboseLibbox(config: String): Boolean {
        if (trace(config)) return true
        val log = runCatching { JSONObject(config).optJSONObject("log") }.getOrNull()
            ?: return false
        val level = log.optString("level")
        val xray = log.optString("loglevel")
        return level.equals("debug", ignoreCase = true) ||
            level.equals("trace", ignoreCase = true) ||
            xray.equals("debug", ignoreCase = true)
    }

    fun hevLogLevel(config: String): String =
        if (trace(config) || verboseLibbox(config)) "debug" else "warn"
}
