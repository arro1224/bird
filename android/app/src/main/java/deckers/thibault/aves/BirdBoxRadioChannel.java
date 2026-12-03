package deckers.thibault.aves;

import android.Manifest;
import android.app.Activity;
import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothManager;
import android.content.*;
import android.content.pm.PackageManager;
import android.net.wifi.WifiManager;
import android.os.*;
import android.provider.Settings;
import androidx.annotation.NonNull;
import java.util.*;
import io.flutter.plugin.common.*;

/** One Activity-owned system request. No board commands, credentials or hidden APIs. */
final class BirdBoxRadioChannel implements MethodChannel.MethodCallHandler {
    private final Activity activity;
    private final MethodChannel channel;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private Pending pending;
    private static final java.util.concurrent.atomic.AtomicInteger REQUEST_SEQUENCE = new java.util.concurrent.atomic.AtomicInteger();
    private boolean disposed;
    private static final class Pending {
        final String id, radio;
        final int generation, code;
        final long started = SystemClock.elapsedRealtime();
        final MethodChannel.Result result;
        boolean before, returned;
        String action, component;
        BroadcastReceiver receiver;
        Runnable timeout;
        Pending(String id, String radio, int generation, MethodChannel.Result result) {
            this.id = id; this.radio = radio; this.generation = generation;
            this.code = 12000 + generation; this.result = result;
        }
    }
    BirdBoxRadioChannel(Activity activity, BinaryMessenger messenger) {
        this.activity = activity;
        channel = new MethodChannel(messenger, "bird_companion/phone_radios");
        channel.setMethodCallHandler(this);
    }
    @Override public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        if (disposed) { result.error("host_unavailable", "Radio host ended.", null); return; }
        if ("cancel".equals(call.method)) {
            if (pending != null && pending.id.equals(call.argument("request_id"))) finish(pending, "cancelled");
            result.success(null); return;
        }
        if ("openWifiProbe".equals(call.method)) {
            if (!BuildConfig.DEBUG) { result.error("debug_only", "Probe is available in debug builds.", null); return; }
            if (pending != null) { result.error("busy", "Finish the system request first.", null); return; }
            activity.startActivity(new Intent(activity, BirdBoxWifiProbeActivity.class));
            result.success(null); return;
        }
        String radio = call.argument("radio");
        if (!"wifi".equals(radio) && !"bluetooth".equals(radio)) { result.error("invalid_request", "Unknown radio.", null); return; }
        if ("openSettings".equals(call.method)) {
            try {
                activity.startActivity(new Intent("wifi".equals(radio) ? Settings.ACTION_WIFI_SETTINGS : Settings.ACTION_BLUETOOTH_SETTINGS));
                result.success(null);
            } catch (RuntimeException error) { result.error("settings_unavailable", "Open system settings manually.", null); }
            return;
        }
        if (!"ensureEnabled".equals(call.method)) { result.notImplemented(); return; }
        String id = call.argument("request_id");
        if (id == null || id.isEmpty() || REQUEST_SEQUENCE.get() >= 20000 || pending != null) { result.error("busy", "A radio request is already active or invalid.", null); return; }
        Pending request = pending = new Pending(id, radio, REQUEST_SEQUENCE.incrementAndGet(), result);
        try {
            if (!supported(radio)) { finish(request, "unsupported"); return; }
            if ("bluetooth".equals(radio) && Build.VERSION.SDK_INT >= 31
                    && activity.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED) {
                finish(request, "permission_denied"); return;
            }
            request.before = enabled(radio);
            if (request.before) { finish(request, "ready"); return; }
            request.action = "wifi".equals(radio) ? Settings.Panel.ACTION_WIFI : BluetoothAdapter.ACTION_REQUEST_ENABLE;
            Intent intent = new Intent(request.action);
            ComponentName component = intent.resolveActivity(activity.getPackageManager());
            if (component == null) { finish(request, "unavailable"); return; }
            request.component = component.flattenToShortString();
            request.receiver = new BroadcastReceiver() {
                @Override public void onReceive(Context context, Intent ignored) {
                    handler.post(() -> checkReturned(request));
                }
            };
            IntentFilter filter = new IntentFilter("wifi".equals(radio) ? WifiManager.WIFI_STATE_CHANGED_ACTION : BluetoothAdapter.ACTION_STATE_CHANGED);
            if (Build.VERSION.SDK_INT >= 33) activity.registerReceiver(request.receiver, filter, Context.RECEIVER_EXPORTED);
            else activity.registerReceiver(request.receiver, filter);
            request.timeout = () -> finish(request, "timeout");
            handler.postDelayed(request.timeout, 45000);
            activity.startActivityForResult(intent, request.code);
        } catch (SecurityException error) { finish(request, "permission_denied"); }
        catch (RuntimeException error) { finish(request, "unavailable"); }
    }
    boolean onActivityResult(int code) {
        Pending request = pending;
        if (request == null || request.code != code) return false;
        request.returned = true;
        // Wi-Fi Panel has no success result: re-read the real adapter state.
        checkReturned(request);
        if (pending == request) {
            handler.removeCallbacks(request.timeout);
            request.timeout = () -> finish(request, "declined");
            handler.postDelayed(request.timeout, turningOn(request.radio) ? 5000 : 0);
        }
        return true;
    }
    private void checkReturned(Pending request) {
        if (pending != request || !request.returned) return;
        try { if (enabled(request.radio)) finish(request, "ready"); }
        catch (SecurityException error) { finish(request, "permission_denied"); }
    }
    private BluetoothAdapter bluetooth() {
        BluetoothManager manager = (BluetoothManager) activity.getSystemService(Context.BLUETOOTH_SERVICE);
        return manager == null ? null : manager.getAdapter();
    }
    private WifiManager wifi() { return (WifiManager) activity.getApplicationContext().getSystemService(Context.WIFI_SERVICE); }
    private boolean supported(String radio) { return "wifi".equals(radio) ? Build.VERSION.SDK_INT >= 29 && wifi() != null : bluetooth() != null; }
    private boolean enabled(String radio) {
        if ("wifi".equals(radio)) {
            final WifiManager manager = wifi();
            return manager != null && manager.isWifiEnabled();
        }
        final BluetoothAdapter adapter = bluetooth();
        return adapter != null && adapter.isEnabled();
    }
    private boolean turningOn(String radio) {
        try {
            if ("wifi".equals(radio)) {
                final WifiManager manager = wifi();
                return manager != null && manager.getWifiState() == WifiManager.WIFI_STATE_ENABLING;
            }
            final BluetoothAdapter adapter = bluetooth();
            return adapter != null && adapter.getState() == BluetoothAdapter.STATE_TURNING_ON;
        }
        catch (RuntimeException error) { return false; }
    }
    private void finish(Pending request, String outcome) {
        if (pending != request) return;
        pending = null;
        if (request.timeout != null) handler.removeCallbacks(request.timeout);
        if (request.receiver != null) try { activity.unregisterReceiver(request.receiver); } catch (RuntimeException ignored) {}
        Map<String, Object> value = new LinkedHashMap<>();
        boolean after = false;
        try { after = enabled(request.radio); } catch (RuntimeException ignored) {}
        value.put("outcome", outcome); value.put("enabled_before", request.before); value.put("enabled_after", after);
        value.put("action", request.action); value.put("component", request.component);
        value.put("request_generation", request.generation); value.put("elapsed_ms", SystemClock.elapsedRealtime() - request.started);
        value.put("window_has_focus", activity.hasWindowFocus());
        request.result.success(value);
    }
    void dispose() {
        if (pending != null) finish(pending, "cancelled");
        disposed = true; channel.setMethodCallHandler(null);
    }
}
