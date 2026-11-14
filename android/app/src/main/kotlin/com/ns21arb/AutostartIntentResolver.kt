package com.ns21arb

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build

/**
 * Resolves a REAL, direct OEM autostart screen — or null.
 *
 * Pixel, Samsung, Oppo and Realme (ColorOS) have no reliable direct intent, so they return
 * null and the app never sends the user to a generic page that could be mistaken for it.
 * Package visibility is declared in AndroidManifest.xml (<queries>).
 */
object AutostartIntentResolver {

    private data class Target(val packageName: String, val className: String)

    private fun targetsFor(manufacturer: String): List<Target> = when {
        manufacturer.contains("xiaomi") ||
            manufacturer.contains("redmi") ||
            manufacturer.contains("poco") -> listOf(
            Target(
                "com.miui.securitycenter",
                "com.miui.permcenter.autostart.AutoStartManagementActivity"
            )
        )
        manufacturer.contains("huawei") || manufacturer.contains("honor") -> listOf(
            Target(
                "com.huawei.systemmanager",
                "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"
            ),
            Target(
                "com.huawei.systemmanager",
                "com.huawei.systemmanager.optimize.process.ProtectActivity"
            )
        )
        manufacturer.contains("vivo") -> listOf(
            Target(
                "com.vivo.permissionmanager",
                "com.vivo.permissionmanager.activity.BgStartUpManagerActivity"
            )
        )
        else -> emptyList()
    }

    fun resolve(context: Context): Intent? {
        val manufacturer = Build.MANUFACTURER.lowercase()
        return targetsFor(manufacturer)
            .map { target ->
                Intent().apply {
                    component = ComponentName(target.packageName, target.className)
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK
                }
            }
            .firstOrNull { it.resolveActivity(context.packageManager) != null }
    }
}
