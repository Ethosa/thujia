package com.vpnmastery.vpn_mastery

/** Isolated `:probeBox` — libbox only. Do not prepare libXray (XOR + geo race). */
class ProbeBoxService : ProbeService() {
    override val prepareXrayOnCreate: Boolean = false
}
