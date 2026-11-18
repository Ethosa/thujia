package com.adguard.trusttunnel

import java.io.File
import java.nio.charset.StandardCharsets

/**
 * File-backed query-log ring. The 1.0.1 `libtrusttunnel_android.so` does not
 * export the native PersistentRingBuffer JNI used by later client AARs, so
 * this stays in Kotlin.
 */
class PersistentRingBuffer(
    file: File,
) {
    companion object {
        private val LOG = Logger("PersistentRingBuffer")
        private const val MAX_RECORDS = 256
        private const val SEP = '\u001E'
    }

    private val file = file
    private val lock = Any()

    fun append(data: String): Boolean = synchronized(lock) {
        return try {
            val records = (readAll()?.toMutableList() ?: mutableListOf())
            records.add(data)
            while (records.size > MAX_RECORDS) {
                records.removeAt(0)
            }
            writeAll(records)
            true
        } catch (e: Exception) {
            LOG.error("append failed: $e")
            false
        }
    }

    fun readAll(): List<String>? = synchronized(lock) {
        if (!file.exists() || file.length() == 0L) return emptyList()
        return try {
            val raw = file.readText(StandardCharsets.UTF_8)
            raw.split(SEP).map { it.trim() }.filter { it.isNotEmpty() }
        } catch (e: Exception) {
            LOG.error("readAll failed: $e")
            null
        }
    }

    fun clear() = synchronized(lock) {
        runCatching { file.delete() }
    }

    private fun writeAll(records: List<String>) {
        file.parentFile?.mkdirs()
        file.writeText(records.joinToString(SEP.toString()), StandardCharsets.UTF_8)
    }
}
