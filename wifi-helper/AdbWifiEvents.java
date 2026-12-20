import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.net.wifi.WifiManager;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import java.lang.reflect.Method;
import java.io.File;

/** Privileged module process. Listens for Android Wi-Fi events without scanning or polling. */
public final class AdbWifiEvents {
    private static Context systemContext() throws Exception {
        Class<?> at = Class.forName("android.app.ActivityThread");
        Method systemMain = at.getDeclaredMethod("systemMain");
        systemMain.setAccessible(true);
        Object thread = systemMain.invoke(null);
        Method get = at.getDeclaredMethod("getSystemContext");
        get.setAccessible(true);
        return (Context) get.invoke(thread);
    }

    public static void main(String[] args) throws Exception {
        if (args.length != 1) throw new IllegalArgumentException("Usage: AdbWifiEvents <policy script>");
        final String policy = args[0];
        final File module = new File(policy).getParentFile();
        Looper.prepareMainLooper();
        Context context = systemContext();
        Handler handler = new Handler(Looper.getMainLooper());
        Runnable apply = () -> {
            if (!new File(module, "module.prop").isFile()
                    || new File(module, "disable").exists()
                    || new File(module, "remove").exists()) {
                System.exit(0);
                return;
            }
            try {
                int code = new ProcessBuilder("/system/bin/sh", policy, "apply")
                    .inheritIO().start().waitFor();
                if (code != 0) System.err.println("ADB policy returned " + code);
            } catch (Exception e) {
                System.err.println("ADB policy error: " + e);
            }
        };

        BroadcastReceiver receiver = new BroadcastReceiver() {
            @Override public void onReceive(Context ignored, Intent intent) {
                // Android's own ADB service handles the same broadcasts.
                // Debounce the transition so its disable operation finishes first.
                handler.removeCallbacks(apply);
                handler.postDelayed(apply, 1500);
            }
        };
        IntentFilter events = new IntentFilter();
        events.addAction(WifiManager.NETWORK_STATE_CHANGED_ACTION);
        events.addAction(WifiManager.WIFI_STATE_CHANGED_ACTION);
        // On older Android releases the registration overload has no flags.
        if (Build.VERSION.SDK_INT >= 33)
            context.registerReceiver(receiver, events, Context.RECEIVER_EXPORTED);
        else context.registerReceiver(receiver, events);
        System.out.println("ADB: Wi-Fi event listener registered (no polling)");
        handler.post(apply);
        try { Looper.loop(); }
        finally { context.unregisterReceiver(receiver); }
    }
}
