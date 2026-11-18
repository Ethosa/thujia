package com.vpnmastery.vpn_mastery

import org.json.JSONObject
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ThujiaMetaTest {
    @Test
    fun stripClientKeysSafe_removesThujiaRoute() {
        val json = JSONObject(
            """
            {
              "log": {"level": "warn"},
              "_thujia_route": {"geo": "russia", "domains": ["yandex.ru"]},
              "_thujia_bypass": {"mode": "off", "packages": []},
              "_thujia_tun": {"mtu": 1400},
              "_thujia_trace": true,
              "_thujia_path": "hev+socks"
            }
            """.trimIndent(),
        )
        val stripped = ThujiaMeta.stripClientKeysSafe(json.toString())
        val parsed = JSONObject(stripped)
        for (key in listOf(
                "_thujia_route",
                "_thujia_bypass",
                "_thujia_tun",
                "_thujia_trace",
                "_thujia_path",
            )
        ) {
            assertFalse("expected $key removed", parsed.has(key))
        }
        assertTrue(parsed.has("log"))
    }

    @Test
    fun stripClientKeys_mieruJsonValidForLibbox() {
        val json = JSONObject(
            """
            {
              "profiles": [{"profileName": "default"}],
              "activeProfile": "default",
              "socks5Port": 10811,
              "_thujia_route": {"geo": "russia", "domains": ["vk.com"]}
            }
            """.trimIndent(),
        )
        val out = ThujiaMeta.stripClientKeys(json).toString()
        assertFalse(out.contains("_thujia_route"))
        assertTrue(out.contains("socks5Port"))
    }
}
