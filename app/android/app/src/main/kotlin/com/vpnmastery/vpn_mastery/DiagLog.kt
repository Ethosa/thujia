package com.vpnmastery.vpn_mastery

import android.content.Context
import android.os.Build
import android.os.Process
import java.io.File
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.text.SimpleDateFormat
import java.util.ArrayDeque
import java.util.Date
import java.util.Locale
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.atomic.AtomicLong

/**
 * In-memory + shared-file diagnostics across main / :xray / :awg / :tt / :olcrtc / :qwdtt / :csqtt / :openflux / :mihomo / :probe / :probeBox.
 * File lives under the app's shared filesDir so every process appends the same ring.
 *
 * Threading contract: [append] must never touch the disk. Callers include the
 * libbox packet-routing callback and the Android main thread; a synchronous
 * open+flock+write per line (the old implementation) stalled the tunnel and
 * froze the UI whenever trace logging was on. Writes now go through a single
 * bounded queue drained by a daemon thread, and the ring is an O(1) deque.
 */
object DiagLog {
    private const val MAX_LINES = 8000
    private const val FILE_NAME = "thujia_diag_ring.log"

    /** Rotate the file at this size; we keep the newest half. */
    private const val MAX_FILE_BYTES = 2_000_000L

    /** Bytes of history seeded into memory when a process starts. */
    private const val SEED_BYTES = 128 * 1024L

    /** Upper bound for a snapshot read, so opening Diagnostics stays cheap. */
    private const val SNAPSHOT_BYTES = 512 * 1024L

    /** Bounded queue: a trace-level burst drops lines instead of blocking. */
    private const val WRITE_QUEUE_CAPACITY = 2048

    /** Above this rate we sample (1 in 8) so one hot tunnel cannot flood logd. */
    private const val MAX_LINES_PER_SECOND = 400

    /**
     * Master switch and verbosity, pushed from Flutter (`diagLogEnabled` /
     * `diagLogLevel`). Checked before any formatting so a disabled journal
     * costs one volatile read per call, not a timestamp + string build.
     */
    @Volatile
    private var enabled = true

    @Volatile
    private var verbose = false

    fun configure(enabled: Boolean, verbose: Boolean) {
        this.enabled = enabled
        this.verbose = verbose
    }

    fun isEnabled(): Boolean = enabled

    private val ring = ArrayDeque<String>(256)
    private val ringLock = Any()

    private val pending = LinkedBlockingQueue<String>(WRITE_QUEUE_CAPACITY)
    private val dropped = AtomicLong(0)

    /** SimpleDateFormat is not thread-safe: one instance per thread. */
    private val timeFmt = ThreadLocal.withInitial {
        SimpleDateFormat("HH:mm:ss.SSS", Locale.US)
    }

    private val processLabel: String by lazy {
        val name = ApplicationGetProcessName.get()
        when {
            name.endsWith(":xray") -> "xray"
            name.endsWith(":awg") -> "awg"
            name.endsWith(":tt") -> "tt"
            name.endsWith(":olcrtc") -> "olcrtc"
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

    @Volatile
    private var writer: Thread? = null
    private val writerLock = Any()

    private var rateWindowStart = 0L
    private var rateCount = 0
    private var rateSuppressed = 0

    fun init(context: Context) {
        if (logFile != null) return
        synchronized(this) {
            if (logFile != null) return
            val dir = File(context.applicationContext.filesDir, "diag").apply { mkdirs() }
            val file = File(dir, FILE_NAME)
            logFile = file
            seedRing(file)
            startWriter()
            i("diag", "init pid=${Process.myPid()} process=$processLabel")
        }
    }

    /** Bounded read so app start is not blocked by a multi-megabyte log file. */
    private fun seedRing(file: File) {
        runCatching {
            if (!file.exists() || file.length() <= 0L) return@runCatching
            val len = file.length()
            val start = (len - SEED_BYTES).coerceAtLeast(0L)
            val text = RandomAccessFile(file, "r").use { raf ->
                raf.seek(start)
                val buf = ByteArray((len - start).toInt())
                val n = raf.read(buf)
                if (n <= 0) "" else String(buf, 0, n, Charsets.UTF_8)
            }
            if (text.isEmpty()) return@runCatching
            val body = if (start > 0L) text.substringAfter('\n', text) else text
            synchronized(ringLock) {
                if (ring.isNotEmpty()) return@synchronized
                for (line in body.lineSequence()) {
                    if (line.isEmpty()) continue
                    ring.addLast(line)
                }
                while (ring.size > MAX_LINES) ring.removeFirst()
            }
        }
    }

    @Synchronized
    fun clear() {
        synchronized(ringLock) {
            ring.clear()
            rateSuppressed = 0
            rateCount = 0
            rateWindowStart = 0L
        }
        pending.clear()
        runCatching {
            logFile?.let { f -> RandomAccessFile(f, "rw").use { it.setLength(0) } }
        }
        i("diag", "log cleared")
    }

    private val urlUserInfo = Regex("""(?i)([a-z][a-z0-9+.-]*://)[^/@\s]+@""")
    private val secretPair = Regex(
        """(?i)(password|pass|uuid|private_key|public_key|pbk|short_id|sid|secret|auth_str|auth|token|username|psk|pre_shared_key|preshared_key|private-key|public-key)("?\s*[:=]\s*"?)([^"',\s}]+)""",
    )

    /**
     * Diagnostics are shareable and also mirrored to logcat, which is
     * readable by other tooling. Redact credentials before both paths.
     */
    private fun redactSecrets(value: String): String {
        var out = urlUserInfo.replace(value) { "${it.groupValues[1]}***@" }
        out = secretPair.replace(out) {
            "${it.groupValues[1]}${it.groupValues[2]}***"
        }
        return out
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

    /**
     * Record one line. Never performs file IO on the calling thread, so it is
     * safe from the libbox routing callback and from the Android main thread.
     */
    private fun append(level: String, tag: String, msg: String) {
        if (!enabled) return
        // Debug lines are the noisy ones (per-connection trace); everything at
        // or above info is kept unless the journal is switched off entirely.
        if (level == "D" && !verbose) return
        // Cap huge payloads (full core JSON / domain lists) so the ring + UI stay responsive.
        val clipped =
            if (msg.length > 4000) msg.take(4000) + "…(+${msg.length - 4000} chars)" else msg
        val safe = redactSecrets(clipped)
        val now = System.currentTimeMillis()
        val stamp = timeFmt.get()?.format(Date(now)) ?: "??:??:??.???"
        val line = "$stamp $level/$tag[$processLabel]: $safe"
        val sampled = synchronized(ringLock) {
            if (now - rateWindowStart >= 1000L) {
                if (rateSuppressed > 0) {
                    val note =
                        "$stamp W/diag[$processLabel]: " +
                            "$rateSuppressed lines dropped (rate limit)"
                    rateSuppressed = 0
                    pushLocked(note)
                    enqueue(note)
                }
                rateWindowStart = now
                rateCount = 0
            }
            rateCount++
            if (rateCount > MAX_LINES_PER_SECOND) {
                rateSuppressed++
                // Keep a sample so a burst is still greppable.
                if (rateCount % 8 != 0) return@synchronized false
            }
            pushLocked(line)
            true
        }
        if (!sampled) {
            dropped.incrementAndGet()
            return
        }
        enqueue(line)
        when (level) {
            "E" -> android.util.Log.e(tag, safe)
            "W" -> android.util.Log.w(tag, safe)
            "I" -> android.util.Log.i(tag, safe)
            else -> android.util.Log.d(tag, safe)
        }
    }

    private fun pushLocked(line: String) {
        ring.addLast(line)
        while (ring.size > MAX_LINES) ring.removeFirst()
    }

    private fun enqueue(line: String) {
        // Nothing can be flushed until init() names the file; keep the ring only.
        if (logFile == null) return
        startWriter()
        if (!pending.offer(line)) {
            dropped.incrementAndGet()
        }
    }

    private fun startWriter() {
        if (writer != null) return
        synchronized(writerLock) {
            if (writer != null) return
            writer = Thread({ writerLoop() }, "thujia-diag-writer").apply {
                isDaemon = true
                start()
            }
        }
    }

    private fun writerLoop() {
        val batch = ArrayList<String>(128)
        while (true) {
            val first = try {
                pending.take()
            } catch (_: InterruptedException) {
                continue
            }
            batch.clear()
            batch.add(first)
            pending.drainTo(batch, 127)
            val f = logFile ?: continue
            runCatching { writeBatch(f, batch) }
        }
    }

    /**
     * O_APPEND writes are atomic per call on POSIX, so several of our processes
     * can append to the same file without a file lock (the old
     * `FileChannel.lock()` serialised them and blocked the writer for the whole
     * write, which is what stalled the UI thread).
     */
    private fun writeBatch(file: File, batch: List<String>) {
        FileOutputStream(file, true).use { out ->
            out.write(batch.joinToString("\n", postfix = "\n").toByteArray(Charsets.UTF_8))
            out.flush()
        }
        if (file.length() > MAX_FILE_BYTES) trimFile(file)
    }

    private fun trimFile(file: File) {
        val keep = MAX_FILE_BYTES / 2
        val text = RandomAccessFile(file, "r").use { raf ->
            val len = raf.length()
            if (len <= keep) return
            raf.seek(len - keep)
            val buf = ByteArray(keep.toInt())
            val n = raf.read(buf)
            if (n <= 0) return
            String(buf, 0, n, Charsets.UTF_8)
        }
        // Cut the (probably partial) first line.
        val body = text.substringAfter('\n', text)
        val tmp = File(file.parentFile, "${file.name}.${Process.myPid()}.tmp")
        runCatching {
            tmp.writeText(body + "\n")
            if (!tmp.renameTo(file)) tmp.delete()
        }.onFailure { tmp.delete() }
    }

    /**
     * Bounded read (newest [SNAPSHOT_BYTES]) so callers — including the
     * platform channel — never pay for the whole file.
     */
    fun snapshot(): String {
        val f = logFile
        val tail = runCatching {
            if (f == null || !f.exists()) return@runCatching ""
            val len = f.length()
            if (len <= 0L) return@runCatching ""
            val start = (len - SNAPSHOT_BYTES).coerceAtLeast(0L)
            RandomAccessFile(f, "r").use { raf ->
                raf.seek(start)
                val buf = ByteArray((len - start).toInt())
                val n = raf.read(buf)
                if (n <= 0) "" else String(buf, 0, n, Charsets.UTF_8)
            }
        }.getOrDefault("")
        if (tail.isNotBlank()) {
            val body = if (tail.length >= SNAPSHOT_BYTES.toInt()) {
                tail.substringAfter('\n', tail)
            } else {
                tail
            }
            return body.trimEnd()
        }
        return synchronized(ringLock) { ring.joinToString("\n") }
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
