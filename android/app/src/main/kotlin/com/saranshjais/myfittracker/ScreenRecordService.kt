package com.saranshjais.myfittracker

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Rect
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.MediaCodecList
import android.media.MediaFormat
import android.media.MediaRecorder
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.DisplayMetrics
import android.view.WindowManager
import java.io.File

/**
 * Records the screen into an MP4 in the app's cache folder while the form
 * coach is open. Android requires screen capture to run in a foreground
 * service with a visible notification.
 */
class ScreenRecordService : Service() {
    private var projection: MediaProjection? = null
    private var display: VirtualDisplay? = null
    private var recorder: MediaRecorder? = null
    private var outputPath: String? = null
    private var finished = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        instance = this
        val error = try {
            showNotification()
            begin(intent ?: throw IllegalStateException("No recording details"))
            null
        } catch (e: Exception) {
            finished = true
            release()
            outputPath?.let { File(it).delete() }
            stopSelf()
            instance = null
            "Recording could not start (${e.message ?: e.javaClass.simpleName})."
        }
        startCallback?.invoke(error)
        startCallback = null
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        if (isRecording) finish(null)
        instance = null
        super.onDestroy()
    }

    private fun showNotification() {
        val manager = getSystemService(NotificationManager::class.java)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(NOTIFICATION_CHANNEL, "Form check recording", NotificationManager.IMPORTANCE_LOW),
            )
            Notification.Builder(this, NOTIFICATION_CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val notification = builder
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("Recording your form check")
            .setContentText("Leaving MyFit Tracker stops the recording.")
            .setContentIntent(open)
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun begin(intent: Intent) {
        finished = false
        outputPath = null
        val code = intent.getIntExtra(EXTRA_CODE, 0)
        val data: Intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(EXTRA_DATA, Intent::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(EXTRA_DATA)
        } ?: throw IllegalStateException("No permission result")
        val audio = intent.getBooleanExtra(EXTRA_AUDIO, false)

        val manager = getSystemService(MediaProjectionManager::class.java)
        val projection = manager.getMediaProjection(code, data) ?: throw IllegalStateException("Screen capture refused")
        this.projection = projection
        projection.registerCallback(
            object : MediaProjection.Callback() {
                // The user stopped sharing from Android's own controls.
                override fun onStop() = finish(null)
            },
            Handler(Looper.getMainLooper()),
        )

        val (width, height, dpi) = videoSize()
        val dir = File(cacheDir, "form-videos").apply { mkdirs() }
        removeOldVideos(dir)
        val file = File(dir, "myfit-form-${System.currentTimeMillis()}.mp4")
        outputPath = file.absolutePath

        val rec = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) MediaRecorder(this) else {
            @Suppress("DEPRECATION")
            MediaRecorder()
        }
        if (audio) rec.setAudioSource(MediaRecorder.AudioSource.MIC)
        rec.setVideoSource(MediaRecorder.VideoSource.SURFACE)
        rec.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
        rec.setOutputFile(file.absolutePath)
        rec.setVideoEncoder(MediaRecorder.VideoEncoder.H264)
        rec.setVideoSize(width, height)
        rec.setVideoFrameRate(30)
        rec.setVideoEncodingBitRate(6_000_000)
        if (audio) {
            rec.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            rec.setAudioEncodingBitRate(128_000)
            rec.setAudioSamplingRate(44_100)
        }
        rec.prepare()
        recorder = rec
        display = projection.createVirtualDisplay(
            "MyFitFormCheck",
            width,
            height,
            dpi,
            DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
            rec.surface,
            null,
            null,
        )
        rec.start()
        isRecording = true
    }

    /**
     * Screen shape at 720 px wide or less, in a size the phone's H.264 encoder
     * accepts. Falls back to 720×1280, which every Android encoder supports.
     */
    private fun videoSize(): Triple<Int, Int, Int> {
        val windows = getSystemService(WindowManager::class.java)
        val bounds: Rect
        val densityDpi: Int
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            bounds = windows.maximumWindowMetrics.bounds
            densityDpi = resources.configuration.densityDpi
        } else {
            val metrics = DisplayMetrics()
            @Suppress("DEPRECATION")
            windows.defaultDisplay.getRealMetrics(metrics)
            bounds = Rect(0, 0, metrics.widthPixels, metrics.heightPixels)
            densityDpi = metrics.densityDpi
        }
        val screenW = minOf(bounds.width(), bounds.height())
        val screenH = maxOf(bounds.width(), bounds.height())
        for (target in intArrayOf(720, 640, 576, 480)) {
            val width = (minOf(target, screenW) / 16) * 16
            val height = ((screenH.toLong() * width / screenW) / 16).toInt() * 16
            if (encoderSupports(width, height)) return Triple(width, height, maxOf(1, densityDpi * width / screenW))
        }
        return Triple(720, 1280, maxOf(1, densityDpi * 720 / screenW))
    }

    private fun encoderSupports(width: Int, height: Int): Boolean = try {
        MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.any { info ->
            info.isEncoder && info.supportedTypes.any { it.equals(MediaFormat.MIMETYPE_VIDEO_AVC, ignoreCase = true) } &&
                info.getCapabilitiesForType(MediaFormat.MIMETYPE_VIDEO_AVC).videoCapabilities?.isSizeSupported(width, height) == true
        }
    } catch (_: Exception) {
        false
    }

    /** Unsaved videos from earlier sessions are not kept around. */
    private fun removeOldVideos(dir: File) {
        val dayAgo = System.currentTimeMillis() - 24 * 60 * 60 * 1000L
        dir.listFiles()?.filter { it.lastModified() < dayAgo }?.forEach { it.delete() }
    }

    /** Stops recording and reports the file (or null) to [reply] or the app. */
    fun finish(reply: ((String?) -> Unit)?) {
        if (finished) {
            reply?.invoke(null)
            return
        }
        finished = true
        var path = outputPath
        try {
            recorder?.stop()
        } catch (e: RuntimeException) {
            // Too short: no frames were written.
            path?.let { File(it).delete() }
            path = null
        }
        release()
        isRecording = false
        if (reply != null) reply(path) else onStoppedElsewhere?.invoke(path)
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun release() {
        try {
            recorder?.reset()
            recorder?.release()
        } catch (_: RuntimeException) {
        }
        recorder = null
        display?.release()
        display = null
        val p = projection
        projection = null
        try {
            p?.stop()
        } catch (_: RuntimeException) {
        }
    }

    companion object {
        private const val NOTIFICATION_CHANNEL = "form_recording"
        private const val NOTIFICATION_ID = 7310
        private const val EXTRA_CODE = "code"
        private const val EXTRA_DATA = "data"
        private const val EXTRA_AUDIO = "audio"

        @Volatile
        var isRecording = false
            private set

        /** Told when recording ends without the app asking (system controls). */
        var onStoppedElsewhere: ((String?) -> Unit)? = null

        private var instance: ScreenRecordService? = null
        private var startCallback: ((String?) -> Unit)? = null

        fun start(context: Context, resultCode: Int, data: Intent, audio: Boolean, callback: (String?) -> Unit) {
            startCallback = callback
            val intent = Intent(context, ScreenRecordService::class.java)
                .putExtra(EXTRA_CODE, resultCode)
                .putExtra(EXTRA_DATA, data)
                .putExtra(EXTRA_AUDIO, audio)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stop(callback: (String?) -> Unit) {
            val service = instance
            if (service == null) callback(null) else service.finish(callback)
        }
    }
}
