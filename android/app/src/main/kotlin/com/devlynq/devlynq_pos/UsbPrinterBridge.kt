package com.devlynq.devlynq_pos

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbEndpoint
import android.hardware.usb.UsbInterface
import android.hardware.usb.UsbManager
import android.os.Build
import android.os.SystemClock
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.concurrent.ExecutorService

/**
 * Direct ESC/POS output over USB. Supported: printer-class interfaces, USB
 * serial (CDC-ACM) printers, and vendor-specific bulk interfaces. Network
 * adapters, hubs, storage, keyboards and similar are never offered as printers.
 */
class UsbPrinterBridge(private val activity: Activity, private val executor: ExecutorService) {
    private val manager = activity.getSystemService(Context.USB_SERVICE) as UsbManager
    private val permissionAction = "${activity.packageName}.USB_PRINTER_PERMISSION"
    private var pendingResult: MethodChannel.Result? = null
    private var pendingDevice: UsbDevice? = null
    private var pendingBytes: ByteArray? = null
    private var pendingSince = 0L
    @Volatile private var closed = false

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val pending = pendingDevice ?: return
            @Suppress("DEPRECATION")
            val device = intent.getParcelableExtra<UsbDevice>(UsbManager.EXTRA_DEVICE)
            if (device != null && device.deviceName != pending.deviceName) return
            if (intent.action == UsbManager.ACTION_USB_DEVICE_DETACHED) {
                if (device != null) failPending("USB_DISCONNECTED", "The USB printer was disconnected. Reconnect it and choose it again.")
            } else if (intent.action == permissionAction) {
                val result = pendingResult ?: return
                val bytes = pendingBytes ?: return
                clearPending()
                // Trust the system's own record, not only the broadcast extra.
                if (manager.hasPermission(pending)) {
                    writeAsync(pending, bytes, result)
                } else {
                    result.error("USB_PERMISSION_DENIED", "USB access is needed to print. Print again and tap Allow (tick \"always\").", null)
                }
            }
        }
    }

    init {
        val filter = IntentFilter(permissionAction).apply {
            addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
        }
        ContextCompat.registerReceiver(activity, receiver, filter, ContextCompat.RECEIVER_NOT_EXPORTED)
    }

    private fun address(device: UsbDevice) = "${device.vendorId}:${device.productId}:${device.deviceName}"

    private fun interfaces(device: UsbDevice) = (0 until device.interfaceCount).map { device.getInterface(it) }

    private fun bulkOut(usbInterface: UsbInterface): UsbEndpoint? =
        (0 until usbInterface.endpointCount).map { usbInterface.getEndpoint(it) }
            .firstOrNull { it.type == UsbConstants.USB_ENDPOINT_XFER_BULK && it.direction == UsbConstants.USB_DIR_OUT }

    /** Things that are clearly not receipt printers (network adapters, hubs, storage, input...). */
    private fun isNotAPrinter(device: UsbDevice): Boolean {
        val all = interfaces(device)
        if (all.any { it.interfaceClass == UsbConstants.USB_CLASS_PRINTER }) return false
        val name = "${device.productName ?: ""} ${device.manufacturerName ?: ""}"
        if (notPrinterName.containsMatchIn(name)) return true
        // CDC networking (ECM 6, NCM 13, MBIM 14) and RNDIS (wireless controller class).
        if (all.any { it.interfaceClass == UsbConstants.USB_CLASS_COMM && it.interfaceSubclass in setOf(6, 13, 14) }) return true
        if (all.any { it.interfaceClass == UsbConstants.USB_CLASS_WIRELESS_CONTROLLER }) return true
        return device.deviceClass in setOf(UsbConstants.USB_CLASS_HUB, UsbConstants.USB_CLASS_MASS_STORAGE, UsbConstants.USB_CLASS_HID)
    }

    /** The interface and bulk OUT endpoint to send receipts to, best match first. */
    private fun printerEndpoint(device: UsbDevice): Pair<UsbInterface, UsbEndpoint>? {
        if (isNotAPrinter(device)) return null
        val all = interfaces(device)
        val serial = all.any { it.interfaceClass == UsbConstants.USB_CLASS_COMM && it.interfaceSubclass == 2 }
        val ranked = all.mapNotNull { usbInterface ->
            val rank = when {
                usbInterface.interfaceClass == UsbConstants.USB_CLASS_PRINTER -> 0
                usbInterface.interfaceClass == UsbConstants.USB_CLASS_CDC_DATA && serial -> 1
                usbInterface.interfaceClass == UsbConstants.USB_CLASS_VENDOR_SPEC -> 2
                else -> return@mapNotNull null
            }
            val endpoint = bulkOut(usbInterface) ?: return@mapNotNull null
            Triple(rank, usbInterface, endpoint)
        }.sortedBy { it.first }
        return ranked.firstOrNull()?.let { it.second to it.third }
    }

    private fun describe(device: UsbDevice): String {
        val parts = interfaces(device).joinToString(", ") { usbInterface ->
            val endpoints = (0 until usbInterface.endpointCount).joinToString("/") { index ->
                val endpoint = usbInterface.getEndpoint(index)
                "${if (endpoint.direction == UsbConstants.USB_DIR_OUT) "OUT" else "IN"} type ${endpoint.type}"
            }
            "class ${usbInterface.interfaceClass}.${usbInterface.interfaceSubclass} [$endpoints]"
        }
        return "${device.productName ?: "USB device"} (${device.vendorId.toString(16)}:${device.productId.toString(16)}): $parts"
    }

    fun getDevices(result: MethodChannel.Result) {
        if (!activity.packageManager.hasSystemFeature(PackageManager.FEATURE_USB_HOST)) {
            result.error("USB_UNAVAILABLE", "This Android device does not support USB printers (no USB host).", null)
            return
        }
        val attached = manager.deviceList.values.toList()
        if (attached.isEmpty()) {
            result.error("USB_NOT_DETECTED", "No USB device found. Turn the printer on and connect its USB cable through an OTG adapter, then look again.", null)
            return
        }
        val devices = attached.mapNotNull { device ->
            val (usbInterface, _) = printerEndpoint(device) ?: return@mapNotNull null
            val name = device.productName?.takeIf { it.isNotBlank() }
                ?: "USB printer ${device.vendorId.toString(16)}:${device.productId.toString(16)}"
            val note = when (usbInterface.interfaceClass) {
                UsbConstants.USB_CLASS_PRINTER -> "USB printer"
                UsbConstants.USB_CLASS_CDC_DATA -> "USB serial printer"
                else -> "Possible printer: print a test to check"
            }
            Triple(usbInterface.interfaceClass != UsbConstants.USB_CLASS_PRINTER, name, mapOf("name" to name, "address" to address(device), "note" to note))
        }.sortedWith(compareBy({ it.first }, { it.second })).map { it.third }
        if (devices.isEmpty()) {
            val details = attached.joinToString("\n") { describe(it) }
            result.error("USB_UNSUPPORTED", "Android sees USB devices, but none of them is a printer. Check the printer's cable is plugged into the adapter and the printer is on.\n$details", null)
            return
        }
        result.success(devices)
    }

    fun printBytes(call: MethodCall, result: MethodChannel.Result) {
        val selectedAddress = call.argument<String>("address")
        val values = call.argument<List<Int>>("bytes")
        if (selectedAddress.isNullOrBlank() || values.isNullOrEmpty()) {
            result.error("INVALID_PRINT_JOB", "Printer address and receipt bytes are required.", null)
            return
        }
        val device = manager.deviceList.values.firstOrNull { address(it) == selectedAddress }
        if (device == null) {
            result.error("USB_DISCONNECTED", "The USB printer isn't connected. Plug it in, then choose it again in Settings → Printer.", null)
            return
        }
        if (printerEndpoint(device) == null) {
            result.error("USB_UNSUPPORTED", "The chosen USB device isn't a printer. Choose the printer in Settings → Printer.", null)
            return
        }
        if (pendingResult != null) {
            // A prompt that was dismissed without an answer must not block printing forever.
            if (SystemClock.elapsedRealtime() - pendingSince < 30_000) {
                result.error("PERMISSION_BUSY", "Android is asking for USB access. Tap Allow on the prompt.", null)
                return
            }
            failPending("USB_PERMISSION_TIMEOUT", "USB access wasn't answered.")
        }
        val bytes = values.map { it.toByte() }.toByteArray()
        if (manager.hasPermission(device)) {
            writeAsync(device, bytes, result)
            return
        }
        pendingResult = result
        pendingDevice = device
        pendingBytes = bytes
        pendingSince = SystemClock.elapsedRealtime()
        try {
            // Must be mutable: Android adds the device and the answer to this intent.
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0)
            val permission = PendingIntent.getBroadcast(
                activity, 4103, Intent(permissionAction).setPackage(activity.packageName), flags
            )
            manager.requestPermission(device, permission)
        } catch (error: Exception) {
            failPending("USB_PERMISSION_FAILED", error.message ?: "Couldn't ask for USB access.")
        }
    }

    private fun writeAsync(device: UsbDevice, bytes: ByteArray, result: MethodChannel.Result) {
        executor.execute {
            try {
                if (closed) throw IOException("Printer connection closed.")
                val (usbInterface, endpoint) = printerEndpoint(device)
                    ?: throw IOException("No USB printer interface found.")
                val connection = manager.openDevice(device)
                    ?: throw IOException("Couldn't open the USB printer. Check the cable and allow USB access.")
                try {
                    if (!connection.claimInterface(usbInterface, true)) {
                        throw IOException("Couldn't use the USB printer. Close other printing apps and try again.")
                    }
                    try {
                        var offset = 0
                        while (offset < bytes.size) {
                            if (closed) throw IOException("Printer connection closed.")
                            val count = minOf(1024, bytes.size - offset)
                            val written = connection.bulkTransfer(endpoint, bytes, offset, count, 5000)
                            if (written <= 0) {
                                throw IOException("USB transfer failed. The receipt may be incomplete; check the printer before reprinting.")
                            }
                            offset += written
                        }
                    } finally {
                        connection.releaseInterface(usbInterface)
                    }
                } finally {
                    connection.close()
                }
                activity.runOnUiThread { result.success(null) }
            } catch (error: Exception) {
                activity.runOnUiThread { result.error("USB_PRINT_FAILED", error.message ?: "USB printing failed.", null) }
            }
        }
    }

    private fun clearPending() {
        pendingResult = null
        pendingDevice = null
        pendingBytes = null
    }

    private fun failPending(code: String, message: String) {
        val result = pendingResult
        clearPending()
        result?.error(code, message, null)
    }

    fun close() {
        closed = true
        activity.unregisterReceiver(receiver)
        failPending("USB_CLOSED", "USB printing was interrupted because the app closed.")
    }

    private companion object {
        val notPrinterName = Regex(
            "(?i)\\b(lan|ethernet|network|wi-?fi|wireless|bluetooth|hub|card reader|storage|disk|keyboard|mouse|audio|camera|modem)\\b"
        )
    }
}
