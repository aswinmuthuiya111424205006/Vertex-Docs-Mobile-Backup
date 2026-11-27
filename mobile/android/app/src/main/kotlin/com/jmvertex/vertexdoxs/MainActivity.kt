package com.jmvertex.vertexdoxs

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.StatFs
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.UUID

class MainActivity : FlutterFragmentActivity() {
    private val storageChannelName = "com.jmvertex.vertexdoxs/device_storage"
    private val pdfMethodChannelName = "com.jmvertex.vertexdoxs/external_pdf_intent"
    private val pdfEventChannelName = "com.jmvertex.vertexdoxs/external_pdf_intent_events"

    private var pdfEventSink: EventChannel.EventSink? = null
    private var pendingInitialPdf: Map<String, Any?>? = null
    private var lastHandledKey: String? = null
    private var lastHandledTimestamp: Long = 0L

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        extractPdfFromIntent(intent)?.let { payload ->
            pendingInitialPdf = payload
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        extractPdfFromIntent(intent)?.let { payload ->
            val sink = pdfEventSink
            if (sink != null) {
                sink.success(payload)
            } else {
                pendingInitialPdf = payload
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Existing device storage channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, storageChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "getDeviceStorage") {
                    try {
                        val dataDir = Environment.getDataDirectory()
                        val stat = StatFs(dataDir.path)
                        val totalBytes = stat.totalBytes
                        val availableBytes = stat.availableBytes
                        val usedBytes = totalBytes - availableBytes

                        val data = mapOf(
                            "totalBytes" to totalBytes,
                            "availableBytes" to availableBytes,
                            "usedBytes" to usedBytes
                        )
                        result.success(data)
                    } catch (e: Exception) {
                        result.error("STORAGE_ERROR", e.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }

        // External PDF intent method channel (cold start + cleanup)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, pdfMethodChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialExternalPdf" -> {
                        val initial = pendingInitialPdf
                        pendingInitialPdf = null
                        result.success(initial)
                    }
                    "clearTempExternalPdfs" -> {
                        try {
                            val dir = File(cacheDir, "external_pdfs")
                            if (dir.exists()) {
                                dir.listFiles()?.forEach { it.delete() }
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        // External PDF intent event channel (warm start stream)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, pdfEventChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    pdfEventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    pdfEventSink = null
                }
            })
    }

    private fun extractPdfFromIntent(intent: Intent?): Map<String, Any?>? {
        if (intent == null) return null
        val action = intent.action ?: return null

        val uri: Uri? = when (action) {
            Intent.ACTION_VIEW -> intent.data
            Intent.ACTION_SEND -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_STREAM)
                }
            }
            else -> null
        }

        if (uri == null) {
            if (action == Intent.ACTION_VIEW || action == Intent.ACTION_SEND) {
                return mapOf(
                    "error" to "EMPTY_URI",
                    "message" to "No document URI was provided by the source application.",
                    "eventId" to UUID.randomUUID().toString()
                )
            }
            return null
        }

        // Deduplicate rapid repeated delivery of the exact same intent
        val now = System.currentTimeMillis()
        val dedupeKey = "$action|${uri}"
        if (dedupeKey == lastHandledKey && (now - lastHandledTimestamp) < 1500L) {
            return null
        }
        lastHandledKey = dedupeKey
        lastHandledTimestamp = now

        return copyUriToPrivateCache(uri, action)
    }

    private fun copyUriToPrivateCache(uri: Uri, action: String): Map<String, Any?> {
        val eventId = UUID.randomUUID().toString()
        val mimeType = try {
            contentResolver.getType(uri)
        } catch (_: Exception) {
            null
        } ?: "application/pdf"

        var displayName = queryDisplayName(uri) ?: "Document_${System.currentTimeMillis()}.pdf"
        displayName = sanitizeFileName(displayName)

        val tempDir = File(cacheDir, "external_pdfs")
        if (!tempDir.exists()) {
            tempDir.mkdirs()
        }

        val targetFile = File(tempDir, "${System.currentTimeMillis()}_$displayName")

        return try {
            val inputStream = contentResolver.openInputStream(uri)
                ?: return mapOf(
                    "error" to "INACCESSIBLE_URI",
                    "message" to "Unable to open the shared PDF document. Permission may have expired.",
                    "fileName" to displayName,
                    "sourceUri" to uri.toString(),
                    "eventId" to eventId
                )

            inputStream.use { input ->
                FileOutputStream(targetFile).use { output ->
                    val buffer = ByteArray(16 * 1024)
                    var bytesRead: Int
                    while (input.read(buffer).also { bytesRead = it } != -1) {
                        output.write(buffer, 0, bytesRead)
                    }
                    output.flush()
                }
            }

            if (!targetFile.exists() || targetFile.length() == 0L) {
                targetFile.delete()
                return mapOf(
                    "error" to "EMPTY_FILE",
                    "message" to "The received PDF file is empty (0 bytes).",
                    "fileName" to displayName,
                    "sourceUri" to uri.toString(),
                    "eventId" to eventId
                )
            }

            // Validate actual PDF magic signature (%PDF) rather than trusting MIME/filename alone
            if (!hasPdfSignature(targetFile)) {
                targetFile.delete()
                return mapOf(
                    "error" to "INVALID_PDF",
                    "message" to "The selected file ($displayName) is not a valid PDF document.",
                    "fileName" to displayName,
                    "sourceUri" to uri.toString(),
                    "eventId" to eventId
                )
            }

            mapOf(
                "filePath" to targetFile.absolutePath,
                "fileName" to displayName,
                "mimeType" to mimeType,
                "fileSizeBytes" to targetFile.length(),
                "sourceAction" to action,
                "sourceUri" to uri.toString(),
                "eventId" to eventId
            )
        } catch (se: SecurityException) {
            targetFile.delete()
            mapOf(
                "error" to "PERMISSION_DENIED",
                "message" to "Permission denied while reading the external PDF document.",
                "fileName" to displayName,
                "sourceUri" to uri.toString(),
                "eventId" to eventId
            )
        } catch (e: Exception) {
            targetFile.delete()
            mapOf(
                "error" to "READ_FAILED",
                "message" to (e.message ?: "Failed to read the external PDF document."),
                "fileName" to displayName,
                "sourceUri" to uri.toString(),
                "eventId" to eventId
            )
        }
    }

    private fun hasPdfSignature(file: File): Boolean {
        return try {
            file.inputStream().use { stream ->
                val header = ByteArray(4)
                val read = stream.read(header)
                read == 4 &&
                    header[0] == 0x25.toByte() && // %
                    header[1] == 0x50.toByte() && // P
                    header[2] == 0x44.toByte() && // D
                    header[3] == 0x46.toByte()    // F
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun queryDisplayName(uri: Uri): String? {
        if (uri.scheme == "file") {
            return uri.lastPathSegment
        }
        return try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) cursor.getString(idx) else null
                } else {
                    null
                }
            } ?: uri.lastPathSegment
        } catch (_: Exception) {
            uri.lastPathSegment
        }
    }

    private fun sanitizeFileName(rawName: String): String {
        val base = rawName
            .replace('\\', '_')
            .replace('/', '_')
            .replace("..", "_")
            .trim()
        val nonEmpty = if (base.isEmpty()) "Document_${System.currentTimeMillis()}.pdf" else base
        return if (nonEmpty.lowercase().endsWith(".pdf")) nonEmpty else "$nonEmpty.pdf"
    }
}
