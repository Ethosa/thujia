package com.vpnmastery.vpn_mastery

import android.util.Base64
import io.nekohasekai.libbox.StringIterator
import java.security.KeyStore
import java.security.cert.X509Certificate

internal class StringList(private val values: List<String>) : StringIterator {
    private var index = 0
    override fun hasNext(): Boolean = index < values.size
    override fun next(): String = values[index++]
    override fun len(): Int = values.size
}

internal object AndroidSystemCertificates {
    fun iterator(): StringIterator {
        val pems = mutableListOf<String>()
        runCatching {
            val ks = KeyStore.getInstance("AndroidCAStore")
            ks.load(null, null)
            val aliases = ks.aliases()
            while (aliases.hasMoreElements()) {
                val cert = ks.getCertificate(aliases.nextElement()) as? X509Certificate
                    ?: continue
                val b64 = Base64.encodeToString(cert.encoded, Base64.DEFAULT)
                pems.add("-----BEGIN CERTIFICATE-----\n$b64-----END CERTIFICATE-----")
            }
        }
        return StringList(pems)
    }
}
