package com.huddle.huddle

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.BitmapFactory
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * Shows the PNG that WidgetService (Dart) rendered and saved under [key]. The picture only changes
 * when the app runs, so once "[key]_until" has passed it gets an "out of date" pill.
 */
abstract class PictureWidgetProvider(private val key: String) : HomeWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray, widgetData: SharedPreferences) {
        if (appWidgetIds.isEmpty()) return
        val picture = widgetData.getString(key, null)?.let { BitmapFactory.decodeFile(it) }
        val until = widgetData.getString("${key}_until", null)?.toLongOrNull() ?: Long.MAX_VALUE
        val stale = picture != null && System.currentTimeMillis() >= until

        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?: Intent(context, MainActivity::class.java)
        val open = PendingIntent.getActivity(
            context, 0, launch, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.picture_widget)
            if (picture != null) views.setImageViewBitmap(R.id.picture, picture)
            widgetData.getString("${key}_label", null)?.let { views.setContentDescription(R.id.picture, it) }
            views.setViewVisibility(R.id.picture, if (picture != null) View.VISIBLE else View.GONE)
            views.setViewVisibility(R.id.picture_empty, if (picture != null) View.GONE else View.VISIBLE)
            views.setViewVisibility(R.id.picture_stale, if (stale) View.VISIBLE else View.GONE)
            views.setOnClickPendingIntent(R.id.picture_root, open)
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}

// Names and keys are listed in widget_service.dart (_pictures).
class FreeTonightWidgetProvider : PictureWidgetProvider("widget_free")
class NextPlanWidgetProvider : PictureWidgetProvider("widget_next")
class MiniMonthWidgetProvider : PictureWidgetProvider("widget_month")
class MemoryWidgetProvider : PictureWidgetProvider("widget_memory")
