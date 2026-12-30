package com.wdominic.pocketmcu

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.hardware.usb.UsbManager
import android.net.Uri
import android.provider.DocumentsContract
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.IOException

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.wdominic.pocketmcu/uf2"
        private const val PLATFORM_CHANNEL = "com.wdominic.pocketmcu/platform"
        private const val PREFS_NAME = "pocketmcu_prefs"
        private const val REQ_PICK_UF2_TREE = 4042
        private const val RPI_VID = 0x2E8A
        private const val RP2040_BOOTSEL_PID = 0x0003
        private const val RP2350_BOOTSEL_PID = 0x000F
        private val ALLOWED_PREF_KEYS = setOf("language", "themeMode", "baudRate")
    }

    private var pendingResult: MethodChannel.Result? = null
    private var pendingFileName: String? = null
    private var pendingBytes: ByteArray? = null
    private var pendingIsEn: Boolean = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PLATFORM_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setKeepScreenOn" -> {
                        val enabled = call.argument<Boolean>("enabled") == true
                        runOnUiThread {
                            if (enabled) {
                                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            } else {
                                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            }
                            result.success(null)
                        }
                    }
                    "getPreferences" -> {
                        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                        result.success(
                            mapOf(
                                "language" to prefs.getString("language", null),
                                "themeMode" to prefs.getString("themeMode", null),
                                "baudRate" to if (prefs.contains("baudRate")) {
                                    prefs.getInt("baudRate", 115200)
                                } else {
                                    null
                                }
                            )
                        )
                    }
                    "setPreference" -> {
                        val key = call.argument<String>("key")
                        if (key == null || key !in ALLOWED_PREF_KEYS) {
                            result.error("INVALID_KEY", "Unsupported preference key.", null)
                            return@setMethodCallHandler
                        }
                        val value = call.argument<Any>("value")
                        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                        val editor = prefs.edit()
                        when (value) {
                            null -> editor.remove(key)
                            is String -> editor.putString(key, value)
                            is Number -> editor.putInt(key, value.toInt())
                            else -> {
                                result.error("INVALID_VALUE", "Unsupported preference value type.", null)
                                return@setMethodCallHandler
                            }
                        }
                        editor.apply()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                val isEn = call.argument<Boolean>("isEn") == true
                when (call.method) {
                    "detectBootsel" -> result.success(detectBootselDevice(isEn))
                    "writeUf2ToTree" -> {
                        val fileName = call.argument<String>("fileName") ?: "firmware.uf2"
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes == null || bytes.isEmpty()) {
                            result.error(
                                "INVALID_ARGS",
                                if (isEn) "Empty UF2 file." else "Archivo UF2 vacío.",
                                null
                            )
                            return@setMethodCallHandler
                        }
                        if (pendingResult != null) {
                            result.error(
                                "BUSY",
                                if (isEn) {
                                    "A folder picker is already open."
                                } else {
                                    "Ya hay un selector de carpeta abierto."
                                },
                                null
                            )
                            return@setMethodCallHandler
                        }
                        pendingResult = result
                        pendingFileName = fileName
                        pendingBytes = bytes
                        pendingIsEn = isEn

                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                            addFlags(
                                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                            )
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(intent, REQ_PICK_UF2_TREE)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun detectBootselDevice(isEn: Boolean): Map<String, Any?>? {
        val usbManager = getSystemService(Context.USB_SERVICE) as? UsbManager ?: return null
        for (device in usbManager.deviceList.values) {
            if (device.vendorId == RPI_VID &&
                (device.productId == RP2040_BOOTSEL_PID || device.productId == RP2350_BOOTSEL_PID)
            ) {
                val chipLabel = when (device.productId) {
                    RP2040_BOOTSEL_PID -> if (isEn) {
                        "RP2040 (Pico / Pico W) — RPI-RP2 drive"
                    } else {
                        "RP2040 (Pico / Pico W) — unidad RPI-RP2"
                    }
                    RP2350_BOOTSEL_PID -> if (isEn) {
                        "RP2350 (Pico 2 / 2 W) — RP2350 drive"
                    } else {
                        "RP2350 (Pico 2 / 2 W) — unidad RP2350"
                    }
                    else -> "Raspberry Pi Pico BOOTSEL"
                }
                return mapOf(
                    "chipLabel" to chipLabel,
                    "vid" to device.vendorId,
                    "pid" to device.productId,
                    "productName" to device.productName
                )
            }
        }
        return null
    }

    @Deprecated("Handled for FlutterActivity compatibility")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_PICK_UF2_TREE) return

        val result = pendingResult
        val fileName = pendingFileName ?: "firmware.uf2"
        val bytes = pendingBytes
        val isEn = pendingIsEn
        pendingResult = null
        pendingFileName = null
        pendingBytes = null
        pendingIsEn = false

        if (result == null) return
        val treeUri: Uri? = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (treeUri == null || bytes == null) {
            result.success(mapOf("cancelled" to true, "bytesWritten" to 0, "fileName" to fileName))
            return
        }

        Thread {
            writeUf2OnBackground(treeUri, fileName, bytes, isEn, result)
        }.start()
    }

    private fun writeUf2OnBackground(
        treeUri: Uri,
        fileName: String,
        bytes: ByteArray,
        isEn: Boolean,
        result: MethodChannel.Result
    ) {
        try {
            val treeDocId = DocumentsContract.getTreeDocumentId(treeUri)
            val parentUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, treeDocId)
            val safeName = if (fileName.lowercase().endsWith(".uf2")) fileName else "$fileName.uf2"

            val createdUri = DocumentsContract.createDocument(
                contentResolver,
                parentUri,
                "application/octet-stream",
                safeName
            ) ?: throw IOException(
                if (isEn) {
                    "Could not create file in the selected folder. " +
                        "Make sure to select the RPI-RP2 or RP2350 drive."
                } else {
                    "No se pudo crear el archivo en la carpeta seleccionada. " +
                        "Asegúrate de seleccionar la unidad RPI-RP2 o RP2350."
                }
            )

            var written = 0
            var autoRebooted = false
            val stream = contentResolver.openOutputStream(createdUri, "w")
                ?: throw IOException(
                    if (isEn) {
                        "Could not open output stream."
                    } else {
                        "No se pudo abrir el flujo de escritura."
                    }
                )

            try {
                val chunkSize = 16 * 1024
                while (written < bytes.size) {
                    val count = minOf(chunkSize, bytes.size - written)
                    stream.write(bytes, written, count)
                    written += count
                }
                try {
                    stream.flush()
                } catch (_: IOException) {
                    // La Pico desmonta RPI-RP2 en cuanto recibe el último bloque UF2.
                    autoRebooted = true
                }
            } finally {
                try {
                    stream.close()
                } catch (_: IOException) {
                    if (written == bytes.size) {
                        autoRebooted = true
                    }
                }
            }

            runOnUiThread {
                result.success(
                    mapOf(
                        "cancelled" to false,
                        "bytesWritten" to written,
                        "fileName" to safeName,
                        "autoRebooted" to autoRebooted
                    )
                )
            }
        } catch (e: Exception) {
            runOnUiThread {
                result.error(
                    "UF2_WRITE_FAILED",
                    e.message ?: if (isEn) "Error writing UF2" else "Error escribiendo UF2",
                    null
                )
            }
        }
    }
}
