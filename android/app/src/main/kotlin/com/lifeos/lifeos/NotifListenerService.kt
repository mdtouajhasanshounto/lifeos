package com.lifeos.lifeos

import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

class NotifListenerService : NotificationListenerService() {

    override fun onListenerConnected() {
        super.onListenerConnected()
        EventStore.get(this).insert(System.currentTimeMillis(), "notif_connected")
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        try {
            val extras = sbn.notification.extras
            val title = extras?.getCharSequence(android.app.Notification.EXTRA_TITLE)?.toString() ?: ""
            val text = extras?.getCharSequence(android.app.Notification.EXTRA_TEXT)?.toString()
                ?: sbn.notification.tickerText?.toString() ?: ""
            val joined = listOf(title, text).filter { it.isNotBlank() }.joinToString(" — ")
            EventStore.get(this).insert(
                sbn.postTime,
                "notif",
                sbn.packageName,
                joined.take(240)
            )
        } catch (_: Exception) {}
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification) {
        try {
            EventStore.get(this).insert(sbn.postTime, "notif_removed", sbn.packageName, null)
        } catch (_: Exception) {}
    }
}