package com.huddle.huddle

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONArray
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

/** Today's date big + the next 3 items the viewer can see (saved by WidgetService.update). */
class HuddleWidgetProvider : HomeWidgetProvider() {
    private val rows = listOf(
        Triple(R.id.row1, R.id.bar1, R.id.time1) to R.id.title1,
        Triple(R.id.row2, R.id.bar2, R.id.time2) to R.id.title2,
        Triple(R.id.row3, R.id.bar3, R.id.time3) to R.id.title3,
    )

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray, widgetData: SharedPreferences) {
        val now = System.currentTimeMillis()
        val items = try {
            val arr = JSONArray(widgetData.getString("items", "[]"))
            (0 until arr.length()).map { arr.getJSONObject(it) }.filter { it.optLong("end") > now }.take(3)
        } catch (e: Exception) {
            emptyList()
        }
        val today = Calendar.getInstance()
        val dayKey = SimpleDateFormat("yyyyMMdd", Locale.getDefault())
        val weekday = SimpleDateFormat("EEE", Locale.getDefault())

        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.huddle_widget)
            views.setTextViewText(R.id.weekday, SimpleDateFormat("EEEE", Locale.getDefault()).format(today.time))
            views.setTextViewText(R.id.day, today.get(Calendar.DAY_OF_MONTH).toString())
            views.setTextViewText(R.id.month, SimpleDateFormat("MMMM", Locale.getDefault()).format(today.time))
            views.setViewVisibility(R.id.empty, if (items.isEmpty()) View.VISIBLE else View.GONE)
            rows.forEachIndexed { i, (ids, titleId) ->
                val (rowId, barId, timeId) = ids
                val item = items.getOrNull(i)
                if (item == null) {
                    views.setViewVisibility(rowId, View.GONE)
                } else {
                    val start = item.optLong("start")
                    val sameDay = dayKey.format(start) == dayKey.format(now)
                    val time = item.optString("time")
                    views.setViewVisibility(rowId, View.VISIBLE)
                    views.setInt(barId, "setBackgroundColor", item.optInt("color"))
                    views.setTextViewText(timeId, if (sameDay) time else "${weekday.format(start)} $time")
                    views.setTextViewText(titleId, item.optString("title", "Busy"))
                }
            }
            val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
                ?: Intent(context, MainActivity::class.java)
            views.setOnClickPendingIntent(
                R.id.widget_root,
                PendingIntent.getActivity(context, 0, launch, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE),
            )
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
