package com.kodin.apalagi

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray

/**
 * Home-screen widget with the open todos. Draws only from the titles saved by
 * [setTitles], so Android can redraw it after a reboot or an app update without
 * starting Flutter.
 */
class TodoWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val titles = loadTitles(context)
        for (id in ids) {
            manager.updateAppWidget(id, views(context, titles, manager.getAppWidgetOptions(id)))
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        options: Bundle,
    ) {
        manager.updateAppWidget(id, views(context, loadTitles(context), options))
    }

    companion object {
        private const val PREFS = "widget"
        private const val TITLES = "titles"

        /** More than any screen fits; keeps the saved list and each update small. */
        private const val MAX_TITLES = 30

        fun setTitles(context: Context, titles: List<String>) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString(TITLES, JSONArray(titles.take(MAX_TITLES)).toString())
                .apply()
            val manager = AppWidgetManager.getInstance(context) ?: return
            val ids = manager.getAppWidgetIds(ComponentName(context, TodoWidget::class.java))
            TodoWidget().onUpdate(context, manager, ids)
        }

        private fun loadTitles(context: Context): List<String> {
            val saved = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .getString(TITLES, null) ?: return emptyList()
            val json = JSONArray(saved)
            return List(json.length(), json::getString)
        }

        /** One layout for each size the launcher may show, such as portrait and landscape. */
        private fun views(context: Context, titles: List<String>, options: Bundle): RemoteViews {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                @Suppress("DEPRECATION") // The typed getter needs API 33.
                val sizes = options.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES)
                if (!sizes.isNullOrEmpty()) {
                    return RemoteViews(sizes.distinct().associateWith { view(context, titles, it.height) })
                }
            }
            val landscape = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
            val portrait = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
            return RemoteViews(
                view(context, titles, landscape.toFloat()),
                view(context, titles, portrait.toFloat()),
            )
        }

        /** [height] is in dp, or 0 when the launcher hasn't said yet. */
        private fun view(context: Context, titles: List<String>, height: Float): RemoteViews {
            val res = context.resources
            val room = (if (height > 0) height else 110f) * res.displayMetrics.density -
                2 * res.getDimension(R.dimen.widget_padding)
            val rows = (room / res.getDimension(R.dimen.widget_row_height)).toInt().coerceAtLeast(1)

            val views = if (titles.isEmpty()) {
                RemoteViews(context.packageName, R.layout.widget_empty).apply {
                    setViewVisibility(R.id.body, if (rows > 1) View.VISIBLE else View.GONE)
                }
            } else {
                RemoteViews(context.packageName, R.layout.widget_todos).apply {
                    // The launcher may reuse the views of the last update.
                    removeAllViews(android.R.id.background)
                    for (title in titles.take(rows)) {
                        val row = RemoteViews(context.packageName, R.layout.widget_row)
                        row.setTextViewText(R.id.title, title)
                        addView(android.R.id.background, row)
                    }
                }
            }
            val open = Intent(context, MainActivity::class.java)
                .setAction(Intent.ACTION_MAIN)
                .addCategory(Intent.CATEGORY_LAUNCHER)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            views.setOnClickPendingIntent(
                android.R.id.background,
                PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_IMMUTABLE),
            )
            return views
        }
    }
}
