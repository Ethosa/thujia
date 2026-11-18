package com.vpnmastery.vpn_mastery

import android.content.Context
import android.os.Build
import android.os.Process
import java.io.File
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.nio.channels.FileLock
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.CopyOnWriteArrayList

/**
 * In-memory + shared-file diagnostics across main / :xray / :awg / :tt / :olcrtc / :mieru / :qwdtt / :csqtt / :openflux / :mihomo / :probe / :probeBox.
 * File lives under the app's shared filesDir so every process appends the same ring.
 */
object DiagLog {
    private const val MAX_LINES = 8000
    private const val FILE_NAME = "thujia_diag_ring.log"
    private val lines = CopyOnWriteArrayList<String>()
    private val timeFmt = SimpleDateFormat("HH:mm:ss.SSS", Locale.US)
    private val processLabel: String by lazy {
        val name = ApplicationGetProcessName.get()
        when {
            name.endsWith(":xray") -> "xray"
            name.endsWith(":awg") -> "awg"
            name.endsWith(":tt") -> "tt"
            name.endsWith(":olcrtc") -> "olcrtc"
            name.endsWith(":mieru") -> "mieru"
            name.endsWith(":qwdtt") -> "qwdtt"
            name.endsWith(":csqtt") -> "csqtt"
            name.endsWith(":openflux") -> "openflux"
            name.endsWith(":mihomo") -> "mihomo"
            name.endsWith(":probeBox") -> "probeBox"
            name.endsWith(":probe") -> "probe"
            else -> "main"
        }
    }

    @Volatile
    private var logFile: File? = null

    fun init(context: Context) {
        if (logFile != null) return
        synchronized(this) {
            if (logFile != null) return
            val dir = File(context.applicationContext.filesDir, "diag").apply { mkdirs() }
            logFile = File(dir, FILE_NAME)
            // Seed in-memory from disk so UI sees other processes' lines after restart.
            runCatching {
                val existing = logFile?.takeIf { it.exists() }?.readLines().orEmpty()
                if (existing.isNotEmpty() && lines.isEmpty()) {
                    lines.addAll(existing.takeLast(MAX_LINES))
                }
            }
            i("diag", "init pid=${Process.myPid()} process=$processLabel")
        }
    }

    @Synchronized
    fun clear() {
        lines.clear()
        runCatching {
            logFile?.let { f ->
                FileOutputStream(f, false).use { it.channel.truncate(0) }
            }
        }
        i("diag", "log cleared")
    }

    fun d(tag: String, msg: String) = append("D", tag, msg)

    fun i(tag: String, msg: String) = append("I", tag, msg)

    fun w(tag: String, msg: String) = append("W", tag, msg)

    fun e(tag: String, msg: String) = append("E", tag, msg)

    fun e(tag: String, msg: String, t: Throwable) {
        append("E", tag, "$msg | ${t.javaClass.simpleName}: ${t.message}")
        t.stackTrace.take(12).forEach { frame ->
            append("E", tag, "  at $frame")
        }
    }

    @Synchronized
    private fun append(level: String, tag: String, msg: String) {
        // Cap huge payloads (full core JSON / domain lists) so the ring + UI stay responsive.
        val clipped =
            if (msg.length > 4000) msg.take(4000) + "…(+${msg.length - 4000} chars)" else msg
        val line = "${timeFmt.format(Date())} $level/$tag[$processLabel]: $clipped"
        lines.add(line)
        while (lines.size > MAX_LINES) {
            lines.removeAt(0)
        }
        runCatching {
            val f = logFile ?: return@runCatching
            RandomAccessFile(f, "rw").use { raf ->
                var lock: FileLock? = null
                try {
                    lock = raf.channel.lock()
                    raf.seek(raf.length())
                    raf.write((line + "\n").toByteArray(Charsets.UTF_8))
                } finally {
                    runCatching { lock?.release() }
                }
            }
            trimFile()
        }
        when (level) {
            "E" -> android.util.Log.e(tag, msg)
            "W" -> android.util.Log.w(tag, msg)
            "I" -> android.util.Log.i(tag, msg)
            else -> android.util.Log.d(tag, msg)
        }
    }

    private fun trimFile() {
        val f = logFile ?: return
        if (!f.exists() || f.length() < 2_000_000) return
        val all = f.readLines()
        if (all.size <= MAX_LINES) return
        f.writeText(all.takeLast(MAX_LINES).joinToString("\n") + "\n")
    }

    @Synchronized
    fun snapshot(): String {
        val f = logFile
        val fromFile = runCatching {
            if (f == null || !f.exists()) return@runCatching ""
            RandomAccessFile(f, "r").use { raf ->
                var lock: FileLock? = null
                try {
                    lock = raf.channel.tryLock(0, Long.MAX_VALUE, true)
                    val buf = ByteArray(raf.length().coerceAtMost(4_000_000L).toInt())
                    raf.seek(0)
                    val n = raf.read(buf)
                    if (n <= 0) "" else String(buf, 0, n, Charsets.UTF_8)
                } finally {
                    runCatching { lock?.release() }
                }
            }
        }.getOrDefault("")
        if (fromFile.isNotBlank()) return fromFile.trimEnd()
        return lines.joinToString("\n")
    }

    fun writeHeader(context: Context, extra: Map<String, String> = emptyMap()) {
        init(context)
        i("diag", "===== Thujia diagnostics =====")
        i(
            "diag",
            "time=${Date()} sdk=${Build.VERSION.SDK_INT} release=${Build.VERSION.RELEASE}",
        )
        i("diag", "device=${Build.MANUFACTURER} ${Build.MODEL}")
        i("diag", "app=${context.packageName} process=$processLabel pid=${Process.myPid()}")
        runCatching {
            val p = context.packageManager.getPackageInfo(context.packageName, 0)
            @Suppress("DEPRECATION")
            i("diag", "versionName=${p.versionName} versionCode=${p.versionCode}")
        }
        extra.forEach { (k, v) -> i("diag", "$k=$v") }
        i(
            "diag",
            "methods: see docs/METHODS_TRIED.md — xray path=hev+socks; " +
                "do not retry native Xray TUN / blind ALPN",
        )
    }

    /** Write full log to cache and return absolute path. */
    fun exportToFile(context: Context): String {
        init(context)
        val dir = File(context.cacheDir, "diag").apply { mkdirs() }
        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())
        val file = File(dir, "thujia_diag_$stamp.txt")
        file.writeText(snapshot() + "\n")
        i("diag", "exported ${file.absolutePath} (${file.length()} bytes)")
        return file.absolutePath
    }
}

/** Best-effort process name without depending on Application subclass APIs. */
private object ApplicationGetProcessName {
    fun get(): String {
        return runCatching {
            if (Build.VERSION.SDK_INT >= 28) {
                android.app.Application.getProcessName()
            } else {
                val pid = Process.myPid()
                File("/proc/$pid/cmdline").readText().trim { it <= ' ' || it == '\u0000' }
            }
        }.getOrDefault("unknown")
    }
}
