package com.offbeat.offbeat

import android.content.ClipData
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.audiofx.PresetReverb
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : AudioServiceActivity() {
    companion object {
        @Volatile
        var widgetChannel: MethodChannel? = null
        private const val REQUEST_SPOTIFY_LOGIN = 4201
    }

    private var pendingSpotifyLoginResult: MethodChannel.Result? = null

    private var reverb: PresetReverb? = null
    private var attachedSessionId: Int? = null
    private var audioManager: AudioManager? = null
    private var audioDeviceCallback: AudioDeviceCallback? = null
    private var audioFxChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        widgetChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.offbeat.offbeat/widget_actions",
        )

        val fxChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.offbeat.offbeat/audio_fx",
        )
        audioFxChannel = fxChannel
        fxChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "setReverb" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    val sessionId = call.argument<Int>("sessionId") ?: 0
                    applyReverb(enabled, sessionId)
                    result.success(null)
                }
                "isUsbDacConnected" -> {
                    result.success(isUsbDacConnected())
                }
                else -> result.notImplemented()
            }
        }
        registerUsbDacCallback()

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.offbeat.offbeat/spotify_auth",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "loginSpotify" -> {
                    if (pendingSpotifyLoginResult != null) {
                        result.error("BUSY", "Spotify login is already in progress", null)
                        return@setMethodCallHandler
                    }
                    pendingSpotifyLoginResult = result
                    try {
                        val intent = Intent(this, SpotifyLoginActivity::class.java)
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, REQUEST_SPOTIFY_LOGIN)
                    } catch (t: Throwable) {
                        pendingSpotifyLoginResult = null
                        result.error("LAUNCH_ERR", t.message, null)
                    }
                }
                "clearSpotifySession" -> {
                    SpotifyLoginActivity.forgetSpotifyWebSession()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.offbeat.offbeat/share",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "shareImage" -> {
                    val path = call.argument<String>("path")
                    val text = call.argument<String>("text") ?: ""
                    if (path.isNullOrEmpty()) {
                        result.error("ARG", "Missing image path", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val file = File(path)
                        val uri = FileProvider.getUriForFile(
                            this,
                            "$packageName.fileprovider",
                            file,
                        )
                        val shareIntent = Intent(Intent.ACTION_SEND).apply {
                            type = "image/png"
                            putExtra(Intent.EXTRA_STREAM, uri)
                            clipData = ClipData.newRawUri("Share image", uri)
                            if (text.isNotEmpty()) {
                                putExtra(Intent.EXTRA_TEXT, text)
                            }
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivity(Intent.createChooser(shareIntent, "Share via offBeat"))
                        result.success(true)
                    } catch (t: Throwable) {
                        result.error("SHARE_ERR", t.message, null)
                    }
                }
                "shareText" -> {
                    try {
                        val text = call.argument<String>("text") ?: ""
                        val intent = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, text)
                        }
                        startActivity(Intent.createChooser(intent, "Share via offBeat"))
                        result.success(true)
                    } catch (t: Throwable) {
                        result.error("SHARE_ERR", t.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.offbeat.offbeat/media_export",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "exportToMusic" -> {
                    val sourcePath = call.argument<String>("sourcePath")
                    val fileName = call.argument<String>("fileName") ?: "offbeat_track.ogg"
                    val mimeType = call.argument<String>("mimeType") ?: "audio/ogg"
                    if (sourcePath.isNullOrEmpty()) {
                        result.error("ARG", "Missing sourcePath", null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        try {
                            val exported = exportAudioToMusicCollection(
                                File(sourcePath),
                                fileName,
                                mimeType,
                            )
                            runOnUiThread { result.success(exported) }
                        } catch (t: Throwable) {
                            runOnUiThread {
                                result.error("EXPORT_ERR", t.message ?: "Export failed", null)
                            }
                        }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun exportAudioToMusicCollection(
        source: File,
        fileName: String,
        mimeType: String,
    ): String {
        if (!source.exists()) {
            throw IllegalStateException("Offline audio file not found")
        }
        val safeName = File(fileName).name
            .replace(Regex("""[\\/:*?"<>|\u0000-\u001F]"""), "_")
            .trim()
        if (safeName.isEmpty() || safeName == "." || safeName == "..") {
            throw IllegalArgumentException("Invalid export file name")
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Audio.Media.DISPLAY_NAME, safeName)
                put(MediaStore.Audio.Media.MIME_TYPE, mimeType)
                put(
                    MediaStore.Audio.Media.RELATIVE_PATH,
                    "${Environment.DIRECTORY_MUSIC}/Offbeat",
                )
                put(MediaStore.Audio.Media.IS_MUSIC, 1)
                put(MediaStore.Audio.Media.IS_PENDING, 1)
            }
            val resolver = contentResolver
            val uri = resolver.insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("MediaStore insert failed")
            try {
                resolver.openOutputStream(uri)?.use { out ->
                    source.inputStream().use { input ->
                        input.copyTo(out)
                    }
                } ?: throw IllegalStateException("Unable to open MediaStore stream")
                val clear = ContentValues().apply {
                    put(MediaStore.Audio.Media.IS_PENDING, 0)
                }
                resolver.update(uri, clear, null, null)
                return "Music/Offbeat/$safeName"
            } catch (t: Throwable) {
                try {
                    resolver.delete(uri, null, null)
                } catch (_: Throwable) {}
                throw t
            }
        } else {
            @Suppress("DEPRECATION")
            val base = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC)
            val dir = File(base, "Offbeat").apply { mkdirs() }
            val target = File(dir, safeName).canonicalFile
            if (!target.path.startsWith(dir.canonicalPath + File.separator)) {
                throw SecurityException("Invalid export target path")
            }
            source.copyTo(target, overwrite = true)
            return target.absolutePath
        }
    }

    private fun isUsbDacConnected(): Boolean {
        val manager = audioManager
            ?: (getSystemService(Context.AUDIO_SERVICE) as? AudioManager)?.also {
                audioManager = it
            }
            ?: return false
        val outputs = manager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        return outputs.any { device ->
            device.type == AudioDeviceInfo.TYPE_USB_DEVICE ||
                (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                    device.type == AudioDeviceInfo.TYPE_USB_HEADSET)
        }
    }

    private fun registerUsbDacCallback() {
        val manager = (getSystemService(Context.AUDIO_SERVICE) as? AudioManager) ?: return
        audioManager = manager
        if (audioDeviceCallback != null) return
        val callback = object : AudioDeviceCallback() {
            override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>?) {
                notifyUsbDacState()
            }

            override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>?) {
                notifyUsbDacState()
            }
        }
        audioDeviceCallback = callback
        manager.registerAudioDeviceCallback(callback, Handler(Looper.getMainLooper()))
    }

    private fun notifyUsbDacState() {
        audioFxChannel?.invokeMethod("usbDacChanged", isUsbDacConnected())
    }

    private fun applyReverb(enabled: Boolean, sessionId: Int) {
        try {
            if (sessionId <= 0) {
                reverb?.enabled = false
                reverb?.release()
                reverb = null
                attachedSessionId = null
                return
            }
            if (!enabled) {
                if (attachedSessionId != sessionId) {
                    reverb?.release()
                    reverb = null
                    attachedSessionId = null
                } else {
                    reverb?.enabled = false
                }
                return
            }
            if (reverb == null || attachedSessionId != sessionId) {
                reverb?.release()
                reverb = PresetReverb(0, sessionId).apply {
                    preset = PresetReverb.PRESET_LARGEHALL
                }
                attachedSessionId = sessionId
            }
            reverb?.enabled = true
        } catch (_: Throwable) {
            // Device/emulator audio HAL might not support PresetReverb; ignore safely.
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQUEST_SPOTIFY_LOGIN) {
            val pending = pendingSpotifyLoginResult
            pendingSpotifyLoginResult = null
            if (resultCode == android.app.Activity.RESULT_OK && data != null) {
                val spDc = data.getStringExtra(SpotifyLoginActivity.EXTRA_SP_DC)
                val spT = data.getStringExtra(SpotifyLoginActivity.EXTRA_SP_T)
                if (!spDc.isNullOrEmpty()) {
                    val payload = HashMap<String, String?>()
                    payload["spDc"] = spDc
                    payload["spT"] = spT
                    pending?.success(payload)
                } else {
                    pending?.success(null)
                }
            } else {
                pending?.success(null)
            }
            return
        }
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        val pending = pendingSpotifyLoginResult
        pendingSpotifyLoginResult = null
        try {
            pending?.error("CANCELLED", "Flutter engine detached", null)
        } catch (_: Throwable) {}
        widgetChannel = null
        audioDeviceCallback?.let { cb ->
            try {
                audioManager?.unregisterAudioDeviceCallback(cb)
            } catch (_: Throwable) {}
        }
        audioDeviceCallback = null
        audioFxChannel = null
        try {
            reverb?.release()
        } catch (_: Throwable) {}
        reverb = null
        attachedSessionId = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
