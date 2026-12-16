package com.follow.clash.models

import com.follow.clash.service.models.VpnOptions
import com.google.gson.JsonObject

data class SharedState(
    val startTip: String = "Starting VPN...",
    val stopTip: String = "Stopping VPN...",
    val currentProfileName: String = "FlClash",
    val stopText: String = "Stop",
    val onlyStatisticsProxy: Boolean = false,
    val showStopAction: Boolean = true,
    val mitm: Boolean = false,
    val notificationCard: Boolean = true,
    val liveNotification: Boolean = false,
    val liveNotificationType: Int = 0,
    val liveNotificationCustomText: String = "",
    val currentServerName: String = "",
    val currentServerPing: Int = 0,
    val streakCount: Int = 0,
    val vpnOptions: VpnOptions? = null,
    // The Core's own setup params, handed on as Flutter wrote them.
    val setupParams: JsonObject? = null,
)

data class RunObservation(val options: VpnOptions, val startedAt: Long)
