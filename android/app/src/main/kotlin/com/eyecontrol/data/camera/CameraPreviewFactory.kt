package com.eyecontrol.data.camera

import android.content.Context
import android.view.View
import androidx.camera.view.PreviewView
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.lang.ref.WeakReference

/**
 * Holds the currently visible Flutter camera preview. The foreground camera
 * service remains the single owner of CameraX; this view only supplies a surface.
 */
object CameraPreviewRegistry {
    @Volatile private var currentView: WeakReference<PreviewView>? = null
    @Volatile var onChanged: ((PreviewView?) -> Unit)? = null

    fun current(): PreviewView? = currentView?.get()

    fun attach(view: PreviewView) {
        currentView = WeakReference(view)
        onChanged?.invoke(view)
    }

    fun detach(view: PreviewView) {
        if (currentView?.get() === view) {
            currentView = null
            onChanged?.invoke(null)
        }
    }
}

private class CameraPreviewPlatformView(context: Context) : PlatformView {
    private val preview = PreviewView(context).apply {
        implementationMode = PreviewView.ImplementationMode.COMPATIBLE
        scaleType = PreviewView.ScaleType.FILL_CENTER
        contentDescription = "معاينة الكاميرا الأمامية أثناء معايرة العين"
    }

    init {
        CameraPreviewRegistry.attach(preview)
    }

    override fun getView(): View = preview

    override fun dispose() {
        CameraPreviewRegistry.detach(preview)
    }
}

class CameraPreviewFactory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        CameraPreviewPlatformView(context)
}
