package com.vpnmastery.vpn_mastery

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat

/** Foreground notification IDs, channels, and the shared tray builder. */
object VpnNotifications {
    const val SINGBOX = 42
    const val XRAY = 43
    const val AWG = 44
    const val TRUSTTUNNEL = 45
    const val OLCRTC = 46
    const val MIERU = 47
    const val QWDTT = 48
    const val MIHOMO = 49
    const val CSQTT = 51
    const val OPENFLUX = 52
    const val ALERT = 50

    /** Pre-1.0.45 AdGuard engine used a second tray id. Always cancel. */
    const val TRUSTTUNNEL_ENGINE_LEGACY = 1

    const val STATUS_CHANNEL_ID = "vpn_status"
    const val ALERT_CHANNEL_ID = "vpn_alerts"

    const val EXTRA_TITLE = "title"
    const val EXTRA_TEXT = "text"
    const val EXTRA_SUBTEXT = "subtext"
    const val EXTRA_STOP = "stopLabel"
    const val EXTRA_PING_MS = "pingMs"
    const val EXTRA_CONNECTED_AT_MS = "connectedAtMs"

    private val all = intArrayOf(
        TRUSTTUNNEL_ENGINE_LEGACY,
        SINGBOX,
        XRAY,
        AWG,
        TRUSTTUNNEL,
        OLCRTC,
        MIERU,
        QWDTT,
        MIHOMO,
        CSQTT,
        OPENFLUX,
        ALERT,
    )

    private val legacyChannels = arrayOf(
        "vpn_mastery",
        "vpn_mastery_status",
        "vpn_mastery_xray",
        "vpn_mastery_awg",
        "vpn_mastery_tt",
        "vpn_mastery_olcrtc",
        "vpn_mastery_mieru",
        "vpn_mastery_qwdtt",
        "vpn_mastery_mihomo",
    )

    data class Payload(
        var title: String,
        var text: String,
        var subtext: String = "",
        var stopLabel: String,
        var connectedAtMs: Long = 0L,
    ) {
        fun applyFrom(intent: Intent, context: Context) {
            intent.getStringExtra(EXTRA_TITLE)?.takeIf { it.isNotBlank() }?.let { title = it }
            intent.getStringExtra(EXTRA_SUBTEXT)?.let { subtext = it }
            intent.getStringExtra(EXTRA_STOP)?.takeIf { it.isNotBlank() }?.let { stopLabel = it }
            if (intent.hasExtra(EXTRA_CONNECTED_AT_MS)) {
                connectedAtMs = intent.getLongExtra(EXTRA_CONNECTED_AT_MS, 0L)
            }
            val extraText = intent.getStringExtra(EXTRA_TEXT)
            val pingMs = if (intent.hasExtra(EXTRA_PING_MS)) {
                intent.getIntExtra(EXTRA_PING_MS, -1)
            } else {
                -1
            }
            when {
                !extraText.isNullOrBlank() -> text = extraText
                pingMs >= 0 -> text = context.getString(R.string.notif_connected_ping, pingMs)
            }
        }
    }

    fun defaults(context: Context) = Payload(
        title = context.getString(R.string.tile_label),
        text = context.getString(R.string.notif_connecting),
        stopLabel = context.getString(R.string.shortcut_disconnect),
    )

    fun putExtras(
        intent: Intent,
        title: String? = null,
        text: String? = null,
        subtext: String? = null,
        stopLabel: String? = null,
        pingMs: Int? = null,
        connectedAtMs: Long? = null,
    ) {
        if (title != null) intent.putExtra(EXTRA_TITLE, title)
        if (text != null) intent.putExtra(EXTRA_TEXT, text)
        if (subtext != null) intent.putExtra(EXTRA_SUBTEXT, subtext)
        if (stopLabel != null) intent.putExtra(EXTRA_STOP, stopLabel)
        if (pingMs != null) intent.putExtra(EXTRA_PING_MS, pingMs)
        if (connectedAtMs != null) intent.putExtra(EXTRA_CONNECTED_AT_MS, connectedAtMs)
    }

    fun longExtra(callArg: Any?): Long? = when (callArg) {
        null -> null
        is Long -> callArg
        is Int -> callArg.toLong()
        is Number -> callArg.toLong()
        else -> callArg.toString().toLongOrNull()
    }

    @Volatile
    private var channelsReady = false

    fun ensureChannels(context: Context) {
        if (channelsReady) return
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return
        for (id in legacyChannels) {
            runCatching { nm.deleteNotificationChannel(id) }
        }
        nm.createNotificationChannel(
            NotificationChannel(
                STATUS_CHANNEL_ID,
                context.getString(R.string.notif_channel_status),
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = context.getString(R.string.notif_channel_status_desc)
                setShowBadge(false)
                setSound(null, null)
                enableVibration(false)
                lockscreenVisibility = Notification.VISIBILITY_PRIVATE
            },
        )
        nm.createNotificationChannel(
            NotificationChannel(
                ALERT_CHANNEL_ID,
                context.getString(R.string.notif_channel_alerts),
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply {
                description = context.getString(R.string.notif_channel_alerts_desc)
                setShowBadge(true)
                setSound(null, null)
                enableVibration(false)
                lockscreenVisibility = Notification.VISIBILITY_PRIVATE
            },
        )
        channelsReady = true
    }

    fun launchIntent(context: Context): PendingIntent {
        val launch = Intent(context, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        return PendingIntent.getActivity(
            context,
            0,
            launch,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    /** Set on stops the user asked for outside the app (notification, tile):
     *  the service reports `stopped:user` so Dart does not auto-reconnect. */
    const val EXTRA_USER_STOP = "com.vpnmastery.vpn_mastery.USER_STOP"

    fun isUserStop(intent: Intent?): Boolean =
        intent?.getBooleanExtra(EXTRA_USER_STOP, false) == true

    fun stopIntent(context: Context, serviceClass: Class<*>, action: String): PendingIntent {
        return PendingIntent.getService(
            context,
            1,
            Intent(context, serviceClass).apply {
                this.action = action
                putExtra(EXTRA_USER_STOP, true)
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    fun buildOngoing(
        context: Context,
        payload: Payload,
        stopIntent: PendingIntent,
    ): Notification {
        ensureChannels(context)
        val title = payload.title.ifBlank { context.getString(R.string.tile_label) }
        val text = payload.text.ifBlank { context.getString(R.string.notif_connecting) }
        val color = ContextCompat.getColor(context, R.color.notif_accent)
        val builder = NotificationCompat.Builder(context, STATUS_CHANNEL_ID)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setSmallIcon(R.drawable.ic_stat_thujia)
            .setColor(color)
            .setContentIntent(launchIntent(context))
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setPublicVersion(publicVersion(context))
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .addAction(
                android.R.drawable.ic_menu_close_clear_cancel,
                payload.stopLabel.ifBlank { context.getString(R.string.shortcut_disconnect) },
                stopIntent,
            )
        if (payload.subtext.isNotBlank()) {
            builder.setSubText(payload.subtext)
        }
        if (payload.connectedAtMs > 0L) {
            builder.setWhen(payload.connectedAtMs)
                .setShowWhen(true)
                .setUsesChronometer(true)
        } else {
            builder.setShowWhen(false).setUsesChronometer(false)
        }
        return builder.build()
    }

    /** Lock-screen copy: no node name, exit IP or latency. */
    private fun publicVersion(context: Context): Notification =
        NotificationCompat.Builder(context, STATUS_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_thujia)
            .setContentTitle(context.getString(R.string.tile_label))
            .setContentIntent(launchIntent(context))
            .setOngoing(true)
            .setSilent(true)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .build()

    fun startForeground(service: Service, id: Int, notification: Notification) {
        try {
            if (Build.VERSION.SDK_INT >= 34) {
                service.startForeground(
                    id,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
                )
            } else {
                service.startForeground(id, notification)
            }
        } catch (e: IllegalStateException) {
            // ForegroundServiceStartNotAllowedException (API 31+) is an
            // IllegalStateException. A bound VpnService keeps running without
            // FGS; crashing here would drop the tunnel instead.
            DiagLog.e("VpnNotifications", "startForeground refused: ${e.message}")
        }
    }

    fun startForeground(
        service: Service,
        id: Int,
        payload: Payload,
        stopIntent: PendingIntent,
    ) {
        startForeground(service, id, buildOngoing(service, payload, stopIntent))
    }

    fun stopForeground(service: Service) {
        service.stopForeground(Service.STOP_FOREGROUND_REMOVE)
    }

    fun showAlert(context: Context, title: String, text: String) {
        ensureChannels(context)
        val body = text.ifBlank { return }
        val n = NotificationCompat.Builder(context, ALERT_CHANNEL_ID)
            .setContentTitle(title.ifBlank { context.getString(R.string.tile_label) })
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setSmallIcon(R.drawable.ic_stat_thujia)
            .setColor(ContextCompat.getColor(context, R.color.notif_accent))
            .setContentIntent(launchIntent(context))
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_ERROR)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .build()
        NotificationManagerCompat.from(context).notify(ALERT, n)
    }

    fun cancelAlert(context: Context) {
        NotificationManagerCompat.from(context).cancel(ALERT)
    }

    fun hasPostPermission(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < 33) return true
        return ContextCompat.checkSelfPermission(
            context,
            android.Manifest.permission.POST_NOTIFICATIONS,
        ) == android.content.pm.PackageManager.PERMISSION_GRANTED
    }

    fun areEnabled(context: Context): Boolean {
        if (!hasPostPermission(context)) return false
        return NotificationManagerCompat.from(context).areNotificationsEnabled()
    }

    fun openSettings(context: Context) {
        val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
            putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        context.startActivity(intent)
    }

    fun idForCore(coreId: String?): Int? = when (coreId) {
        "singbox" -> SINGBOX
        "xray" -> XRAY
        "amneziaWg" -> AWG
        "trusttunnel" -> TRUSTTUNNEL
        "olcrtc" -> OLCRTC
        "mieru" -> MIERU
        "qwdtt" -> QWDTT
        "csqtt" -> CSQTT
        "openflux" -> OPENFLUX
        "mihomo" -> MIHOMO
        else -> null
    }

    fun cancelOthers(context: Context, keepCoreId: String?) {
        val keep = idForCore(keepCoreId)
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return
        for (id in all) {
            if (keep != null && id == keep) continue
            if (id == ALERT) continue
            nm.cancel(id)
        }
    }
}
