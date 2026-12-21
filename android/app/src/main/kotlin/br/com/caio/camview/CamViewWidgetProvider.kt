package br.com.caio.camview

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * Widget da tela inicial: miniaturas do último frame de cada câmera.
 * Tocar em uma célula abre a câmera correspondente no app.
 */
class CamViewWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val cells = intArrayOf(R.id.cell_0, R.id.cell_1, R.id.cell_2, R.id.cell_3)
        val images = intArrayOf(R.id.image_0, R.id.image_1, R.id.image_2, R.id.image_3)
        val names = intArrayOf(R.id.name_0, R.id.name_1, R.id.name_2, R.id.name_3)

        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.camview_widget)
            for (i in 0 until 4) {
                val name = widgetData.getString("camera_${i}_name", null)
                val id = widgetData.getString("camera_${i}_id", null)
                val imagePath = widgetData.getString("camera_${i}_image", null)

                if (name.isNullOrEmpty() || id.isNullOrEmpty()) {
                    views.setViewVisibility(cells[i], View.GONE)
                    continue
                }
                views.setViewVisibility(cells[i], View.VISIBLE)
                views.setTextViewText(names[i], name)

                val bitmap = imagePath?.let { loadThumbnail(it) }
                if (bitmap != null) {
                    views.setImageViewBitmap(images[i], bitmap)
                } else {
                    views.setImageViewResource(images[i], R.mipmap.ic_launcher)
                }

                val uri = Uri.parse("camview://camera/$id")
                val pending = HomeWidgetLaunchIntent.getActivity(
                    context,
                    MainActivity::class.java,
                    uri,
                )
                views.setOnClickPendingIntent(cells[i], pending)
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }

    /** Decodifica o preview reduzido para caber no limite do RemoteViews. */
    private fun loadThumbnail(path: String, maxSize: Int = 420): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

        var sample = 1
        while (bounds.outWidth / sample > maxSize * 2 ||
            bounds.outHeight / sample > maxSize * 2
        ) {
            sample *= 2
        }
        val options = BitmapFactory.Options().apply { inSampleSize = sample }
        val bitmap = BitmapFactory.decodeFile(path, options) ?: return null

        val scale = maxSize.toFloat() / maxOf(bitmap.width, bitmap.height)
        if (scale >= 1f) return bitmap
        val width = (bitmap.width * scale).toInt().coerceAtLeast(1)
        val height = (bitmap.height * scale).toInt().coerceAtLeast(1)
        return Bitmap.createScaledBitmap(bitmap, width, height, true)
    }
}
