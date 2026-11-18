package com.vpnmastery.vpn_mastery

import io.nekohasekai.libbox.StringIterator

internal class StringList(private val values: List<String>) : StringIterator {
    private var index = 0
    override fun hasNext(): Boolean = index < values.size
    override fun next(): String = values[index++]
    override fun len(): Int = values.size
}
