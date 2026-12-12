package com.saranshjais.myfittracker

import android.content.Context
import android.media.Image
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Decodes a video file frame by frame for the set breakdown, handing frames
 * to Dart as NV21 bytes in small batches so only a few are in memory at once.
 * Frames longer than [MAX_SIDE] pixels are scaled down by a whole factor,
 * which is plenty for body tracking. Everything stays on the phone.
 */
class VideoFrameReader(private val context: Context) {
    private val thread = HandlerThread("video-frames").apply { start() }
    private val worker = Handler(thread.looper)
    private val main = Handler(Looper.getMainLooper())

    private var extractor: MediaExtractor? = null
    private var codec: MediaCodec? = null
    private var inputDone = false
    private var outputDone = false
    private var step = 1
    private var decoded = 0
    private var factor = 1
    private var outWidth = 0
    private var outHeight = 0
    private val info = MediaCodec.BufferInfo()

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "open" -> run(result) { open(call.argument<String>("path")!!, call.argument<Int>("step") ?: 1) }
            "next" -> run(result) { next(call.argument<Int>("max") ?: 8) }
            "close" -> run(result) { close(); null }
            else -> result.notImplemented()
        }
    }

    /** Stops the decoder and its thread (activity going away). */
    fun release() {
        worker.post {
            close()
            thread.quitSafely()
        }
    }

    private fun run(result: MethodChannel.Result, block: () -> Any?) {
        worker.post {
            try {
                val value = block()
                main.post { result.success(value) }
            } catch (e: Exception) {
                close()
                main.post { result.error("video", e.message ?: e.javaClass.simpleName, null) }
            }
        }
    }

    private fun open(path: String, keepEvery: Int): Map<String, Any> {
        close()
        val ex = MediaExtractor()
        extractor = ex
        if (path.startsWith("content://")) ex.setDataSource(context, Uri.parse(path), null) else ex.setDataSource(path)
        val track = (0 until ex.trackCount).firstOrNull {
            ex.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("video/") == true
        } ?: throw IllegalArgumentException("no video track")
        ex.selectTrack(track)
        val format = ex.getTrackFormat(track)
        val mime = format.getString(MediaFormat.KEY_MIME)!!
        val width = format.getInteger(MediaFormat.KEY_WIDTH)
        val height = format.getInteger(MediaFormat.KEY_HEIGHT)
        val durationUs = if (format.containsKey(MediaFormat.KEY_DURATION)) format.getLong(MediaFormat.KEY_DURATION) else 0L
        val fps = frameRate(format)
        var rotation = if (format.containsKey(MediaFormat.KEY_ROTATION)) format.getInteger(MediaFormat.KEY_ROTATION) else 0
        var frameCount = (durationUs / 1_000_000.0 * fps).toInt()
        val retriever = MediaMetadataRetriever()
        try {
            if (path.startsWith("content://")) retriever.setDataSource(context, Uri.parse(path)) else retriever.setDataSource(path)
            if (rotation == 0) {
                rotation = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_FRAME_COUNT)?.toIntOrNull()
                    ?.let { frameCount = it }
            }
        } catch (_: Exception) {
            // Metadata is optional; the track format already gave the basics.
        } finally {
            retriever.release()
        }

        format.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible)
        val decoder = MediaCodec.createDecoderByType(mime)
        decoder.configure(format, null, null, 0)
        decoder.start()
        codec = decoder
        inputDone = false
        outputDone = false
        decoded = 0
        step = keepEvery.coerceAtLeast(1)
        factor = 1
        while (maxOf(width, height) / factor > MAX_SIDE) factor++
        // NV21 needs even sizes.
        outWidth = (width / factor) and 1.inv()
        outHeight = (height / factor) and 1.inv()
        return mapOf(
            "width" to outWidth,
            "height" to outHeight,
            "rotation" to ((rotation % 360) + 360) % 360,
            "durationUs" to durationUs,
            "frameCount" to frameCount,
            "fps" to fps,
        )
    }

    /** Frames per second; some files store it as a decimal, some not at all. */
    private fun frameRate(format: MediaFormat): Int {
        if (!format.containsKey(MediaFormat.KEY_FRAME_RATE)) return 30
        return try {
            format.getInteger(MediaFormat.KEY_FRAME_RATE)
        } catch (_: ClassCastException) {
            try {
                format.getFloat(MediaFormat.KEY_FRAME_RATE).toInt()
            } catch (_: ClassCastException) {
                30
            }
        }.coerceIn(1, 240)
    }

    private fun next(max: Int): List<Map<String, Any>> {
        val ex = extractor ?: return emptyList()
        val decoder = codec ?: return emptyList()
        val frames = ArrayList<Map<String, Any>>()
        var idle = 0
        while (frames.size < max && !outputDone && idle < IDLE_LIMIT) {
            if (!inputDone) {
                val inIndex = decoder.dequeueInputBuffer(TIMEOUT_US)
                if (inIndex >= 0) {
                    val buffer = decoder.getInputBuffer(inIndex)!!
                    val size = ex.readSampleData(buffer, 0)
                    if (size < 0) {
                        decoder.queueInputBuffer(inIndex, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        inputDone = true
                    } else {
                        decoder.queueInputBuffer(inIndex, 0, size, ex.sampleTime, 0)
                        ex.advance()
                    }
                }
            }
            val outIndex = decoder.dequeueOutputBuffer(info, TIMEOUT_US)
            if (outIndex < 0) {
                idle++
                continue
            }
            idle = 0
            if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) outputDone = true
            if (info.size > 0) {
                if (decoded % step == 0) {
                    decoder.getOutputImage(outIndex)?.use { image ->
                        frames.add(
                            mapOf(
                                "timeUs" to info.presentationTimeUs,
                                "bytes" to toNv21(image),
                                "bytesPerRow" to outWidth,
                            ),
                        )
                    }
                }
                decoded++
            }
            decoder.releaseOutputBuffer(outIndex, false)
        }
        return frames
    }

    /** YUV_420_888 to NV21 (Y plane, then V and U interleaved), scaled by [factor]. */
    private fun toNv21(image: Image): ByteArray {
        val crop = image.cropRect
        val out = ByteArray(outWidth * outHeight * 3 / 2)
        val y = image.planes[0]
        val yBuf = y.buffer
        val yRow = y.rowStride
        val yPixel = y.pixelStride
        var o = 0
        if (factor == 1 && yPixel == 1) {
            for (row in 0 until outHeight) {
                yBuf.position((crop.top + row) * yRow + crop.left)
                yBuf.get(out, o, outWidth)
                o += outWidth
            }
        } else {
            for (row in 0 until outHeight) {
                val base = (crop.top + row * factor) * yRow + crop.left * yPixel
                for (col in 0 until outWidth) {
                    out[o++] = yBuf.get(base + col * factor * yPixel)
                }
            }
        }
        val u = image.planes[1]
        val v = image.planes[2]
        val uBuf = u.buffer
        val vBuf = v.buffer
        val uvRow = u.rowStride
        val uvPixel = u.pixelStride
        val chromaTop = crop.top / 2
        val chromaLeft = crop.left / 2
        for (row in 0 until outHeight / 2) {
            val base = (chromaTop + row * factor) * uvRow + chromaLeft * uvPixel
            for (col in 0 until outWidth / 2) {
                val at = base + col * factor * uvPixel
                out[o++] = vBuf.get(at)
                out[o++] = uBuf.get(at)
            }
        }
        return out
    }

    private fun close() {
        try {
            codec?.stop()
        } catch (_: Exception) {
        }
        codec?.release()
        codec = null
        extractor?.release()
        extractor = null
    }

    companion object {
        const val CHANNEL = "myfit/video_frames"
        private const val MAX_SIDE = 1280
        private const val TIMEOUT_US = 10_000L
        /** Give up after this many empty polls in a row (about 3 s). */
        private const val IDLE_LIMIT = 300
    }
}
