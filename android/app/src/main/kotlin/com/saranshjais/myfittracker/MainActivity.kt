package com.saranshjais.myfittracker

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.media.projection.MediaProjectionManager
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Hosts the Flutter app, the form coach's screen recording channel and the
 * set breakdown's video frame reader.
 *
 * Recording uses Android's screen capture, so the video contains exactly what
 * the coach screen shows. Android asks the user for permission every time.
 */
class MainActivity : FlutterActivity() {
    private var pendingStart: MethodChannel.Result? = null
    private var pendingAudio = false
    private var videoReader: VideoFrameReader? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val reader = VideoFrameReader(applicationContext)
        videoReader = reader
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, VideoFrameReader.CHANNEL)
            .setMethodCallHandler(reader::handle)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        ScreenRecordService.onStoppedElsewhere = { path ->
            runOnUiThread { channel.invokeMethod("stopped", path) }
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> startRecording(call.argument<Boolean>("audio") ?: true, result)
                "stop" -> ScreenRecordService.stop { path -> runOnUiThread { result.success(path) } }
                "keepScreenOn" -> {
                    if (call.argument<Boolean>("on") == true) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        videoReader?.release()
        videoReader = null
        ScreenRecordService.onStoppedElsewhere = null
        super.onDestroy()
    }

    /** Replies with null when recording started, or a message saying why not. */
    private fun startRecording(audio: Boolean, result: MethodChannel.Result) {
        if (pendingStart != null || ScreenRecordService.isRecording) {
            result.success("A recording is already running.")
            return
        }
        pendingStart = result
        pendingAudio = audio
        if (audio && checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQUEST_MIC)
        } else {
            askToCaptureScreen()
        }
    }

    private fun askToCaptureScreen() {
        val manager = getSystemService(MediaProjectionManager::class.java)
        if (manager == null) {
            finishStart("Screen recording is not available on this phone.")
            return
        }
        @Suppress("DEPRECATION")
        startActivityForResult(manager.createScreenCaptureIntent(), REQUEST_CAPTURE)
    }

    @Deprecated("Deprecated in Android; still the way FlutterActivity receives results.")
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_MIC || pendingStart == null) return
        // Without the microphone the video is recorded silently.
        pendingAudio = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        askToCaptureScreen()
    }

    @Deprecated("Deprecated in Android; still the way FlutterActivity receives results.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_CAPTURE || pendingStart == null) return
        if (resultCode != Activity.RESULT_OK || data == null) {
            finishStart("Recording was not started because screen capture was not allowed.")
            return
        }
        try {
            ScreenRecordService.start(this, resultCode, data, pendingAudio) { error ->
                runOnUiThread { finishStart(error) }
            }
        } catch (e: Exception) {
            // E.g. Android refusing to start the foreground service.
            finishStart("Recording could not start (${e.message ?: e.javaClass.simpleName}).")
        }
    }

    private fun finishStart(error: String?) {
        val result = pendingStart ?: return
        pendingStart = null
        result.success(error)
    }

    companion object {
        private const val CHANNEL = "myfit/screen_recorder"
        private const val REQUEST_MIC = 7301
        private const val REQUEST_CAPTURE = 7302
    }
}
