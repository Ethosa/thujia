package com.vpnmastery.vpn_mastery

import android.content.Context
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.net.InetSocketAddress
import java.net.Socket
import java.net.URL
import javax.net.ssl.SSLSocket

/** Ephemeral SOCKS5 latency probe for sidecar cores (qwdtt / csqtt / openflux / olcrtc). */
object SidecarSocksProbe {
    private const val TAG = "SidecarProbe"
    private const val VERIFY_URL = "https://www.gstatic.com/generate_204"
    private const val VERIFY_FALLBACK_URL = "https://cp.cloudflare.com/generate_204"

    private fun verifySocks(url: String, socksPort: Int, auth: LocalProxyAuth?): Boolean {
        if (url.contains("generate_204") || url.contains("generate204")) return true
        for (verifyUrl in listOf(VERIFY_URL, VERIFY_FALLBACK_URL)) {
            if (socks5HttpMs(verifyUrl, socksPort, auth) != null) return true
        }
        return false
    }

    fun liveProbe(
        url: String,
        socksPort: Int,
        measureSpeed: Boolean = false,
        auth: LocalProxyAuth? = null,
    ): Pair<Int?, Double?> {
        LocalProxyAuth.useForJavaSocks(auth)
        var ms = runCatching {
            socks5HttpMs(url, socksPort, auth) ?: socksHttpHeadMs(url, socksPort)
        }.getOrNull()
        if (ms != null && !verifySocks(url, socksPort, auth)) ms = null
        val mbps = if (measureSpeed && ms != null) socksDownloadMbps(socksPort) else null
        return ms to mbps
    }

    fun probe(
        context: Context,
        coreId: String,
        configText: String,
        socksPort: Int,
        url: String,
        measureSpeed: Boolean = false,
    ): Pair<Int?, Double?> {
        var handle: SpawnHandle? = null
        return try {
            handle = spawn(context, coreId, configText, socksPort) ?: return null to null
            drain(handle.process, coreId)
            waitForPort(handle.process, socksPort, timeoutMs = waitMs(coreId), coreId = coreId)
            // qWDTT can password-protect its loopback SOCKS; other sidecars
            // (still open) have no auth field and yield null.
            val auth = LocalProxyAuth.fromConfig(configText)
            LocalProxyAuth.useForJavaSocks(auth)
            var ms = socks5HttpMs(url, socksPort, auth) ?: socksHttpHeadMs(url, socksPort)
            if (ms != null && !verifySocks(url, socksPort, auth)) ms = null
            val mbps = if (measureSpeed && ms != null) socksDownloadMbps(socksPort) else null
            ms to mbps
        } catch (t: Throwable) {
            DiagLog.w(TAG, "$coreId probe failed: ${t.message}")
            null to null
        } finally {
            handle?.process?.let { p ->
                runCatching { p.destroy() }
                runCatching { p.waitFor() }
                if (p.isAlive) runCatching { p.destroyForcibly() }
            }
            handle?.tempFiles?.forEach { f ->
                runCatching { if (f.isDirectory) f.deleteRecursively() else f.delete() }
            }
        }
    }

    private data class SpawnHandle(
        val process: Process,
        val tempFiles: List<File> = emptyList(),
    )

    private fun spawn(
        context: Context,
        coreId: String,
        configText: String,
        socksPort: Int,
    ): SpawnHandle? {
        return when (coreId) {
            "qwdtt" -> spawnQwdtt(context, configText, socksPort)
            "csqtt" -> spawnCsqtt(context, configText, socksPort)
            "openflux" -> spawnOpenflux(context, configText, socksPort)
            "mihomo" -> spawnMihomo(context, configText, socksPort)
            "olcrtc" -> spawnOlcrtc(context, configText, socksPort)
            else -> null
        }
    }

    private fun spawnQwdtt(context: Context, configText: String, socksPort: Int): SpawnHandle? {
        val lib = File(context.applicationInfo.nativeLibraryDir, "libqwdtt.so")
        if (!lib.exists()) return null
        val json = runCatching { JSONObject(configText) }.getOrNull() ?: return null
        val peer = json.optString("peer").trim()
        val hashes = json.optString("hashes").trim()
        val password = json.optString("password").trim()
        val workers = json.optInt("workers", 16).coerceIn(4, 108)
        if (peer.isEmpty() || hashes.isEmpty() || password.isEmpty()) return null
        val socks = "127.0.0.1:$socksPort"
        val udp = json.optInt("udp_listen_port", 9100).coerceIn(1024, 65535)
        val auth = LocalProxyAuth.fromConfig(configText)
        val args = mutableListOf(
            "-mode", "socks",
            "-socks", socks,
            "-listen", "127.0.0.1:$udp",
            "-peer", peer,
            "-vk", hashes,
            "-password", password,
            "-n", workers.toString(),
            "-vk-auth", "anonymous",
            "-captcha-mode", "auto",
        )
        if (auth != null) {
            args += listOf(
                "-socks-auth",
                "-socks-user", auth.username,
                "-socks-pass", auth.password,
            )
        }
        val proc = execNative(
            context,
            lib,
            args,
            mapOf("HOME" to context.filesDir.absolutePath),
        )
        return SpawnHandle(proc)
    }

    private fun spawnCsqtt(context: Context, configText: String, socksPort: Int): SpawnHandle? {
        val lib = File(context.applicationInfo.nativeLibraryDir, "libcsqtt.so")
        if (!lib.exists()) return null
        val json = runCatching { JSONObject(configText) }.getOrNull() ?: return null
        val peer = json.optString("peer").trim()
        val hashes = json.optString("hashes").trim()
        val password = json.optString("password").trim()
        val workers = json.optInt("workers", 18).coerceIn(9, 126)
        if (peer.isEmpty() || hashes.isEmpty() || password.isEmpty()) return null
        val socks = "127.0.0.1:$socksPort"
        val udp = json.optInt("udp_listen_port", 9210).coerceIn(1024, 65535)
        val proc = execNative(
            context,
            lib,
            listOf(
                "-peer", peer,
                "-n", workers.toString(),
                "-listen", "127.0.0.1:$udp",
                "-vk", hashes,
                "-vk-hash-mode", "manual",
                "-password", password,
                "-vk-auth-mode", "vkcalls",
                "-captcha-mode", "auto",
                "-obfs", "video",
                "-turn-transport", "udp",
                "-fingerprint", "firefox",
                "-socks", socks,
            ),
            mapOf("HOME" to context.filesDir.absolutePath),
        )
        return SpawnHandle(proc)
    }

    private fun spawnOpenflux(context: Context, configText: String, socksPort: Int): SpawnHandle? {
        val lib = File(context.applicationInfo.nativeLibraryDir, "libopenflux.so")
        if (!lib.exists()) return null
        val json = runCatching { JSONObject(configText) }.getOrNull() ?: return null
        val secret = json.optString("secret").trim()
        if (secret.length < 16) return null
        val workDir = File(context.cacheDir, "openflux_probe_$socksPort").apply {
            deleteRecursively()
            mkdirs()
        }
        val files = writeClientFiles(workDir, json, secret, socksPort)
        val proc = execNative(
            context,
            lib,
            clientArgs(files.first, files.second, json, socksPort),
            mapOf("HOME" to workDir.absolutePath),
            workDir,
        )
        return SpawnHandle(proc, listOf(workDir))
    }

    private fun spawnMihomo(context: Context, configText: String, socksPort: Int): SpawnHandle? {
        val lib = File(context.applicationInfo.nativeLibraryDir, "libmihomo.so")
        if (!lib.exists()) return null
        val json = runCatching { JSONObject(configText) }.getOrNull() ?: return null
        json.put("socks-port", socksPort)
        json.put("tun", JSONObject().put("enable", false))
        val dir = File(context.cacheDir, "mihomo_probe_${System.currentTimeMillis()}").apply { mkdirs() }
        GeodataSync.copyDat(context, dir)
        val cfg = File(dir, "config.yaml")
        cfg.writeText(ThujiaMeta.yamlSafeJson(ThujiaMeta.stripClientKeys(json)))
        val proc = execNative(
            context,
            lib,
            listOf("-d", dir.absolutePath, "-f", cfg.absolutePath),
            mapOf("HOME" to dir.absolutePath),
        )
        return SpawnHandle(proc, listOf(cfg, dir))
    }

    private fun spawnOlcrtc(context: Context, configText: String, socksPort: Int): SpawnHandle? {
        // olcRTC is gomobile Runtime — through-ping uses live SOCKS when connected.
        return null
    }

    private fun execNative(
        context: Context,
        bin: File,
        args: List<String>,
        env: Map<String, String>,
        workDir: File = context.filesDir,
    ): Process {
        fun start(cmd: List<String>): Process {
            val pb = ProcessBuilder(cmd)
            pb.directory(workDir)
            pb.redirectErrorStream(true)
            pb.environment().putAll(env)
            return pb.start()
        }
        return try {
            start(listOf(bin.absolutePath) + args)
        } catch (e: IOException) {
            val msg = e.message ?: ""
            if (!msg.contains("Permission denied") && !msg.contains("error=13")) throw e
            val linker = File("/system/bin/linker64")
            if (!linker.exists()) throw e
            start(listOf(linker.absolutePath, bin.absolutePath) + args)
        }
    }

    private fun waitMs(coreId: String): Long = when (coreId) {
        "qwdtt", "csqtt", "openflux" -> 12_000L
        "olcrtc" -> 8_000L
        else -> 6_000L
    }

    private fun drain(proc: Process, coreId: String) {
        Thread({
            runCatching {
                proc.inputStream.bufferedReader().useLines { lines ->
                    lines.forEach { line ->
                        val t = line.trim()
                        if (t.isNotEmpty()) DiagLog.i(TAG, "$coreId: ${t.take(400)}")
                    }
                }
            }
        }, "thujia-probe-$coreId-log").apply {
            isDaemon = true
            start()
        }
    }

    private fun waitForPort(proc: Process, port: Int, timeoutMs: Long, coreId: String) {
        val deadline = System.currentTimeMillis() + timeoutMs
        var last: Exception? = null
        while (System.currentTimeMillis() < deadline) {
            if (!proc.isAlive) {
                throw IllegalStateException("$coreId exited before SOCKS :$port")
            }
            try {
                Socket().use { s ->
                    s.connect(InetSocketAddress("127.0.0.1", port), 250)
                }
                return
            } catch (e: Exception) {
                last = e
                Thread.sleep(200)
            }
        }
        throw IllegalStateException("SOCKS :$port not ready: ${last?.message}")
    }

    private fun socks5HttpMs(urlText: String, socksPort: Int, auth: LocalProxyAuth? = null): Int? {
        val url = URL(urlText)
        val host = url.host ?: return null
        val path = buildString {
            append(url.path.ifEmpty { "/" })
            if (!url.query.isNullOrEmpty()) append('?').append(url.query)
        }
        val generate204 =
            path.contains("generate_204", ignoreCase = true) ||
                path.contains("generate204", ignoreCase = true)
        val destPort: Int
        val useTls: Boolean
        destPort = if (url.port > 0) url.port else if (url.protocol == "https") 443 else 80
        useTls = url.protocol == "https"
        val t0 = System.currentTimeMillis()
        Socket().use { raw ->
            raw.connect(InetSocketAddress("127.0.0.1", socksPort), 2500)
            raw.soTimeout = 4000
            val out = raw.getOutputStream()
            val inp = raw.getInputStream()
            // Offer user/pass too: the live Xray/sing-box/mihomo inbound has it.
            out.write(if (auth == null) byteArrayOf(0x05, 0x01, 0x00) else byteArrayOf(0x05, 0x02, 0x00, 0x02))
            out.flush()
            val greet = ByteArray(2)
            if (readFully(inp, greet) != 2 || greet[0] != 0x05.toByte()) return null
            when (greet[1].toInt() and 0xff) {
                0x00 -> Unit
                0x02 -> {
                    if (auth == null) return null
                    val u = auth.username.toByteArray(Charsets.UTF_8)
                    val p = auth.password.toByteArray(Charsets.UTF_8)
                    val sub = ByteArrayOutputStream()
                    sub.write(0x01)
                    sub.write(u.size)
                    sub.write(u)
                    sub.write(p.size)
                    sub.write(p)
                    out.write(sub.toByteArray())
                    out.flush()
                    val ok = ByteArray(2)
                    if (readFully(inp, ok) != 2 || ok[1] != 0x00.toByte()) return null
                }
                else -> return null
            }
            val hb = host.toByteArray(Charsets.US_ASCII)
            val req = ByteArrayOutputStream()
            req.write(byteArrayOf(0x05, 0x01, 0x00, 0x03, hb.size.toByte()))
            req.write(hb)
            req.write(byteArrayOf((destPort ushr 8).toByte(), (destPort and 0xff).toByte()))
            out.write(req.toByteArray())
            out.flush()
            val rh = ByteArray(4)
            if (readFully(inp, rh) != 4 || rh[0] != 0x05.toByte() || rh[1] != 0x00.toByte()) {
                return null
            }
            when (rh[3].toInt() and 0xff) {
                0x01 -> skipN(inp, 6)
                0x03 -> {
                    val n = inp.read()
                    if (n <= 0) return null
                    skipN(inp, n + 2)
                }
                0x04 -> skipN(inp, 18)
                else -> return null
            }
            val stream: java.net.Socket = if (useTls) {
                val factory = javax.net.ssl.SSLContext.getDefault().socketFactory
                val ssl = factory.createSocket(raw, host, destPort, false) as SSLSocket
                ssl.startHandshake()
                ssl
            } else {
                raw
            }
            val httpOut = stream.getOutputStream()
            val httpIn = stream.getInputStream()
            val http =
                "GET $path HTTP/1.1\r\nHost: $host\r\nUser-Agent: Thujia-probe\r\nConnection: close\r\n\r\n"
            httpOut.write(http.toByteArray(Charsets.US_ASCII))
            httpOut.flush()
            val buf = ByteArray(512)
            val n = httpIn.read(buf)
            val elapsed = (System.currentTimeMillis() - t0).toInt()
            if (n <= 0) return null
            val head = String(buf, 0, n, Charsets.ISO_8859_1)
            val code = Regex("""HTTP/\d(?:\.\d)?\s+(\d+)""")
                .find(head)
                ?.groupValues
                ?.get(1)
                ?.toIntOrNull()
                ?: 0
            if (generate204 && code != 204) return null
            if (!generate204 && code !in 200..399) return null
            if (elapsed < MIN_THROUGH_PING_MS) return null
            return elapsed
        }
    }

    private fun readFully(inp: InputStream, buf: ByteArray): Int {
        var off = 0
        while (off < buf.size) {
            val n = inp.read(buf, off, buf.size - off)
            if (n <= 0) return off
            off += n
        }
        return off
    }

    private fun skipN(inp: InputStream, count: Int) {
        var left = count
        while (left > 0) {
            val skipped = inp.skip(left.toLong()).toInt()
            if (skipped > 0) {
                left -= skipped
                continue
            }
            if (inp.read() < 0) return
            left--
        }
    }

    private fun socksHttpHeadMs(urlText: String, socksPort: Int): Int? {
        val proxy = java.net.Proxy(
            java.net.Proxy.Type.SOCKS,
            InetSocketAddress("127.0.0.1", socksPort),
        )
        val url = URL(urlText)
        fun open(method: String): Int? {
            val conn = (url.openConnection(proxy) as java.net.HttpURLConnection).apply {
                connectTimeout = 2500
                readTimeout = 2500
                instanceFollowRedirects = false
                requestMethod = method
                setRequestProperty("User-Agent", "Thujia-probe")
            }
            val t0 = System.currentTimeMillis()
            return try {
                conn.connect()
                val code = runCatching { conn.responseCode }.getOrDefault(0)
                val elapsed = (System.currentTimeMillis() - t0).toInt()
                conn.disconnect()
                if (code !in 200..399) return null
                if (elapsed < MIN_THROUGH_PING_MS) return null
                elapsed
            } catch (_: Throwable) {
                runCatching { conn.disconnect() }
                null
            }
        }
        return open("HEAD") ?: open("GET")
    }

    private fun socksDownloadMbps(socksPort: Int): Double? {
        val proxy = java.net.Proxy(
            java.net.Proxy.Type.SOCKS,
            InetSocketAddress("127.0.0.1", socksPort),
        )
        val url = URL("https://speed.cloudflare.com/__down?bytes=1048576")
        val conn = (url.openConnection(proxy) as java.net.HttpURLConnection).apply {
            connectTimeout = 4000
            readTimeout = 8000
            instanceFollowRedirects = false
            requestMethod = "GET"
            setRequestProperty("User-Agent", "ThujiaSpeed/1.0")
        }
        return try {
            conn.connect()
            val code = runCatching { conn.responseCode }.getOrDefault(0)
            if (code !in 200..399) {
                conn.disconnect()
                return null
            }
            var total = 0
            var t0 = 0L
            conn.inputStream.use { input ->
                val buf = ByteArray(16 * 1024)
                while (total < 1048576) {
                    val n = input.read(buf)
                    if (n <= 0) break
                    if (t0 == 0L) t0 = System.currentTimeMillis()
                    total += n
                }
            }
            conn.disconnect()
            if (t0 == 0L || total < 8 * 1024) return null
            val elapsed = (System.currentTimeMillis() - t0).coerceAtLeast(1)
            (total.toDouble() * 8.0) / (elapsed / 1000.0) / 1_000_000.0
        } catch (_: Throwable) {
            runCatching { conn.disconnect() }
            null
        }
    }

    private const val MIN_THROUGH_PING_MS = 25
}
