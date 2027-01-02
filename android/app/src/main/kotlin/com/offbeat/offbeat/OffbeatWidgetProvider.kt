package com.offbeat.offbeat

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.SizeF
import android.view.KeyEvent
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import java.io.File
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

class OffbeatWidgetProvider : HomeWidgetProvider() {

    companion object {
        const val ACTION_PLAY_PAUSE = "com.offbeat.offbeat.WIDGET_PLAY_PAUSE"
        const val ACTION_NEXT = "com.offbeat.offbeat.WIDGET_NEXT"
        const val ACTION_PREV = "com.offbeat.offbeat.WIDGET_PREV"
        const val ACTION_TOGGLE_LIKE = "com.offbeat.offbeat.WIDGET_TOGGLE_LIKE"

        private enum class WidgetSize { S2X2, S4X1, S4X2 }
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        val methodName = when (intent.action) {
            ACTION_PLAY_PAUSE -> "play_pause"
            ACTION_NEXT -> "next"
            ACTION_PREV -> "prev"
            ACTION_TOGGLE_LIKE -> "toggle_like"
            else -> null
        }
        val channel = MainActivity.widgetChannel
        if (methodName != null && channel != null) {
            Handler(Looper.getMainLooper()).post {
                try {
                    channel.invokeMethod(methodName, null)
                } catch (_: Throwable) {}
            }
            return
        }
        val keyCode = when (intent.action) {
            ACTION_PLAY_PAUSE -> KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE
            ACTION_NEXT -> KeyEvent.KEYCODE_MEDIA_NEXT
            ACTION_PREV -> KeyEvent.KEYCODE_MEDIA_PREVIOUS
            else -> null
        }
        if (keyCode != null) {
            val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            audioManager?.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, keyCode))
            audioManager?.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_UP, keyCode))
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
        val widgetData = HomeWidgetPlugin.getData(context)
        renderWidget(context, appWidgetManager, appWidgetId, widgetData, newOptions)
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        for (appWidgetId in appWidgetIds) {
            val options = appWidgetManager.getAppWidgetOptions(appWidgetId)
            renderWidget(context, appWidgetManager, appWidgetId, widgetData, options)
        }
    }

    private fun renderWidget(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        widgetData: SharedPreferences,
        options: Bundle?,
    ) {
        val state = readState(context, widgetData)
        val artBitmap = decodeArtworkSafely(state.artPath, maxDim = 960)
        try {
            val palette = computePalette(context, artBitmap, state.accentArgb)

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val view2x2 = buildRemoteViews(context, WidgetSize.S2X2, state, artBitmap, palette)
                val view4x1 = buildRemoteViews(context, WidgetSize.S4X1, state, artBitmap, palette)
                val view4x2 = buildRemoteViews(context, WidgetSize.S4X2, state, artBitmap, palette)
                val viewMap = mapOf(
                    SizeF(110f, 110f) to view2x2,
                    SizeF(220f, 64f) to view4x1,
                    SizeF(220f, 120f) to view4x2,
                )
                try {
                    appWidgetManager.updateAppWidget(appWidgetId, RemoteViews(viewMap))
                } catch (_: Throwable) {}
            } else {
                val minW = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 250) ?: 250
                val minH = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 120) ?: 120
                val size = when {
                    minH < 96 -> WidgetSize.S4X1
                    minW < 190 -> WidgetSize.S2X2
                    else -> WidgetSize.S4X2
                }
                val views = buildRemoteViews(context, size, state, artBitmap, palette)
                try {
                    appWidgetManager.updateAppWidget(appWidgetId, views)
                } catch (_: Throwable) {}
            }
        } finally {
            artBitmap?.recycle()
        }
    }

    private data class WidgetState(
        val title: String,
        val artist: String,
        val isPlaying: Boolean,
        val isLiked: Boolean,
        val progressPercent: Int,
        val badge: String,
        val artPath: String?,
        val accentArgb: Int,
    )

    private data class WidgetPalette(
        val baseColor: Int,
        val playBgColor: Int,
        val playIconColor: Int,
    )

    private fun readState(context: Context, widgetData: SharedPreferences): WidgetState {
        val title = widgetData.getString("track_title", null)?.takeIf { it.isNotBlank() } ?: "offBeat"
        val artist = widgetData.getString("track_artist", null)?.takeIf { it.isNotBlank() } ?: "Tap to play music"
        val isPlaying = (widgetData.all["is_playing"] as? Boolean) ?: false
        val isLiked = (widgetData.all["is_liked"] as? Boolean) ?: false
        val progressPercent = ((widgetData.all["progress_percent"] as? Number)?.toInt() ?: 0).coerceIn(0, 100)
        val badge = (widgetData.getString("source_badge", "READY") ?: "READY").uppercase()
        val artPath = widgetData.getString("artwork_path", null)
        val accentHex = widgetData.getString("accent_hex", "") ?: ""
        val accentArgb = if (accentHex.isNotEmpty()) {
            try {
                Color.parseColor(accentHex)
            } catch (_: Throwable) {
                0
            }
        } else {
            (widgetData.all["accent_color"] as? Number)?.toInt() ?: 0
        }
        return WidgetState(title, artist, isPlaying, isLiked, progressPercent, badge, artPath, accentArgb)
    }

    private fun computePalette(
        context: Context,
        artBitmap: Bitmap?,
        accentArgb: Int,
    ): WidgetPalette {
        val seedColor = when {
            artBitmap != null -> extractDominantColor(artBitmap)
            accentArgb != 0 -> accentArgb
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.S -> {
                try {
                    context.getColor(android.R.color.system_accent1_600)
                } catch (_: Throwable) {
                    Color.parseColor("#1D3358")
                }
            }
            else -> Color.parseColor("#1D3358")
        }

        val hsv = FloatArray(3)
        Color.colorToHSV(seedColor, hsv)
        // Deep, rich Pixel media shade so artwork pops and white text stays crisp.
        hsv[1] = hsv[1].coerceIn(0.32f, 0.72f)
        hsv[2] = hsv[2].coerceIn(0.18f, 0.34f)
        val baseColor = Color.HSVToColor(hsv)

        // Material-You style light pastel pill surface with deep high-contrast icon.
        val btnHsv = FloatArray(3)
        Color.colorToHSV(seedColor, btnHsv)
        btnHsv[1] = btnHsv[1].coerceIn(0.12f, 0.30f)
        btnHsv[2] = 0.95f
        val playBgColor = Color.HSVToColor(btnHsv)

        val iconHsv = FloatArray(3)
        Color.colorToHSV(seedColor, iconHsv)
        iconHsv[1] = iconHsv[1].coerceIn(0.45f, 0.80f)
        iconHsv[2] = 0.14f
        val playIconColor = Color.HSVToColor(iconHsv)

        return WidgetPalette(baseColor, playBgColor, playIconColor)
    }

    private fun buildRemoteViews(
        context: Context,
        size: WidgetSize,
        state: WidgetState,
        artBitmap: Bitmap?,
        palette: WidgetPalette,
    ): RemoteViews {
        val layoutId = when (size) {
            WidgetSize.S2X2 -> R.layout.offbeat_widget_2x2
            WidgetSize.S4X1 -> R.layout.offbeat_widget_4x1
            WidgetSize.S4X2 -> R.layout.offbeat_widget_4x2
        }
        val views = RemoteViews(context.packageName, layoutId)
        // On API 31+ the system clips corners cleanly, so RGB_565 gives razor-sharp art at half the memory.
        val clipInBitmap = Build.VERSION.SDK_INT < Build.VERSION_CODES.S

        // Full-bleed Pixel media background bitmap (sized to stay safely under 1 MB Binder limit combined)
        val bgBitmap = when (size) {
            WidgetSize.S4X2 -> renderPixelMediaBg(
                artBitmap,
                palette.baseColor,
                600,
                300,
                clipRadius = if (clipInBitmap) 48f else 0f,
                rightFocus = true,
            )
            WidgetSize.S4X1 -> renderPixelMediaBg(
                artBitmap,
                palette.baseColor,
                520,
                124,
                clipRadius = if (clipInBitmap) 40f else 0f,
                rightFocus = false,
            )
            WidgetSize.S2X2 -> renderSquareArtBg(
                artBitmap,
                palette.baseColor,
                260,
                260,
                clipRadius = if (clipInBitmap) 44f else 0f,
            )
        }
        views.setImageViewBitmap(R.id.widget_bg_img, bgBitmap)

        // Text metadata
        views.setTextViewText(R.id.widget_title, state.title)
        if (size != WidgetSize.S2X2) {
            views.setTextViewText(R.id.widget_artist, state.artist)
        }
        if (size == WidgetSize.S4X2) {
            views.setProgressBar(R.id.widget_progress, 100, state.progressPercent, false)
            views.setImageViewResource(
                R.id.widget_like_btn,
                if (state.isLiked) R.drawable.ic_widget_heart_filled else R.drawable.ic_widget_heart_outline,
            )
            views.setInt(
                R.id.widget_like_btn,
                "setColorFilter",
                if (state.isLiked) Color.parseColor("#FFFFB4C8") else Color.WHITE,
            )
        }
        if (size == WidgetSize.S4X1 && artBitmap != null) {
            val artRadius = context.resources.getDimension(R.dimen.offbeat_widget_art_radius)
            val thumb = renderRoundedThumb(artBitmap, 112, artRadius)
            views.setImageViewBitmap(R.id.widget_artwork, thumb)
        }

        // Play / Pause pill styling
        views.setInt(R.id.widget_play_bg, "setColorFilter", palette.playBgColor)
        views.setImageViewResource(
            R.id.widget_play_icon,
            if (state.isPlaying) R.drawable.ic_widget_pause else R.drawable.ic_widget_play,
        )
        views.setInt(R.id.widget_play_icon, "setColorFilter", palette.playIconColor)

        // Tap artwork / title / root to open Offbeat player
        val openPending = openAppPendingIntent(context)
        views.setOnClickPendingIntent(R.id.widget_root, openPending)
        views.setOnClickPendingIntent(R.id.widget_meta_area, openPending)

        // Control actions
        views.setOnClickPendingIntent(
            R.id.widget_play_container,
            actionPendingIntent(context, ACTION_PLAY_PAUSE, 102),
        )
        if (size != WidgetSize.S2X2) {
            views.setOnClickPendingIntent(
                R.id.widget_next_btn,
                actionPendingIntent(context, ACTION_NEXT, 103),
            )
        }
        if (size == WidgetSize.S4X2) {
            views.setOnClickPendingIntent(
                R.id.widget_prev_btn,
                actionPendingIntent(context, ACTION_PREV, 101),
            )
            views.setOnClickPendingIntent(
                R.id.widget_like_btn,
                actionPendingIntent(context, ACTION_TOGGLE_LIKE, 104),
            )
        }
        return views
    }

    private fun renderPixelMediaBg(
        art: Bitmap?,
        baseColor: Int,
        width: Int,
        height: Int,
        clipRadius: Float,
        rightFocus: Boolean,
    ): Bitmap {
        val config = if (clipRadius > 0f) Bitmap.Config.ARGB_8888 else Bitmap.Config.RGB_565
        val raw = Bitmap.createBitmap(width, height, config)
        val canvas = Canvas(raw)
        canvas.drawColor(baseColor)

        if (art != null) {
            // Draw 4x2 artwork crisp and unblurred like Pixel's real media notification.
            val blurred = if (rightFocus) null else downscaleBlur(art, 48)
            val artToDraw = blurred ?: art
            val src = centerCropRect(artToDraw.width, artToDraw.height, width, height)
            val dst = Rect(0, 0, width, height)
            val artPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
                isDither = true
                alpha = 255
            }
            canvas.drawBitmap(artToDraw, src, dst, artPaint)
            if (blurred != null && blurred !== art) {
                blurred.recycle()
            }
        }

        // Light, crystal-clear Pixel scrim: art details stay razor-sharp while white text pops.
        val r = Color.red(baseColor)
        val g = Color.green(baseColor)
        val b = Color.blue(baseColor)

        if (rightFocus) {
            // Subtle global readability tint
            canvas.drawColor(Color.argb(62, r / 2, g / 2, b / 2))
            // Gentle left-to-right gradient only for title/artist area
            val scrimH = Paint().apply {
                shader = LinearGradient(
                    0f, 0f, width.toFloat(), 0f,
                    intArrayOf(
                        Color.argb(148, r, g, b),
                        Color.argb(82, r, g, b),
                        Color.argb(16, r, g, b),
                    ),
                    floatArrayOf(0f, 0.45f, 1f),
                    Shader.TileMode.CLAMP,
                )
            }
            canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), scrimH)
        } else {
            val scrimH = Paint().apply {
                shader = LinearGradient(
                    0f, 0f, width.toFloat(), 0f,
                    intArrayOf(
                        Color.argb(175, r, g, b),
                        Color.argb(128, r, g, b),
                        Color.argb(72, r, g, b),
                    ),
                    floatArrayOf(0f, 0.55f, 1f),
                    Shader.TileMode.CLAMP,
                )
            }
            canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), scrimH)
        }

        // Subtle bottom vignette so progress bar & control icons stay crisp
        val scrimV = Paint().apply {
            shader = LinearGradient(
                0f, height * 0.52f, 0f, height.toFloat(),
                intArrayOf(Color.TRANSPARENT, Color.argb(95, 0, 0, 0)),
                null,
                Shader.TileMode.CLAMP,
            )
        }
        canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), scrimV)

        return if (clipRadius > 0f) {
            val rounded = roundBitmap(raw, clipRadius)
            raw.recycle()
            rounded
        } else {
            raw
        }
    }

    private fun renderSquareArtBg(
        art: Bitmap?,
        baseColor: Int,
        width: Int,
        height: Int,
        clipRadius: Float,
    ): Bitmap {
        val config = if (clipRadius > 0f) Bitmap.Config.ARGB_8888 else Bitmap.Config.RGB_565
        val raw = Bitmap.createBitmap(width, height, config)
        val canvas = Canvas(raw)
        canvas.drawColor(baseColor)

        if (art != null) {
            val src = centerCropRect(art.width, art.height, width, height)
            val dst = Rect(0, 0, width, height)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
                isDither = true
            }
            canvas.drawBitmap(art, src, dst, paint)
        }

        val scrim = Paint().apply {
            shader = LinearGradient(
                0f, height * 0.35f, 0f, height.toFloat(),
                intArrayOf(
                    Color.TRANSPARENT,
                    Color.argb(120, 0, 0, 0),
                    Color.argb(215, 0, 0, 0),
                ),
                floatArrayOf(0f, 0.55f, 1f),
                Shader.TileMode.CLAMP,
            )
        }
        canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), scrim)
        return if (clipRadius > 0f) {
            val rounded = roundBitmap(raw, clipRadius)
            raw.recycle()
            rounded
        } else {
            raw
        }
    }

    private fun roundBitmap(src: Bitmap, radius: Float): Bitmap {
        val out = Bitmap.createBitmap(src.width, src.height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        canvas.drawRoundRect(
            RectF(0f, 0f, src.width.toFloat(), src.height.toFloat()),
            radius,
            radius,
            paint,
        )
        paint.xfermode = PorterDuffXfermode(PorterDuff.Mode.SRC_IN)
        canvas.drawBitmap(src, 0f, 0f, paint)
        return out
    }

    private fun renderRoundedThumb(src: Bitmap, size: Int, radius: Float): Bitmap {
        val out = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        val rectF = RectF(0f, 0f, size.toFloat(), size.toFloat())
        canvas.drawRoundRect(rectF, radius, radius, paint)
        paint.xfermode = PorterDuffXfermode(PorterDuff.Mode.SRC_IN)
        val crop = centerCropRect(src.width, src.height, size, size)
        canvas.drawBitmap(src, crop, Rect(0, 0, size, size), paint)
        return out
    }

    private fun downscaleBlur(src: Bitmap, smallWidth: Int): Bitmap {
        val ratio = src.height.toFloat() / max(1, src.width).toFloat()
        val smallH = max(8, (smallWidth * ratio).roundToInt())
        val tiny = Bitmap.createScaledBitmap(src, max(8, smallWidth), smallH, true)
        val out = Bitmap.createScaledBitmap(tiny, src.width, src.height, true)
        if (tiny !== out && tiny !== src) {
            tiny.recycle()
        }
        return out
    }

    private fun centerCropRect(srcW: Int, srcH: Int, dstW: Int, dstH: Int): Rect {
        val srcRatio = srcW.toFloat() / max(1, srcH)
        val dstRatio = dstW.toFloat() / max(1, dstH)
        return if (srcRatio > dstRatio) {
            val cropW = (srcH * dstRatio).roundToInt()
            val left = (srcW - cropW) / 2
            Rect(left, 0, left + cropW, srcH)
        } else {
            val cropH = (srcW / dstRatio).roundToInt()
            val top = (srcH - cropH) / 2
            Rect(0, top, srcW, top + cropH)
        }
    }

    private fun decodeArtworkSafely(path: String?, maxDim: Int): Bitmap? {
        if (path.isNullOrEmpty()) return null
        val file = File(path)
        if (!file.exists()) return null
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(file.absolutePath, bounds)
            var sample = 1
            while (bounds.outWidth / sample > maxDim || bounds.outHeight / sample > maxDim) {
                sample *= 2
            }
            val opts = BitmapFactory.Options().apply { inSampleSize = sample }
            BitmapFactory.decodeFile(file.absolutePath, opts)
        } catch (_: Throwable) {
            null
        }
    }

    private fun extractDominantColor(bmp: Bitmap): Int {
        val sample = Bitmap.createScaledBitmap(bmp, 16, 16, true)
        var rSum = 0L
        var gSum = 0L
        var bSum = 0L
        var weightSum = 0f
        val hsv = FloatArray(3)
        try {
            for (y in 0 until sample.height) {
                for (x in 0 until sample.width) {
                    val c = sample.getPixel(x, y)
                    Color.colorToHSV(c, hsv)
                    // Favor saturated mid-tone pixels over pure black/white borders.
                    val w = 0.25f + hsv[1] * 2.2f * min(hsv[2], 1f - hsv[2]) * 2f
                    rSum += (Color.red(c) * w).roundToInt()
                    gSum += (Color.green(c) * w).roundToInt()
                    bSum += (Color.blue(c) * w).roundToInt()
                    weightSum += w
                }
            }
        } finally {
            if (sample !== bmp) {
                sample.recycle()
            }
        }
        if (weightSum <= 0f) return Color.parseColor("#243B64")
        return Color.rgb(
            (rSum / weightSum).roundToInt().coerceIn(0, 255),
            (gSum / weightSum).roundToInt().coerceIn(0, 255),
            (bSum / weightSum).roundToInt().coerceIn(0, 255),
        )
    }

    private fun openAppPendingIntent(context: Context): PendingIntent {
        val openAppIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        return PendingIntent.getActivity(
            context,
            100,
            openAppIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun actionPendingIntent(
        context: Context,
        action: String,
        requestCode: Int,
    ): PendingIntent {
        val intent = Intent(context, OffbeatWidgetProvider::class.java).apply {
            this.action = action
        }
        return PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }
}
