package com.imt.familytree_app

import android.Manifest
import android.content.ContentValues
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "com.imt.familytree_app/png_download"
    private val storageRequestCode = 7142
    private var pendingSave: PendingSave? = null

    private data class PendingSave(
        val path: String,
        val name: String,
        val result: MethodChannel.Result,
    )

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                if (call.method != "savePng") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val path = call.argument<String>("path")
                val name = call.argument<String>("name") ?: "family-tree.png"
                if (path.isNullOrBlank()) {
                    result.error("bad_args", "Missing image path", null)
                    return@setMethodCallHandler
                }
                savePng(path, name, result)
            }
    }

    private fun savePng(path: String, name: String, result: MethodChannel.Result) {
        val needsLegacyWrite = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q
        val granted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.WRITE_EXTERNAL_STORAGE,
        ) == PackageManager.PERMISSION_GRANTED
        if (needsLegacyWrite && !granted) {
            pendingSave = PendingSave(path, name, result)
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
                storageRequestCode,
            )
            return
        }
        writePngAsync(path, name, result)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != storageRequestCode) return
        val pending = pendingSave ?: return
        pendingSave = null
        if (grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        ) {
            writePngAsync(pending.path, pending.name, pending.result)
        } else {
            pending.result.error(
                "permission_denied",
                "Allow storage access to download the family tree",
                null,
            )
        }
    }

    private fun writePngAsync(path: String, name: String, result: MethodChannel.Result) {
        Thread {
            try {
                writePng(path, name)
                runOnUiThread { result.success("Downloads") }
            } catch (e: Exception) {
                runOnUiThread {
                    result.error(
                        "save_failed",
                        e.message ?: "Could not download the family tree",
                        null,
                    )
                }
            }
        }.start()
    }

    private fun writePng(path: String, name: String) {
        val source = File(path)
        if (!source.exists()) {
            throw IllegalStateException("Could not download the family tree")
        }
        val bytes = source.readBytes()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(MediaStore.MediaColumns.MIME_TYPE, "image/png")
                put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val resolver = contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Could not create the download")
            resolver.openOutputStream(uri)?.use { output ->
                output.write(bytes)
                output.flush()
            } ?: throw IllegalStateException("Could not write the download")
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
        } else {
            val dir = Environment.getExternalStoragePublicDirectory(
                Environment.DIRECTORY_DOWNLOADS,
            )
            if (!dir.exists()) dir.mkdirs()
            val dest = uniqueFile(dir, name)
            dest.writeBytes(bytes)
            MediaScannerConnection.scanFile(
                this,
                arrayOf(dest.absolutePath),
                arrayOf("image/png"),
                null,
            )
        }
    }

    private fun uniqueFile(dir: File, name: String): File {
        val dot = name.lastIndexOf('.')
        val stem = if (dot > 0) name.substring(0, dot) else name
        val ext = if (dot > 0) name.substring(dot) else ".png"
        var candidate = File(dir, name)
        var i = 1
        while (candidate.exists()) {
            candidate = File(dir, "$stem-$i$ext")
            i++
        }
        return candidate
    }
}
