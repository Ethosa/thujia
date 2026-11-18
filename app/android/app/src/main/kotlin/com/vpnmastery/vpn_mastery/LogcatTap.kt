package com.vpnmastery.vpn_mastery

import java.util.concurrent.atomic.AtomicBoolean

/**
 * Copies this process's gomobile logcat (GoLog) into [DiagLog] so olcRTC
 * ICE/handshake lines survive a shared diag export.
 */
object LogcatTap {
    private val running = AtomicBoolean(false)
    @Volatile
    private var proc: java.lang.Process? = null
    @Volatile
    private var thread: Thread? = null

    fun start(diagTag: String) {
        stop()
        running.set(true)
        val pid = android.os.Process.myPid()
        thread = Thread({
            try {
                val p = ProcessBuilder(
                    "logcat",
                    "--pid=$pid",
                    "-s",
                    "GoLog:V",
                    "Go:V",
                    "libgojni:V",
                ).redirectErrorStream(true).start()
                proc = p
                p.inputStream.bufferedReader().use { reader ->
                    while (running.get() && !Thread.currentThread().isInterrupted) {
                        val line = reader.readLine()?.trim() ?: break
                        if (line.isEmpty()) continue
                        if (line.contains("DiagLog") || line.contains("/diag[")) continue
                        DiagLog.i(diagTag, line.take(800))
                    }
                }
            } catch (_: InterruptedException) {
            } catch (t: Throwable) {
                if (running.get()) DiagLog.w(diagTag, "logcat tap: ${t.message}")
            }
        }, "logcat-tap").also {
            it.isDaemon = true
            it.start()
        }
        DiagLog.i(diagTag, "logcat tap started pid=$pid")
    }

    fun stop() {
        running.set(false)
        runCatching { proc?.destroy() }
        proc = null
        thread?.interrupt()
        thread = null
    }
}
