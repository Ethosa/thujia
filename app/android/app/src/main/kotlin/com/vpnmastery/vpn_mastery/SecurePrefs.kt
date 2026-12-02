package com.vpnmastery.vpn_mastery

import android.content.Context

/**
 * Android-Keystore-backed string storage for the subscription blob.
 *
 * SharedPreferences is already sandboxed and excluded from backups, but the
 * blob contains every node password/UUID. Keep it encrypted at rest as well.
 */
object SecurePrefs {
    private const val PREFS = "thujia_secure_prefs"
    private const val ALIAS = "thujia_secure_prefs_v1"

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun get(context: Context, key: String): String? {
        val raw = prefs(context).getString(key, null) ?: return null
        return SecretBox.decrypt(raw, ALIAS)
    }

    /** Returns true only after the encrypted value is on disk. */
    fun set(context: Context, key: String, value: String?): Boolean {
        val p = prefs(context)
        if (value.isNullOrEmpty()) return p.edit().remove(key).commit()
        val encrypted = SecretBox.encrypt(value, ALIAS) ?: return false
        return p.edit().putString(key, encrypted).commit()
    }
}
