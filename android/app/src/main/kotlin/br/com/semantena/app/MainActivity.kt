package br.com.semantena.app

import android.bluetooth.BluetoothA2dp
import android.bluetooth.BluetoothProfile
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    companion object {
        const val EXTRA_AUTO_PLAY = "auto_play"
        const val ACTION_BLUETOOTH_AUTO_PLAY = "br.com.semantena.BLUETOOTH_AUTO_PLAY"
        private const val METHOD_CHANNEL = "br.com.semantena/bluetooth"
        private const val EVENT_CHANNEL = "br.com.semantena/bluetooth_events"
    }

    private var bluetoothEventSink: EventChannel.EventSink? = null
    private var inAppReceiver: BroadcastReceiver? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "initialize" -> result.success(null)
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, sink: EventChannel.EventSink?) {
                    bluetoothEventSink = sink
                    registerInAppBluetoothReceiver()

                    if (intent?.getBooleanExtra(EXTRA_AUTO_PLAY, false) == true) {
                        sink?.success(true)
                    }
                }

                override fun onCancel(arguments: Any?) {
                    bluetoothEventSink = null
                    unregisterInAppBluetoothReceiver()
                }
            })
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.getBooleanExtra(EXTRA_AUTO_PLAY, false) ||
            intent.action == ACTION_BLUETOOTH_AUTO_PLAY
        ) {
            bluetoothEventSink?.success(true)
        }
    }

    private fun registerInAppBluetoothReceiver() {
        inAppReceiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                val state = intent?.getIntExtra(
                    BluetoothProfile.EXTRA_STATE,
                    BluetoothProfile.STATE_DISCONNECTED
                )
                when (state) {
                    BluetoothProfile.STATE_CONNECTED -> bluetoothEventSink?.success(true)
                    BluetoothProfile.STATE_DISCONNECTED -> bluetoothEventSink?.success(false)
                }
            }
        }
        val filter = IntentFilter(BluetoothA2dp.ACTION_CONNECTION_STATE_CHANGED)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(inAppReceiver, filter, RECEIVER_EXPORTED)
        } else {
            registerReceiver(inAppReceiver, filter)
        }
    }

    private fun unregisterInAppBluetoothReceiver() {
        inAppReceiver?.let {
            try { unregisterReceiver(it) } catch (_: Exception) {}
        }
        inAppReceiver = null
    }

    override fun onDestroy() {
        unregisterInAppBluetoothReceiver()
        super.onDestroy()
    }
}
