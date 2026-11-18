package com.vpnmastery.vpn_mastery

import android.content.Context

/** Last Flutter `start` payload so the QS tile can reconnect without Dart. */
object LastVpnSession {
    private const val PREFS = "thujia_last_vpn"

    data class Session(
        val config: String,
        val title: String,
        val coreId: String,
        val text: String?,
        val stopLabel: String?,
        val subtext: String? = null,
        val sidecarCoreId: String? = null,
        val sidecarConfig: String? = null,
    )

    fun save(
        context: Context,
        config: String,
        title: String,
        coreId: String,
        text: String?,
        stopLabel: String?,
        subtext: String? = null,
        sidecarCoreId: String? = null,
        sidecarConfig: String? = null,
    ) {
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString("config", config)
            .putString("title", title)
            .putString("coreId", coreId)
            .putString("text", text)
            .putString("stopLabel", stopLabel)
            .putString("subtext", subtext)
            .putString("sidecarCoreId", sidecarCoreId)
            .putString("sidecarConfig", sidecarConfig)
            .apply()
    }

    fun load(context: Context): Session? {
        val p = context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val config = p.getString("config", null)?.takeIf { it.isNotBlank() } ?: return null
        val coreId = p.getString("coreId", "singbox") ?: "singbox"
        return Session(
            config = config,
            title = p.getString("title", "Thujia") ?: "Thujia",
            coreId = coreId,
            text = p.getString("text", null),
            stopLabel = p.getString("stopLabel", null),
            subtext = p.getString("subtext", null),
            sidecarCoreId = p.getString("sidecarCoreId", null),
            sidecarConfig = p.getString("sidecarConfig", null),
        )
    }
}
