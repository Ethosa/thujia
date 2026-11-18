package com.vpnmastery.vpn_mastery

import android.content.Context
import android.system.Os
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** Copy Flutter-imported geoip.dat / geosite.dat into a core working dir. */
object GeodataSync {
    private const val TAG = "GeodataSync"

    fun copyDat(context: Context, destDir: File) {
        val names = listOf("geoip.dat", "geosite.dat")
        val parent = context.filesDir.parentFile
        val importDirs = listOfNotNull(
            File(context.filesDir, "geodata"),
            parent?.let { File(it, "app_flutter/geodata") },
            File(context.filesDir, "xray_dat"),
        )
        destDir.mkdirs()
        for (name in names) {
            val out = File(destDir, name)
            var best: File? = null
            for (dir in importDirs) {
                val src = File(dir, name)
                if (!src.exists() || src.length() <= 0L) continue
                val cur = best
                if (cur == null ||
                    src.length() > cur.length() ||
                    src.lastModified() > cur.lastModified()
                ) {
                    best = src
                }
            }
            val src = best
            if (src == null) {
                DiagLog.w(
                    TAG,
                    "no source for $name (looked ${importDirs.joinToString { it.absolutePath }})",
                )
                continue
            }
            if (src.canonicalPath == out.canonicalPath) continue
            val stale = !out.exists() ||
                out.length() < src.length() ||
                out.lastModified() < src.lastModified()
            if (!stale) continue
            runCatching {
                src.copyTo(out, overwrite = true)
                DiagLog.i(TAG, "synced $name ${src.length()}B -> ${out.absolutePath}")
            }.onFailure {
                DiagLog.w(TAG, "sync $name failed: ${it.message}")
            }
        }
    }

    /**
     * LibXray v1 (`runXrayFromJson`) ignores `datDir` and looks in cwd
     * (`/system/bin` in `:xray`). Point Xray-core at [datDir] via env
     * **before** the Go runtime is loaded.
     */
    fun bindXrayAssetEnv(datDir: File) {
        datDir.mkdirs()
        val path = datDir.absolutePath
        runCatching { Os.setenv("XRAY_LOCATION_ASSET", path, true) }
        runCatching { Os.setenv("xray.location.asset", path, true) }
        runCatching { Os.setenv("v2ray.location.asset", path, true) }
        runCatching { System.setProperty("xray.location.asset", path) }
        val geoip = File(datDir, "geoip.dat")
        val geosite = File(datDir, "geosite.dat")
        DiagLog.i(
            TAG,
            "XRAY_LOCATION_ASSET=$path " +
                "geoip=${if (geoip.exists()) geoip.length() else 0}B " +
                "geosite=${if (geosite.exists()) geosite.length() else 0}B",
        )
    }

    fun isMissingDatError(err: String): Boolean {
        val e = err.lowercase()
        return e.contains("geosite.dat") ||
            e.contains("geoip.dat") ||
            e.contains("illegal domain rule") ||
            e.contains("illegal ip rule") ||
            (e.contains("failed to open") && e.contains("geodata"))
    }

    /** Drop routing rules that need geosite.dat / geoip.dat so LibXray can start. */
    fun stripGeodataRules(json: String): String {
        return runCatching {
            val root = JSONObject(json)
            val routing = root.optJSONObject("routing") ?: return json
            val rules = routing.optJSONArray("rules") ?: return json
            val kept = JSONArray()
            var dropped = 0
            for (i in 0 until rules.length()) {
                val rule = rules.optJSONObject(i) ?: continue
                if (ruleHasGeodataTag(rule)) {
                    dropped++
                    continue
                }
                kept.put(rule)
            }
            if (dropped == 0) return json
            routing.put("rules", kept)
            DiagLog.i(TAG, "stripped $dropped geosite/geoip routing rule(s)")
            root.toString()
        }.getOrDefault(json)
    }

    private fun ruleHasGeodataTag(rule: JSONObject): Boolean {
        return arrayHasPrefix(rule.optJSONArray("domain"), "geosite:") ||
            arrayHasPrefix(rule.optJSONArray("ip"), "geoip:")
    }

    private fun arrayHasPrefix(arr: JSONArray?, prefix: String): Boolean {
        if (arr == null) return false
        for (i in 0 until arr.length()) {
            if (arr.optString(i).startsWith(prefix)) return true
        }
        return false
    }
}
