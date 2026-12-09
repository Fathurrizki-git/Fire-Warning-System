package id.earlyfirewarn.early_fire_warn_app

import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

class MainActivity : FlutterActivity() {
    companion object {
        private const val REPORT_CHANNEL = "id.earlyfirewarn/report_export"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, REPORT_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveCsvToDownloads" -> {
                        val fileName = call.argument<String>("fileName")
                        val content = call.argument<String>("content")
                        if (fileName.isNullOrBlank() || content == null) {
                            result.error("INVALID_ARGS", "Nama file atau isi CSV kosong.", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val saved = saveCsvFile(fileName, content)
                            result.success(saved)
                        } catch (e: Exception) {
                            result.error("SAVE_FAILED", e.message ?: "Gagal menyimpan file CSV.", null)
                        }
                    }

                    "shareSavedFile" -> {
                        val uriString = call.argument<String>("uri")
                        val fileName = call.argument<String>("fileName") ?: "report.csv"
                        if (uriString.isNullOrBlank()) {
                            result.error("INVALID_URI", "URI file tidak tersedia.", null)
                            return@setMethodCallHandler
                        }
                        try {
                            shareFileUri(uriString, fileName)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SHARE_FAILED", e.message ?: "Gagal membuka menu bagikan.", null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun saveCsvFile(fileName: String, content: String): Map<String, String> {
        val bytes = content.toByteArray(Charsets.UTF_8)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val relativePath = Environment.DIRECTORY_DOWNLOADS + "/EarlyFireWarning"
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, "text/csv")
                put(MediaStore.Downloads.RELATIVE_PATH, relativePath)
                put(MediaStore.Downloads.IS_PENDING, 1)
            }

            val resolver = applicationContext.contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IOException("Gagal membuat file di folder Downloads.")

            try {
                resolver.openOutputStream(uri)?.use { out ->
                    out.write(bytes)
                    out.flush()
                } ?: throw IOException("Gagal menulis isi file CSV.")

                val completedValues = ContentValues().apply {
                    put(MediaStore.Downloads.IS_PENDING, 0)
                }
                resolver.update(uri, completedValues, null, null)
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }

            return mapOf(
                "savedPath" to "Download/EarlyFireWarning/$fileName",
                "uri" to uri.toString(),
            )
        } else {
            val dir = File(
                applicationContext.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS),
                "EarlyFireWarning",
            )
            if (!dir.exists()) {
                dir.mkdirs()
            }
            val file = File(dir, fileName)
            file.writeBytes(bytes)
            return mapOf(
                "savedPath" to file.absolutePath,
                "uri" to "",
            )
        }
    }

    private fun shareFileUri(uriString: String, fileName: String) {
        val uri = Uri.parse(uriString)
        val shareIntent = Intent(Intent.ACTION_SEND).apply {
            type = "text/csv"
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_SUBJECT, fileName)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val chooser = Intent.createChooser(shareIntent, "Bagikan / Buka Report CSV")
        startActivity(chooser)
    }
}
