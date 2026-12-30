package com.example.hello_flutter

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import kotlin.concurrent.thread

/** The native side of lib/device.dart. */
class MainActivity : FlutterActivity() {
    private companion object {
        const val IMPORT = 1
        const val SAVE = 2
        const val NOTIFICATIONS = 3

        /** Space to leave free, so that a ride can still be recorded. */
        const val RESERVED_BYTES = 100L * 1024 * 1024
    }

    private val main = Handler(Looper.getMainLooper())
    private lateinit var channel: MethodChannel

    /** Waits for the user to pick a file. */
    private var pending: MethodChannel.Result? = null
    private var destination: String? = null
    private var bytes: ByteArray? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "baikom/device")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "importFile" -> {
                    // PMTiles and GPX have no reliable MIME type to filter by.
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .setType("*/*")
                    if (pick(intent, IMPORT, result)) destination = call.arguments()
                }
                "saveFile" -> {
                    val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .setType("application/octet-stream")
                        .putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
                    if (pick(intent, SAVE, result)) bytes = call.argument("bytes")
                }
                "keepScreenOn" -> {
                    val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                    if (call.arguments == true) window.addFlags(flag) else window.clearFlags(flag)
                    result.success(null)
                }
                "requestNotifications" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        // Does nothing if the user has already decided.
                        requestPermissions(
                            arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIFICATIONS,
                        )
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun pick(intent: Intent, code: Int, result: MethodChannel.Result): Boolean {
        if (pending != null) {
            result.error("busy", "Another file is being picked.", null)
            return false
        }
        try {
            startActivityForResult(intent, code)
        } catch (_: ActivityNotFoundException) {
            result.error("no_picker", "This phone has no file picker.", null)
            return false
        }
        pending = result
        return true
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != IMPORT && requestCode != SAVE) return
        // Null if Android restarted the app while the picker was open.
        val result = pending ?: return
        pending = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        val target = destination
        val content = bytes
        bytes = null
        thread {
            try {
                val value: Any? = if (requestCode == IMPORT) {
                    copy(uri, File(target!!))
                } else {
                    val output = contentResolver.openOutputStream(uri, "wt")
                        ?: throw IOException("The file can't be written.")
                    output.use { it.write(content!!) }
                    true
                }
                main.post { result.success(value) }
            } catch (e: Exception) {
                main.post { result.error("failed", e.message ?: "The file can't be used.", null) }
            }
        }
    }

    /** Copies a picked file and returns its name. */
    private fun copy(uri: Uri, target: File): String {
        var name = "file"
        var size = -1L
        contentResolver.query(uri, null, null, null, null)?.use {
            if (it.moveToFirst()) {
                val nameColumn = it.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                val sizeColumn = it.getColumnIndex(OpenableColumns.SIZE)
                if (nameColumn >= 0) name = it.getString(nameColumn) ?: name
                if (sizeColumn >= 0 && !it.isNull(sizeColumn)) size = it.getLong(sizeColumn)
            }
        }
        val available = target.parentFile!!.usableSpace - RESERVED_BYTES
        if (size > available) {
            throw IOException(
                "Not enough space: the file needs ${size / 1_000_000} MB, " +
                    "but only ${maxOf(0, available) / 1_000_000} MB can be used.",
            )
        }
        val input = contentResolver.openInputStream(uri)
            ?: throw IOException("The file can't be read.")
        input.use {
            target.outputStream().use { output ->
                val buffer = ByteArray(1024 * 1024)
                var done = 0L
                var reported = 0L
                while (true) {
                    val count = input.read(buffer)
                    if (count < 0) break
                    output.write(buffer, 0, count)
                    done += count
                    if (size > 0 && done - reported >= size / 100) {
                        reported = done
                        val progress = minOf(1.0, done.toDouble() / size)
                        main.post { channel.invokeMethod("importProgress", progress) }
                    }
                }
                output.fd.sync()
            }
        }
        return name
    }
}
