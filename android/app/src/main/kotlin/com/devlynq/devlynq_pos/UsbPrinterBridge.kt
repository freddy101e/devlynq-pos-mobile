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
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.concurrent.ExecutorService

/** Direct ESC/POS output for printer-class and vendor-specific bulk interfaces. */
class UsbPrinterBridge(private val activity: Activity, private val executor: ExecutorService) {
    private val manager = activity.getSystemService(Context.USB_SERVICE) as UsbManager
    private val permissionAction = "${activity.packageName}.USB_PRINTER_PERMISSION"
    private var pendingResult: MethodChannel.Result? = null
    private var pendingDevice: UsbDevice? = null
    private var pendingBytes: ByteArray? = null
    @Volatile private var closed = false

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            @Suppress("DEPRECATION")
            val device = intent.getParcelableExtra<UsbDevice>(UsbManager.EXTRA_DEVICE) ?: return
            if (device.deviceName != pendingDevice?.deviceName) return
            if (intent.action == UsbManager.ACTION_USB_DEVICE_DETACHED) {
                failPending("USB_DISCONNECTED", "The USB printer was disconnected. Reconnect it and refresh printers.")
            } else if (intent.action == permissionAction) {
                val result = pendingResult ?: return
                val bytes = pendingBytes ?: return
                clearPending()
                if (intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false) && manager.hasPermission(device)) {
                    writeAsync(device, bytes, result)
                } else {
                    result.error("USB_PERMISSION_DENIED", "USB access is required to print. Try again and allow access.", null)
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

    private fun printerEndpoint(device: UsbDevice): Pair<UsbInterface, UsbEndpoint>? {
        // Prefer a standard printer interface on composite devices. Some ESC/POS
        // firmware instead exposes a vendor-specific interface with raw bulk OUT.
        val interfaces = (0 until device.interfaceCount).map { device.getInterface(it) }
            .sortedBy { if (it.interfaceClass == UsbConstants.USB_CLASS_PRINTER) 0 else 1 }
        for (usbInterface in interfaces) {
            if (usbInterface.interfaceClass != UsbConstants.USB_CLASS_PRINTER &&
                usbInterface.interfaceClass != UsbConstants.USB_CLASS_VENDOR_SPEC) continue
            for (endpointIndex in 0 until usbInterface.endpointCount) {
                val endpoint = usbInterface.getEndpoint(endpointIndex)
                if (endpoint.type == UsbConstants.USB_ENDPOINT_XFER_BULK &&
                    endpoint.direction == UsbConstants.USB_DIR_OUT) {
                    return usbInterface to endpoint
                }
            }
        }
        return null
    }

    fun getDevices(result: MethodChannel.Result) {
        if (!activity.packageManager.hasSystemFeature(PackageManager.FEATURE_USB_HOST)) {
            result.error("USB_UNAVAILABLE", "This Android device does not support USB host printing.", null)
            return
        }
        val attached = manager.deviceList.values.toList()
        if (attached.isEmpty()) {
            result.error("USB_NOT_DETECTED", "Android detects no USB devices. Power on the printer and connect its USB data port through a USB OTG adapter and data cable, then refresh. A charging connection alone will not work.", null)
            return
        }
        val devices = attached.filter { printerEndpoint(it) != null }
            .map { device ->
                val vendorInterface = printerEndpoint(device)?.first?.interfaceClass == UsbConstants.USB_CLASS_VENDOR_SPEC
                val name = device.productName ?: "USB device ${device.vendorId.toString(16)}:${device.productId.toString(16)}"
                mapOf("name" to if (vendorInterface) "$name (test USB compatibility)" else name, "address" to address(device))
            }.sortedBy { it["name"] }
        if (devices.isEmpty()) {
            val details = attached.joinToString("\n") { device ->
                val interfaces = (0 until device.interfaceCount).joinToString(", ") { index ->
                    val usbInterface = device.getInterface(index)
                    val endpoints = (0 until usbInterface.endpointCount).joinToString("/") { endpointIndex ->
                        val endpoint = usbInterface.getEndpoint(endpointIndex)
                        "${if (endpoint.direction == UsbConstants.USB_DIR_OUT) "OUT" else "IN"} type ${endpoint.type}"
                    }
                    "class ${usbInterface.interfaceClass} [$endpoints]"
                }
                "${device.productName ?: "USB device"} VID:PID ${device.vendorId.toString(16)}:${device.productId.toString(16)} — $interfaces"
            }
            result.error("USB_UNSUPPORTED", "Android detects USB devices, but none has a supported printer output. The device may need a USB serial driver.\n$details", null)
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
            result.error("USB_DISCONNECTED", "The USB printer is disconnected. Reconnect it, refresh printers, and select it again.", null)
            return
        }
        if (printerEndpoint(device) == null) {
            result.error("USB_UNSUPPORTED", "This device does not expose a supported USB printer interface.", null)
            return
        }
        if (pendingResult != null) {
            result.error("PERMISSION_BUSY", "A USB permission request is already in progress.", null)
            return
        }
        val bytes = values.map { it.toByte() }.toByteArray()
        if (manager.hasPermission(device)) {
            writeAsync(device, bytes, result)
            return
        }
        pendingResult = result
        pendingDevice = device
        pendingBytes = bytes
        try {
            val permission = PendingIntent.getBroadcast(
                activity, 4103, Intent(permissionAction).setPackage(activity.packageName),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            manager.requestPermission(device, permission)
        } catch (error: Exception) {
            failPending("USB_PERMISSION_FAILED", error.message ?: "Unable to request USB access.")
        }
    }

    private fun writeAsync(device: UsbDevice, bytes: ByteArray, result: MethodChannel.Result) {
        executor.execute {
            try {
                if (closed) throw IOException("Printer connection closed.")
                val (usbInterface, endpoint) = printerEndpoint(device)
                    ?: throw IOException("No supported USB printer interface found.")
                val connection = manager.openDevice(device)
                    ?: throw IOException("Unable to open the USB printer. Check its connection and USB permission.")
                try {
                    if (!connection.claimInterface(usbInterface, true)) {
                        throw IOException("Unable to claim the USB printer. Close other printing apps and try again.")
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
}
