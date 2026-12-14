package com.eyecontrol.data.camera

import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.Preview
import androidx.camera.core.UseCase
import androidx.camera.view.PreviewView
import androidx.camera.lifecycle.ProcessCameraProvider
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import com.eyecontrol.core.performance.CameraRecovery
import androidx.lifecycle.LifecycleOwner
import com.eyecontrol.core.logging.AppLogger
import com.eyecontrol.data.vision.FaceLandmarkerAnalyzer
import com.eyecontrol.domain.repository.GazeRepository
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Owns the CameraX analysis pipeline and deliberately keeps only the newest frame.
 */
class CameraController(
    private val context: android.content.Context,
    private val lifecycleOwner: LifecycleOwner,
    private val repository: GazeRepository,
) : AutoCloseable {

    private val executor: ExecutorService = Executors.newSingleThreadExecutor()
    private var provider: ProcessCameraProvider? = null
    private var analyzer: FaceLandmarkerAnalyzer? = null
    private var analysisUseCase: ImageAnalysis? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val recovery = CameraRecovery()
    @Volatile private var closed = false

    fun start() {
        closed = false
        mainHandler.removeCallbacksAndMessages(null)
        CameraPreviewRegistry.onChanged = { view ->
            mainHandler.post { bindPreview(view) }
        }
        startAttempt(0)
    }

    private fun startAttempt(attempt: Int) {
        if (closed) return
        val future = ProcessCameraProvider.getInstance(context)
        future.addListener(
            {
                try {
                    val cameraProvider = future.get()
                    provider = cameraProvider
                    analyzer?.close()
                    analyzer = FaceLandmarkerAnalyzer(context, repository)

                    val analysis = ImageAnalysis.Builder()
                        .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
                        .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                        .setImageQueueDepth(1)
                        .build()

                    val faceAnalyzer = analyzer ?: return@addListener
                    analysis.setAnalyzer(executor) { image ->
                        faceAnalyzer.analyze(image, frontCamera = true)
                    }
                    analysisUseCase = analysis
                    bindPreview(CameraPreviewRegistry.current())
                    AppLogger.i("Camera analysis started; preview is attached when calibration is visible")
                } catch (error: Exception) {
                    AppLogger.e("Unable to start camera analysis (attempt " + (attempt + 1) + ")", error)
                    if (!closed && attempt < 2) {
                        val delay = recovery.delayForAttempt(attempt)
                        mainHandler.postDelayed({ startAttempt(attempt + 1) }, delay)
                    } else if (!closed) {
                        AppLogger.e("Camera recovery exhausted after 3 attempts", error)
                    }
                }
            },
            ContextCompat.getMainExecutor(context),
        )
    }

    private fun bindPreview(view: PreviewView?) {
        val cameraProvider = provider ?: return
        val analysis = analysisUseCase ?: return
        if (closed) return
        try {
            cameraProvider.unbindAll()
            val preview = view?.let {
                Preview.Builder().build().also { useCase ->
                    useCase.setSurfaceProvider(it.surfaceProvider)
                }
            }
            val useCases = if (preview != null) {
                arrayOf<UseCase>(preview, analysis)
            } else {
                arrayOf<UseCase>(analysis)
            }
            cameraProvider.bindToLifecycle(
                lifecycleOwner,
                CameraSelector.DEFAULT_FRONT_CAMERA,
                *useCases,
            )
            AppLogger.i(if (preview != null) "Camera preview attached" else "Camera analysis running without UI preview")
        } catch (error: Exception) {
            AppLogger.e("Unable to update camera preview binding", error)
        }
    }

    fun stop() {
        mainHandler.removeCallbacksAndMessages(null)
        provider?.unbindAll()
        analysisUseCase = null
        analyzer?.close()
        analyzer = null
        AppLogger.i("Camera analysis stopped")
    }

    override fun close() {
        closed = true
        CameraPreviewRegistry.onChanged = null
        stop()
        executor.shutdown()
    }
}
