package br.com.semantena.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import br.com.semantena.app.R

class RadioWidget : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        manager: AppWidgetManager,
        ids: IntArray
    ) {
        for (id in ids) updateWidget(context, manager, id)
    }

    companion object {
        fun updateWidget(context: Context, manager: AppWidgetManager, id: Int) {
            val prefs = context.getSharedPreferences(
                "HomeWidgetPreferences", Context.MODE_PRIVATE
            )
            val name = prefs.getString("station_name", "SemAntena") ?: "SemAntena"
            val genre = prefs.getString("genre", "Toque para ouvir") ?: "Toque para ouvir"
            val playing = prefs.getBoolean("is_playing", false)

            val views = RemoteViews(context.packageName, R.layout.radio_widget)

            views.setTextViewText(R.id.widget_station_name, name)
            views.setTextViewText(
                R.id.widget_status,
                if (playing) "▶  $genre" else genre
            )
            views.setTextViewText(R.id.widget_avatar, name.firstOrNull()?.uppercaseChar()?.toString() ?: "S")
            views.setImageViewResource(
                R.id.widget_play_pause,
                if (playing) android.R.drawable.ic_media_pause
                else android.R.drawable.ic_media_play
            )

            // Tap abre o app
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            val pending = PendingIntent.getActivity(
                context, 0, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_root, pending)

            manager.updateAppWidget(id, views)
        }
    }
}
