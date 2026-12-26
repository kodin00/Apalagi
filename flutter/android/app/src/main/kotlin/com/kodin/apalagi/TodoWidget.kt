package com.kodin.apalagi

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject

/**
 * Home-screen widget with the open todos. Draws only from the todos saved by
 * [setTodos], so Android can redraw it after a reboot or an app update without
 * starting Flutter.
 */
class TodoWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val todos = loadTodos(context)
        for (id in ids) {
            manager.updateAppWidget(id, views(context, todos, manager.getAppWidgetOptions(id)))
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        options: Bundle,
    ) {
        manager.updateAppWidget(id, views(context, loadTodos(context), options))
    }

    companion object {
        private const val PREFS = "widget"
        private const val TODOS = "titles"

        /** More than any screen fits; keeps the saved list and each update small. */
        private const val MAX_TODOS = 30

        /** Below this many rows, section headers would push out too many todos. */
        private const val MIN_ROWS_FOR_HEADERS = 5

        /** [todos] come in the order to show them in, those in Going first. */
        fun setTodos(context: Context, todos: List<Map<String, Any?>>) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString(TODOS, JSONArray(todos.take(MAX_TODOS)).toString())
                .apply()
            val manager = AppWidgetManager.getInstance(context) ?: return
            val ids = manager.getAppWidgetIds(ComponentName(context, TodoWidget::class.java))
            TodoWidget().onUpdate(context, manager, ids)
        }

        private fun loadTodos(context: Context): List<JSONObject> {
            val saved = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .getString(TODOS, null) ?: return emptyList()
            val json = JSONArray(saved)
            // Versions before tags saved bare titles.
            return List(json.length()) { json.optJSONObject(it) ?: JSONObject().put("text", json.getString(it)) }
        }

        /** One layout for each size the launcher may show, such as portrait and landscape. */
        private fun views(context: Context, todos: List<JSONObject>, options: Bundle): RemoteViews {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                @Suppress("DEPRECATION") // The typed getter needs API 33.
                val sizes = options.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES)
                if (!sizes.isNullOrEmpty()) {
                    return RemoteViews(sizes.distinct().associateWith { view(context, todos, it.height) })
                }
            }
            val landscape = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
            val portrait = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
            return RemoteViews(
                view(context, todos, landscape.toFloat()),
                view(context, todos, portrait.toFloat()),
            )
        }

        /** [height] is in dp, or 0 when the launcher hasn't said yet. */
        private fun view(context: Context, todos: List<JSONObject>, height: Float): RemoteViews {
            val res = context.resources
            val room = (if (height > 0) height else 110f) * res.displayMetrics.density -
                2 * res.getDimension(R.dimen.widget_padding)
            val rows = (room / res.getDimension(R.dimen.widget_row_height)).toInt().coerceAtLeast(1)

            val views = if (todos.isEmpty()) {
                RemoteViews(context.packageName, R.layout.widget_empty).apply {
                    setViewVisibility(R.id.body, if (rows > 1) View.VISIBLE else View.GONE)
                }
            } else {
                RemoteViews(context.packageName, R.layout.widget_todos).apply {
                    // The launcher may reuse the views of the last update.
                    removeAllViews(android.R.id.background)
                    for (row in rows(context, todos, rows)) addView(android.R.id.background, row)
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

        private fun rows(context: Context, todos: List<JSONObject>, count: Int): List<RemoteViews> {
            val (going, waiting) = todos.partition { it.optBoolean("going") }
            if (going.isEmpty() || count < MIN_ROWS_FOR_HEADERS) {
                return todos.take(count).map { todoRow(context, it) }
            }
            val rows = listOf(header(context, R.string.widget_going)) + going.map { todoRow(context, it) }
            // No header without a todo under it.
            if (waiting.isEmpty() || rows.size + 2 > count) return rows.take(count)
            return (rows + header(context, R.string.widget_todo) + waiting.map { todoRow(context, it) }).take(count)
        }

        private fun header(context: Context, text: Int) =
            RemoteViews(context.packageName, R.layout.widget_header).apply {
                setTextViewText(R.id.title, context.getString(text))
            }

        private fun todoRow(context: Context, todo: JSONObject) =
            RemoteViews(context.packageName, R.layout.widget_row).apply {
                setTextViewText(R.id.title, todo.getString("text"))
                if (todo.optBoolean("going")) setImageViewResource(R.id.icon, R.drawable.widget_going)
                if (todo.isNull("tag")) return@apply
                setViewVisibility(R.id.tag, View.VISIBLE)
                setTextViewText(R.id.tag, todo.getString("tag"))
                val (back, text) = todo.getInt("back") to todo.getInt("textColor")
                val (backNight, textNight) = todo.getInt("backNight") to todo.getInt("textColorNight")
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    // The launcher picks the colour, also when dark mode changes later.
                    setColorInt(R.id.tag, "setTextColor", text, textNight)
                    setColorStateList(
                        R.id.tag,
                        "setBackgroundTintList",
                        ColorStateList.valueOf(back),
                        ColorStateList.valueOf(backNight),
                    )
                } else {
                    val mode = context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK
                    val night = mode == Configuration.UI_MODE_NIGHT_YES
                    setTextColor(R.id.tag, if (night) textNight else text)
                    setInt(R.id.tag, "setBackgroundColor", if (night) backNight else back)
                }
            }
    }
}
