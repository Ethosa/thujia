package com.vpnmastery.vpn_mastery

import android.content.Intent
import io.flutter.plugin.common.EventChannel

/** One-shot connect / disconnect / import requested by a tile, shortcut, or share. */
object PendingAppAction {
    const val ACTION_CONNECT = "com.vpnmastery.vpn_mastery.CONNECT"
    const val ACTION_DISCONNECT = "com.vpnmastery.vpn_mastery.DISCONNECT"

    @Volatile
    private var action: String? = null

    @Volatile
    private var text: String? = null

    @Volatile
    var sink: EventChannel.EventSink? = null

    fun offer(nextAction: String, nextText: String? = null) {
        action = nextAction
        text = nextText
        val payload = hashMapOf<String, Any?>(
            "action" to nextAction,
            "text" to nextText,
        )
        sink?.success(payload)
    }

    fun take(): Map<String, Any?>? {
        val a = action ?: return null
        val t = text
        action = null
        text = null
        return hashMapOf("action" to a, "text" to t)
    }

    /** MainActivity is exported (launcher, share, links): any app can start
     *  it with any action. Connect and disconnect are honoured only through
     *  the non-exported TrustedActionActivity alias (tile, our shortcuts), so
     *  a foreign app cannot silently raise or drop the tunnel. Imports always
     *  go through a confirmation dialog in Dart. */
    fun capture(intent: Intent?): Boolean {
        if (intent == null) return false
        val trusted = intent.component?.className?.endsWith(".TrustedActionActivity") == true
        when (intent.action) {
            ACTION_CONNECT -> {
                if (!trusted) {
                    DiagLog.w("PendingAppAction", "ignored CONNECT from an external caller")
                    return false
                }
                offer("connect")
                return true
            }
            ACTION_DISCONNECT -> {
                if (!trusted) {
                    DiagLog.w("PendingAppAction", "ignored DISCONNECT from an external caller")
                    return false
                }
                offer("disconnect")
                return true
            }
            Intent.ACTION_SEND -> {
                val body = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim().orEmpty()
                if (body.isEmpty()) return false
                offer("import", body)
                return true
            }
            Intent.ACTION_VIEW -> {
                val body = intent.dataString?.trim().orEmpty()
                if (body.isEmpty()) return false
                offer("import", body)
                return true
            }
        }
        return false
    }
}
