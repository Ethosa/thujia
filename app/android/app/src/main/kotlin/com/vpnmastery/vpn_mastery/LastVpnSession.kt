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
            .putString("config", SecretBox.encrypt(config) ?: config)
            .putString("title", title)
            .putString("coreId", coreId)
            .putString("text", text)
            .putString("stopLabel", stopLabel)
            .putString("subtext", subtext)
            .putString("sidecarCoreId", sidecarCoreId)
            .putString("sidecarConfig", SecretBox.encrypt(sidecarConfig) ?: sidecarConfig)
            .apply()
    }

    fun load(context: Context): Session? {
        val p = context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val rawConfig = p.getString("config", null)?.takeIf { it.isNotBlank() }
            ?: return null
        val config = SecretBox.decrypt(rawConfig)?.takeIf { it.isNotBlank() }
            ?: return null
        val rawSidecar = p.getString("sidecarConfig", null)
        val sidecar = SecretBox.decrypt(rawSidecar)
        val session = Session(
            config = config,
            title = p.getString("title", "Thujia") ?: "Thujia",
            coreId = p.getString("coreId", "singbox") ?: "singbox",
            text = p.getString("text", null),
            stopLabel = p.getString("stopLabel", null),
            subtext = p.getString("subtext", null),
            sidecarCoreId = p.getString("sidecarCoreId", null),
            sidecarConfig = sidecar,
        )
        // Migrate a plaintext session from an older build.
        if (!SecretBox.isEncrypted(rawConfig) ||
            (rawSidecar != null && !SecretBox.isEncrypted(rawSidecar))
        ) {
            save(
                context,
                config = session.config,
                title = session.title,
                coreId = session.coreId,
                text = session.text,
                stopLabel = session.stopLabel,
                subtext = session.subtext,
                sidecarCoreId = session.sidecarCoreId,
                sidecarConfig = session.sidecarConfig,
            )
        }
        return session
    }
}
