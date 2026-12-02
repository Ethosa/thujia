package com.vpnmastery.vpn_mastery

import io.nekohasekai.libbox.BridgeOptions
import io.nekohasekai.libbox.BridgeSession
import io.nekohasekai.libbox.CommandServerHandler
import io.nekohasekai.libbox.NeighborUpdateListener
import io.nekohasekai.libbox.PlatformInterface
import io.nekohasekai.libbox.PlatformUser
import io.nekohasekai.libbox.ShellSession
import io.nekohasekai.libbox.StringIterator

/**
 * Safe defaults for the libbox 1.14 platform surface that Thujia does not use
 * (SSH server shell, Tailscale, bridges, neighbor tables, crash triggers).
 * Each method either reports "not supported" or is a no-op, so libbox falls
 * back to its own implementation instead of calling into half-built Kotlin.
 */
internal interface LibboxPlatformDefaults : PlatformInterface, CommandServerHandler {
    override fun cancelNotification(identifier: String?, typeID: Int) {}

    override fun startNeighborMonitor(listener: NeighborUpdateListener?) {}

    override fun closeNeighborMonitor(listener: NeighborUpdateListener?) {}

    override fun registerMyInterface(name: String?) {}

    // sing-box-extended adds interface binding. Thujia only uses
    // auto_detect_interface + protect(), so there is nothing to bind here.
    override fun bindInterfaceControl(fd: Int, interfaceName: String?) {}

    override fun usePlatformShell(): Boolean = false

    override fun checkPlatformShell() {
        throw UnsupportedOperationException("platform shell is not supported")
    }

    override fun openShellSession(
        user: PlatformUser?,
        command: String?,
        environ: StringIterator?,
        term: String?,
        rows: Int,
        cols: Int,
    ): ShellSession {
        throw UnsupportedOperationException("platform shell is not supported")
    }

    override fun lookupUser(username: String?): PlatformUser {
        throw UnsupportedOperationException("user lookup is not supported")
    }

    override fun lookupSFTPServer(): String {
        throw UnsupportedOperationException("SFTP server is not supported")
    }

    override fun readSystemSSHHostKey(): String {
        throw UnsupportedOperationException("SSH host key is not available")
    }

    override fun tailscaleHostname(): String = ""

    override fun usePlatformBridge(): Boolean = false

    override fun createBridge(options: BridgeOptions?): BridgeSession {
        throw UnsupportedOperationException("platform bridge is not supported")
    }

    // CommandServerHandler (1.14)
    override fun triggerNativeCrash() {}

    override fun connectSSHAgent(): Int {
        throw UnsupportedOperationException("SSH agent is not supported")
    }
}
