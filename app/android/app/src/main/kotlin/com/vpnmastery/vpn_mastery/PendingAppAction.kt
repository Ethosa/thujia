package com.vpnmastery.vpn_mastery

import android.content.Intent
import io.flutter.plugin.common.EventChannel

/** One-shot connect / disconnect / import requested by a tile, shortcut, or share. */
object PendingAppAction {
    const val EXTRA_ACTION = "thujia.action"
    const val EXTRA_TEXT = "thujia.text"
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

    fun capture(intent: Intent?): Boolean {
        if (intent == null) return false
        val extra = intent.getStringExtra(EXTRA_ACTION)
        if (extra == "connect" || extra == "disconnect" || extra == "import") {
            val body = intent.getStringExtra(EXTRA_TEXT)
                ?: intent.getStringExtra(Intent.EXTRA_TEXT)
                ?: intent.dataString
            offer(extra, if (extra == "import") body else null)
            return true
        }
        when (intent.action) {
            ACTION_CONNECT -> {
                offer("connect")
                return true
            }
            ACTION_DISCONNECT -> {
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
