package deckers.thibault.aves;

import static org.junit.Assert.*;
import android.net.wifi.WifiManager;
import android.view.*;
import android.widget.*;
import java.lang.reflect.Field;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.Config;
import org.robolectric.android.controller.ActivityController;

@RunWith(RobolectricTestRunner.class)
@Config(sdk = 31)
public class BirdBoxWifiProbeActivityTest {
    private Object field(Object activity, String name) throws Exception {
        Field field = activity.getClass().getDeclaredField(name); field.setAccessible(true); return field.get(activity);
    }
    private Button start(View view) {
        if (view instanceof Button && ((Button)view).getText().toString().equals("发起一次原生入网请求")) return (Button)view;
        if (view instanceof ViewGroup) for (int i=0; i<((ViewGroup)view).getChildCount(); i++) {
            Button found = start(((ViewGroup)view).getChildAt(i)); if (found != null) return found;
        }
        return null;
    }
    @Test public void disabledWifiCannotStartARequest() throws Exception {
        try (ActivityController<BirdBoxWifiProbeActivity> controller = Robolectric.buildActivity(BirdBoxWifiProbeActivity.class).setup()) {
            BirdBoxWifiProbeActivity activity = controller.get();
            WifiManager wifi = (WifiManager)activity.getApplicationContext().getSystemService(android.content.Context.WIFI_SERVICE);
            wifi.setWifiEnabled(false);
            start(activity.getWindow().getDecorView()).performClick();
            assertNull(field(activity,"callback"));
            assertTrue(((TextView)field(activity,"status")).getText().toString().contains("Wi-Fi 未开启"));
        }
    }
    @Test public void credentialsAreNotSavedAndAreClearedWhenActivityEnds() throws Exception {
        try (ActivityController<BirdBoxWifiProbeActivity> controller = Robolectric.buildActivity(BirdBoxWifiProbeActivity.class).setup()) {
            BirdBoxWifiProbeActivity activity = controller.get();
            EditText password = (EditText)field(activity,"password");
            assertFalse(password.isSaveEnabled());
            assertTrue((activity.getWindow().getAttributes().flags & WindowManager.LayoutParams.FLAG_SECURE) != 0);
            password.setText("fixture-only-not-a-real-password");
            controller.pause().stop().destroy();
            assertEquals("",password.getText().toString());
            assertNull(field(activity,"callback"));
        }
    }
}
