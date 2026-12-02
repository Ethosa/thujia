package com.vpnmastery.vpn_mastery

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

class VpnToggleTile : TileService() {
    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            refresh()
        }
    }

    override fun onStartListening() {
        super.onStartListening()
        val filter = IntentFilter("com.vpnmastery.vpn_mastery.STATUS")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            registerReceiver(receiver, filter)
        }
        refresh()
    }

    override fun onStopListening() {
        runCatching { unregisterReceiver(receiver) }
        super.onStopListening()
    }

    override fun onClick() {
        val status = VpnStatusStore.read(this)
        val live = status.startsWith("connected") || status.startsWith("connecting")
        if (live) {
            VpnCoreControl.stopAll(this, byUser = true)
            refresh()
            return
        }
        if (VpnCoreControl.startLast(this)) {
            refresh()
            return
        }
        val launch = Intent().apply {
            // Same explicit alias as the launcher shortcuts: MainActivity is
            // exported, so a plain ACTION_CONNECT from any app is refused.
            setClassName(packageName, "$packageName.TrustedActionActivity")
            action = PendingAppAction.ACTION_CONNECT
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        val pi = PendingIntent.getActivity(
            this,
            11,
            launch,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startActivityAndCollapse(pi)
        } else {
            @Suppress("DEPRECATION")
            startActivityAndCollapse(launch)
        }
    }

    private fun refresh() {
        val tile = qsTile ?: return
        val status = VpnStatusStore.read(this)
        val connecting = status.startsWith("connecting")
        val connected = status.startsWith("connected")
        tile.state = when {
            connecting -> Tile.STATE_UNAVAILABLE
            connected -> Tile.STATE_ACTIVE
            else -> Tile.STATE_INACTIVE
        }
        tile.label = getString(R.string.tile_label)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tile.subtitle = when {
                connecting -> getString(R.string.tile_connecting)
                connected -> getString(R.string.tile_connected)
                else -> getString(R.string.tile_disconnected)
            }
        }
        tile.updateTile()
    }
}
