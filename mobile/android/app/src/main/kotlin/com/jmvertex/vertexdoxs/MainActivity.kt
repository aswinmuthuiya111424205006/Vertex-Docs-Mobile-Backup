package com.jmvertex.vertexdoxs

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.UUID
import java.util.concurrent.Executors

class MainActivity : FlutterFragmentActivity() {
    private val storageChannelName = "com.jmvertex.vertexdoxs/device_storage"
    private val pdfMethodChannelName = "com.jmvertex.vertexdoxs/external_pdf_intent"
    private val pdfEventChannelName = "com.jmvertex.vertexdoxs/external_pdf_intent_events"

    private val ioExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    private var pdfEventSink: EventChannel.EventSink? = null
    private val pendingInitialPdfs = mutableListOf<Map<String, Any?>>()
    private var pendingAsyncCopies = 0
    private var pendingGetInitialResult: MethodChannel.Result? = null
    private var pendingGetInitialListResult: MethodChannel.Result? = null

    private var lastHandledKey: String? = null
    private var lastHandledTimestamp: Long = 0L

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        processIntentAsync(intent, isColdStart = true)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        processIntentAsync(intent, isColdStart = false)
    }

    override fun onDestroy() {
        ioExecutor.shutdownNow()
        super.onDestroy()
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
                    "getInitialExternalPdfs" -> {
                        if (pendingAsyncCopies > 0) {
                            pendingGetInitialListResult = result
                        } else {
                            val list = pendingInitialPdfs.toList()
                            pendingInitialPdfs.clear()
                            result.success(list)
                        }
                    }
                    "getInitialExternalPdf" -> {
                        if (pendingAsyncCopies > 0) {
                            pendingGetInitialResult = result
                        } else {
                            val first = pendingInitialPdfs.removeFirstOrNull()
                            result.success(first)
                        }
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

    private fun processIntentAsync(intent: Intent?, isColdStart: Boolean) {
        if (intent == null) return
        val action = intent.action ?: return
        if (action != Intent.ACTION_VIEW &&
            action != Intent.ACTION_SEND &&
            action != Intent.ACTION_SEND_MULTIPLE
        ) {
            return
        }

        val uris = extractUrisFromIntent(intent, action)
        if (uris.isEmpty()) {
            val emptyErr = mapOf(
                "error" to "EMPTY_URI",
                "message" to "No document URI was provided by the source application.",
                "eventId" to UUID.randomUUID().toString()
            )
            deliverPayload(emptyErr, isColdStart)
            return
        }

        // Deduplicate rapid repeated delivery of the exact same intent
        val now = System.currentTimeMillis()
        val dedupeKey = "$action|${uris.joinToString(",")}"
        if (dedupeKey == lastHandledKey && (now - lastHandledTimestamp) < 1500L) {
            return
        }
        lastHandledKey = dedupeKey
        lastHandledTimestamp = now

        // Best-effort persistable read permission if granted
        for (uri in uris) {
            try {
                if ((intent.flags and Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION) != 0) {
                    contentResolver.takePersistableUriPermission(
                        uri,
                        Intent.FLAG_GRANT_READ_URI_PERMISSION
                    )
                }
            } catch (_: Exception) {
                // Standard one-time FLAG_GRANT_READ_URI_PERMISSION grants remain valid while reading
            }
        }

        pendingAsyncCopies += uris.size
        for (uri in uris) {
            ioExecutor.execute {
                val payload = copyUriToPrivateCache(uri, action)
                mainHandler.post {
                    deliverPayload(payload, isColdStart)
                    pendingAsyncCopies = (pendingAsyncCopies - 1).coerceAtLeast(0)
                    flushPendingMethodResultsIfReady()
                }
            }
        }
    }

    private fun deliverPayload(payload: Map<String, Any?>, isColdStart: Boolean) {
        val sink = pdfEventSink
        if (!isColdStart && sink != null) {
            sink.success(payload)
        } else if (sink != null && pendingGetInitialListResult == null && pendingGetInitialResult == null) {
            // Flutter already initialized and listening on EventChannel
            if (isColdStart && pendingInitialPdfs.isEmpty()) {
                pendingInitialPdfs.add(payload)
            } else {
                sink.success(payload)
            }
        } else {
            pendingInitialPdfs.add(payload)
        }
    }

    private fun flushPendingMethodResultsIfReady() {
        if (pendingAsyncCopies > 0) return

        pendingGetInitialListResult?.let { res ->
            pendingGetInitialListResult = null
            val list = pendingInitialPdfs.toList()
            pendingInitialPdfs.clear()
            res.success(list)
        }

        pendingGetInitialResult?.let { res ->
            pendingGetInitialResult = null
            val first = pendingInitialPdfs.removeFirstOrNull()
            res.success(first)
        }
    }

    private fun extractUrisFromIntent(intent: Intent, action: String): List<Uri> {
        val collected = mutableListOf<Uri>()
        when (action) {
            Intent.ACTION_VIEW -> {
                intent.data?.let { collected.add(it) }
            }
            Intent.ACTION_SEND -> {
                val extraUri: Uri? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_STREAM)
                }
                if (extraUri != null) {
                    collected.add(extraUri)
                }
            }
            Intent.ACTION_SEND_MULTIPLE -> {
                val extraUris: ArrayList<Uri>? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM)
                }
                if (extraUris != null) {
                    collected.addAll(extraUris)
                }
            }
        }

        // ClipData fallback (used by some Android share sheets and WhatsApp versions)
        if (collected.isEmpty()) {
            val clip = intent.clipData
            if (clip != null) {
                for (i in 0 until clip.itemCount) {
                    clip.getItemAt(i)?.uri?.let { collected.add(it) }
                }
            }
        }

        return collected.distinct()
    }

    private fun copyUriToPrivateCache(uri: Uri, action: String): Map<String, Any?> {
        val eventId = UUID.randomUUID().toString()
        val rawMime = try {
            contentResolver.getType(uri)
        } catch (_: Exception) {
            null
        }
        val rawDisplayName = queryDisplayName(uri)
        val resolvedExt = resolveSupportedExtension(rawDisplayName, rawMime)
            ?: return mapOf(
                "error" to "UNSUPPORTED_FORMAT",
                "message" to "Unsupported document format (${rawDisplayName ?: rawMime ?: "unknown"}).",
                "fileName" to (rawDisplayName ?: "unknown"),
                "sourceUri" to uri.toString(),
                "eventId" to eventId
            )

        val mimeType = rawMime ?: mimeTypeForExtension(resolvedExt)
        val displayName = sanitizeFileName(
            rawDisplayName ?: "Document_${System.currentTimeMillis()}.$resolvedExt",
            fallbackExt = resolvedExt
        )

        val tempDir = File(cacheDir, "external_pdfs")
        if (!tempDir.exists()) {
            tempDir.mkdirs()
        }

        val uniqueSuffix = eventId.substring(0, 6)
        val targetFile = File(tempDir, "${System.currentTimeMillis()}_${uniqueSuffix}_$displayName")
        val maxBytes = 25L * 1024L * 1024L

        return try {
            val inputStream = contentResolver.openInputStream(uri)
                ?: return mapOf(
                    "error" to "INACCESSIBLE_URI",
                    "message" to "Unable to open the shared document. Permission may have expired.",
                    "fileName" to displayName,
                    "sourceUri" to uri.toString(),
                    "eventId" to eventId
                )

            var totalBytes = 0L
            inputStream.use { input ->
                FileOutputStream(targetFile).use { output ->
                    val buffer = ByteArray(16 * 1024)
                    var bytesRead: Int
                    while (input.read(buffer).also { bytesRead = it } != -1) {
                        totalBytes += bytesRead
                        if (totalBytes > maxBytes) {
                            throw IllegalStateException("File exceeds maximum allowed size of 25 MB.")
                        }
                        output.write(buffer, 0, bytesRead)
                    }
                    output.flush()
                }
            }

            if (!targetFile.exists() || targetFile.length() == 0L) {
                targetFile.delete()
                return mapOf(
                    "error" to "EMPTY_FILE",
                    "message" to "The received document is empty (0 bytes).",
                    "fileName" to displayName,
                    "sourceUri" to uri.toString(),
                    "eventId" to eventId
                )
            }

            if (!validateDocumentSignature(targetFile, resolvedExt)) {
                targetFile.delete()
                val errCode = if (resolvedExt == "pdf") "INVALID_PDF" else "INVALID_DOCUMENT"
                return mapOf(
                    "error" to errCode,
                    "message" to "The selected file ($displayName) is corrupted or does not match its format.",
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
                "message" to "Permission denied while reading the external document.",
                "fileName" to displayName,
                "sourceUri" to uri.toString(),
                "eventId" to eventId
            )
        } catch (e: Exception) {
            targetFile.delete()
            mapOf(
                "error" to "READ_FAILED",
                "message" to (e.message ?: "Failed to read the external document."),
                "fileName" to displayName,
                "sourceUri" to uri.toString(),
                "eventId" to eventId
            )
        }
    }

    private fun resolveSupportedExtension(displayName: String?, mimeType: String?): String? {
        val fromName = displayName?.substringAfterLast('.', "")?.lowercase()?.trim()
        val supported = setOf(
            "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx",
            "txt", "csv", "jpg", "jpeg", "png", "webp"
        )
        if (fromName != null && fromName in supported) {
            return fromName
        }
        return when (mimeType?.lowercase()?.trim()) {
            "application/pdf" -> "pdf"
            "application/msword" -> "doc"
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document" -> "docx"
            "application/vnd.ms-excel" -> "xls"
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" -> "xlsx"
            "application/vnd.ms-powerpoint" -> "ppt"
            "application/vnd.openxmlformats-officedocument.presentationml.presentation" -> "pptx"
            "text/plain" -> "txt"
            "text/csv" -> "csv"
            "image/jpeg" -> "jpg"
            "image/png" -> "png"
            "image/webp" -> "webp"
            else -> null
        }
    }

    private fun mimeTypeForExtension(ext: String): String {
        return when (ext.lowercase()) {
            "pdf" -> "application/pdf"
            "doc" -> "application/msword"
            "docx" -> "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
            "xls" -> "application/vnd.ms-excel"
            "xlsx" -> "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
            "ppt" -> "application/vnd.ms-powerpoint"
            "pptx" -> "application/vnd.openxmlformats-officedocument.presentationml.presentation"
            "txt" -> "text/plain"
            "csv" -> "text/csv"
            "jpg", "jpeg" -> "image/jpeg"
            "png" -> "image/png"
            "webp" -> "image/webp"
            else -> "application/octet-stream"
        }
    }

    private fun validateDocumentSignature(file: File, ext: String): Boolean {
        return try {
            file.inputStream().use { stream ->
                val header = ByteArray(12)
                val read = stream.read(header)
                if (read <= 0) return false
                when (ext.lowercase()) {
                    "pdf" -> read >= 4 &&
                        header[0] == 0x25.toByte() &&
                        header[1] == 0x50.toByte() &&
                        header[2] == 0x44.toByte() &&
                        header[3] == 0x46.toByte()
                    "docx", "xlsx", "pptx" -> read >= 4 &&
                        header[0] == 0x50.toByte() &&
                        header[1] == 0x4B.toByte()
                    "png" -> read >= 4 &&
                        header[0] == 0x89.toByte() &&
                        header[1] == 0x50.toByte() &&
                        header[2] == 0x4E.toByte() &&
                        header[3] == 0x47.toByte()
                    "jpg", "jpeg" -> read >= 3 &&
                        header[0] == 0xFF.toByte() &&
                        header[1] == 0xD8.toByte() &&
                        header[2] == 0xFF.toByte()
                    "webp" -> read >= 12 &&
                        header[0] == 0x52.toByte() &&
                        header[1] == 0x49.toByte() &&
                        header[2] == 0x46.toByte() &&
                        header[3] == 0x46.toByte()
                    else -> true // doc, xls, ppt, txt, csv validated non-empty
                }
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

    private fun sanitizeFileName(rawName: String, fallbackExt: String = "pdf"): String {
        val base = rawName
            .replace('\\', '_')
            .replace('/', '_')
            .replace("..", "_")
            .replace(Regex("[\\x00-\\x1F]"), "")
            .trim()
        val nonEmpty = if (base.isEmpty()) "Document_${System.currentTimeMillis()}.$fallbackExt" else base
        return if (nonEmpty.contains('.')) nonEmpty else "$nonEmpty.$fallbackExt"
    }
}
