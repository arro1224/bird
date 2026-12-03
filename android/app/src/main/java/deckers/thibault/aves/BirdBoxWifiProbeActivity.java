package deckers.thibault.aves;

import android.Manifest;
import android.app.Activity;
import android.content.*;
import android.content.pm.PackageManager;
import android.net.*;
import android.net.wifi.WifiManager;
import android.os.*;
import android.provider.Settings;
import android.text.InputType;
import android.view.WindowManager;
import android.widget.*;
import androidx.annotation.NonNull;

/** Debug-only, non-exported RF probe: no Flutter navigation, BLE or business session.
 * Credentials stay in the two input views and the platform specifier; never logged/exported. */
public final class BirdBoxWifiProbeActivity extends Activity {
    private EditText ssid, password;
    private Spinner security;
    private TextView status;
    private ConnectivityManager connectivity;
    private ConnectivityManager.NetworkCallback callback;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private int generation;
    private Runnable deadline;
    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        if (!BuildConfig.DEBUG || Build.VERSION.SDK_INT < 29) { finish(); return; }
        getWindow().setFlags(WindowManager.LayoutParams.FLAG_SECURE, WindowManager.LayoutParams.FLAG_SECURE);
        connectivity = (ConnectivityManager) getSystemService(CONNECTIVITY_SERVICE);
        LinearLayout body = new LinearLayout(this); body.setOrientation(LinearLayout.VERTICAL); body.setPadding(24, 24, 24, 24);
        TextView title = new TextView(this); title.setText(R.string.wifi_probe_title); body.addView(title);
        ssid = new EditText(this); ssid.setHint(R.string.wifi_probe_ssid_hint); ssid.setSaveEnabled(false); body.addView(ssid);
        password = new EditText(this); password.setHint(R.string.wifi_probe_password_hint); password.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD); password.setSaveEnabled(false); body.addView(password);
        security = new Spinner(this); security.setAdapter(new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, new String[]{"wpa2_personal", "wpa3_personal", "wpa2_wpa3_transition"})); body.addView(security);
        Button enable = new Button(this); enable.setText(R.string.wifi_probe_open_panel); enable.setOnClickListener(v -> startActivity(new Intent(Settings.Panel.ACTION_WIFI))); body.addView(enable);
        Button start = new Button(this); start.setText(R.string.wifi_probe_start); start.setOnClickListener(v -> request()); body.addView(start);
        Button stop = new Button(this); stop.setText(R.string.wifi_probe_stop); stop.setOnClickListener(v -> { release(); status.setText(R.string.wifi_probe_released); }); body.addView(stop);
        status = new TextView(this); status.setText(getString(R.string.wifi_probe_idle, getComponentName().flattenToShortString())); body.addView(status);
        setContentView(body);
    }
    private void request() {
        release();
        if (Build.VERSION.SDK_INT < 29) return;
        WifiManager wifi = (WifiManager) getApplicationContext().getSystemService(WIFI_SERVICE);
        if (wifi == null || !wifi.isWifiEnabled()) { status.setText(R.string.wifi_probe_wifi_disabled); return; }
        String permission = Build.VERSION.SDK_INT >= 33 ? Manifest.permission.NEARBY_WIFI_DEVICES : Manifest.permission.ACCESS_FINE_LOCATION;
        if (checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED) { status.setText(R.string.wifi_probe_permission_denied); return; }
        final int owner = generation;
        final long started = SystemClock.elapsedRealtime();
        try {
            NetworkRequest spec = new NetworkRequest.Builder().addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                    .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                    .setNetworkSpecifier(BirdBoxWifiChannel.directApSpecifier(ssid.getText().toString(), password.getText().toString(), security.getSelectedItem().toString())).build();
            callback = new ConnectivityManager.NetworkCallback() {
                private void show(String value) { handler.post(() -> {
                    if (owner == generation) status.setText(getString(R.string.wifi_probe_callback, owner, SystemClock.elapsedRealtime() - started, value));
                }); }
                @Override public void onAvailable(@NonNull Network network) { show(getString(R.string.wifi_probe_available)); }
                @Override public void onUnavailable() { show(getString(R.string.wifi_probe_unavailable)); handler.post(() -> { if (owner == generation) release(); }); }
                @Override public void onLost(@NonNull Network network) { show(getString(R.string.wifi_probe_lost)); handler.post(() -> { if (owner == generation) release(); }); }
                @Override public void onLinkPropertiesChanged(@NonNull Network network, @NonNull LinkProperties properties) { show(getString(R.string.wifi_probe_link_count, properties.getLinkAddresses().size())); }
            };
            connectivity.requestNetwork(spec, callback, 30000);
            deadline = () -> { if (owner == generation) { release(); status.setText(R.string.wifi_probe_timeout); } };
            handler.postDelayed(deadline, 30000);
            status.setText(getString(R.string.wifi_probe_waiting, owner));
        } catch (RuntimeException error) { release(); status.setText(getString(R.string.wifi_probe_request_failed, error.getClass().getSimpleName())); }
    }
    private void release() {
        generation++;
        if (deadline != null) handler.removeCallbacks(deadline);
        deadline = null;
        ConnectivityManager.NetworkCallback old = callback; callback = null;
        if (old != null && connectivity != null) try { connectivity.unregisterNetworkCallback(old); } catch (RuntimeException ignored) {}
    }
    @Override protected void onDestroy() { release(); if (password != null) password.setText(""); super.onDestroy(); }
}
