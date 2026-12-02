package com.vpnmastery.vpn_mastery

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Small Android Keystore AES-GCM wrapper for the last VPN config.
 *
 * The config contains UUIDs/passwords for the selected node. It is not user
 * data we ever need in plaintext on disk, so encrypt it at rest even though
 * the app sandbox and `allowBackup=false` already block normal extraction.
 */
object SecretBox {
    private const val ALIAS = "thujia_last_vpn_v1"
    private const val PREFIX = "enc:v1:"
    private const val IV_BYTES = 12
    private const val TAG_BITS = 128
    private val lock = Any()

    fun isEncrypted(value: String?): Boolean =
        value != null && value.startsWith(PREFIX)

    fun encrypt(plain: String?, alias: String = ALIAS): String? {
        if (plain.isNullOrEmpty()) return plain
        return runCatching {
            synchronized(lock) {
                val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                cipher.init(Cipher.ENCRYPT_MODE, key(alias))
                val iv = cipher.iv
                val body = cipher.doFinal(plain.toByteArray(Charsets.UTF_8))
                val packed = ByteArray(1 + iv.size + body.size)
                packed[0] = iv.size.toByte()
                iv.copyInto(packed, 1)
                body.copyInto(packed, 1 + iv.size)
                PREFIX + Base64.encodeToString(packed, Base64.NO_WRAP)
            }
        }.getOrNull()
    }

    fun decrypt(value: String?, alias: String = ALIAS): String? {
        if (value.isNullOrEmpty()) return null
        // Legacy unencrypted value from an older build.
        if (!isEncrypted(value)) return value
        return runCatching {
            synchronized(lock) {
                val packed = Base64.decode(value.substring(PREFIX.length), Base64.NO_WRAP)
                if (packed.size <= 1) return null
                val ivLen = packed[0].toInt() and 0xff
                if (ivLen < IV_BYTES || packed.size <= 1 + ivLen) return null
                val iv = packed.copyOfRange(1, 1 + ivLen)
                val body = packed.copyOfRange(1 + ivLen, packed.size)
                val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                cipher.init(
                    Cipher.DECRYPT_MODE,
                    key(alias),
                    GCMParameterSpec(TAG_BITS, iv),
                )
                String(cipher.doFinal(body), Charsets.UTF_8)
            }
        }.getOrNull()
    }

    private fun key(alias: String = ALIAS): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getEntry(alias, null) as? KeyStore.SecretKeyEntry)?.let {
            return it.secretKey
        }
        val generator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES,
            "AndroidKeyStore",
        )
        generator.init(
            KeyGenParameterSpec.Builder(
                alias,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        return generator.generateKey()
    }
}
