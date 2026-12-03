package deckers.thibault.aves;

import static org.junit.Assert.*;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;
import static org.robolectric.Shadows.shadowOf;
import android.Manifest;
import androidx.annotation.NonNull;
import android.app.Activity;
import android.bluetooth.*;
import android.content.*;
import android.content.pm.*;
import android.net.wifi.WifiManager;
import android.os.Looper;
import android.provider.Settings;
import io.flutter.plugin.common.*;
import java.time.Duration;
import java.util.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.mockito.ArgumentCaptor;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk = 31, manifest = Config.NONE)
@LooperMode(LooperMode.Mode.PAUSED)
public class BirdBoxRadioChannelTest {
    private Activity activity;
    private WifiManager wifi;
    private BluetoothAdapter bluetooth;
    private BirdBoxRadioChannel channel;
    private static class Result implements MethodChannel.Result {
        Object value; String error; int completions;
        @Override public void success(Object value) { this.value = value; completions++; }
        @Override public void error(@NonNull String code, String message, Object details) { error = code; completions++; }
        @Override public void notImplemented() { error = "not_implemented"; completions++; }
        String outcome() { return (String)((Map<?, ?>)value).get("outcome"); }
    }
    @Before public void setup() {
        activity = mock(Activity.class);
        Context app = mock(Context.class);
        wifi = mock(WifiManager.class); bluetooth = mock(BluetoothAdapter.class);
        BluetoothManager manager = mock(BluetoothManager.class);
        PackageManager packages = mock(PackageManager.class);
        ResolveInfo resolved = new ResolveInfo(); resolved.activityInfo = new ActivityInfo();
        resolved.isDefault = true; resolved.match = Integer.MAX_VALUE;
        resolved.activityInfo.packageName = "system.settings"; resolved.activityInfo.name = "RadioDialog";
        resolved.activityInfo.applicationInfo = new ApplicationInfo();
        resolved.activityInfo.applicationInfo.packageName = "system.settings";
        when(packages.resolveActivity(argThat(intent -> intent != null
                && (Settings.Panel.ACTION_WIFI.equals(intent.getAction())
                || BluetoothAdapter.ACTION_REQUEST_ENABLE.equals(intent.getAction()))), anyInt()))
                .thenReturn(resolved);
        when(activity.getPackageManager()).thenReturn(packages);
        when(activity.getApplicationContext()).thenReturn(app);
        when(app.getSystemService(Context.WIFI_SERVICE)).thenReturn(wifi);
        when(activity.getSystemService(Context.BLUETOOTH_SERVICE)).thenReturn(manager);
        when(manager.getAdapter()).thenReturn(bluetooth);
        when(activity.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT)).thenReturn(PackageManager.PERMISSION_GRANTED);
        channel = new BirdBoxRadioChannel(activity, mock(BinaryMessenger.class));
    }
    @After public void cleanup() { channel.dispose(); shadowOf(Looper.getMainLooper()).idle(); }
    private Result ensure(String id, String radio) {
        Result result = new Result(); channel.onMethodCall(new MethodCall("ensureEnabled", Map.of("request_id",id,"radio",radio)),result); return result;
    }
    private int requestCode() {
        ArgumentCaptor<Integer> code = ArgumentCaptor.forClass(Integer.class);
        verify(activity, atLeastOnce()).startActivityForResult(any(Intent.class), code.capture());
        return code.getValue();
    }
    @Test public void alreadyEnabledNeverOpensSystemUi() {
        when(wifi.isWifiEnabled()).thenReturn(true);
        Result result = ensure("one", "wifi");
        assertEquals("ready",result.outcome());
        verify(activity, never()).startActivityForResult(any(),anyInt());
    }
    @Test public void wifiPanelRechecksActualStateInsteadOfActivitySuccessCode() {
        Result result = ensure("one", "wifi");
        ArgumentCaptor<Intent> intent = ArgumentCaptor.forClass(Intent.class);
        verify(activity).startActivityForResult(intent.capture(),anyInt());
        assertEquals(Settings.Panel.ACTION_WIFI,intent.getValue().getAction());
        assertEquals(0,result.completions);
        channel.onActivityResult(requestCode()); shadowOf(Looper.getMainLooper()).idle();
        assertEquals("declined",result.outcome());
    }
    @Test public void enabledWifiContinuesOnceOnlyAfterPanelReturn() {
        Result result = ensure("one","wifi"); int code = requestCode();
        when(wifi.isWifiEnabled()).thenReturn(true);
        assertEquals(0,result.completions);
        assertTrue(channel.onActivityResult(code));
        assertEquals("ready",result.outcome());
        assertFalse(channel.onActivityResult(code));
        assertEquals(1,result.completions);
    }
    @Test public void bluetoothUsesSystemEnableActionAndActualEnabledState() {
        Result result = ensure("one","bluetooth");
        ArgumentCaptor<Intent> intent = ArgumentCaptor.forClass(Intent.class);
        verify(activity).startActivityForResult(intent.capture(),anyInt());
        assertEquals(BluetoothAdapter.ACTION_REQUEST_ENABLE,intent.getValue().getAction());
        when(bluetooth.isEnabled()).thenReturn(true);
        channel.onActivityResult(requestCode()); assertEquals("ready",result.outcome());
    }
    @Test public void cancelledOldCallbackCannotFinishNewIntent() {
        Result old = ensure("one","wifi"); int oldCode = requestCode();
        channel.onMethodCall(new MethodCall("cancel",Map.of("request_id","one")),new Result());
        Result next = ensure("two","wifi"); int nextCode = requestCode();
        assertEquals("cancelled",old.outcome()); assertNotEquals(oldCode,nextCode);
        when(wifi.isWifiEnabled()).thenReturn(true);
        assertFalse(channel.onActivityResult(oldCode)); assertEquals(0,next.completions);
        channel.onActivityResult(nextCode); assertEquals("ready",next.outcome());
    }
    @Test public void permissionAndHardwareFailuresNeverLaunchUi() {
        when(activity.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT)).thenReturn(PackageManager.PERMISSION_DENIED);
        assertEquals("permission_denied",ensure("one","bluetooth").outcome());
        when(activity.getSystemService(Context.BLUETOOTH_SERVICE)).thenReturn(null);
        assertEquals("unsupported",ensure("two","bluetooth").outcome());
        verify(activity,never()).startActivityForResult(any(),anyInt());
    }
    @Test public void timeoutAndDestroyCompleteOnceAndUnregister() {
        Result result = ensure("one","wifi"); int code = requestCode();
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(45));
        assertEquals("timeout",result.outcome()); assertEquals(1,result.completions);
        assertFalse(channel.onActivityResult(code));
        verify(activity).unregisterReceiver(any(BroadcastReceiver.class));
        Result pending = ensure("two","wifi"); channel.dispose();
        assertEquals("cancelled",pending.outcome()); assertEquals(1,pending.completions);
    }
}
