import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.net.wifi.WifiManager;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import java.lang.reflect.Method;
import java.lang.reflect.Constructor;
import android.app.Instrumentation;
import java.io.File;

/** Privileged module process. Listens for Android Wi-Fi events without scanning or polling. */
public final class AdbWifiEvents {
    // Strong references keep the framework's receiver dispatcher alive.
    private static Object dispatcher;
    private static Object receiverToken;
    private static Object activityManager;

    private static Context systemContext() throws Exception {
        Class<?> at = Class.forName("android.app.ActivityThread");
        Method systemMain = at.getDeclaredMethod("systemMain");
        systemMain.setAccessible(true);
        Object thread = systemMain.invoke(null);
        Method get = at.getDeclaredMethod("getSystemContext");
        get.setAccessible(true);
        return (Context) get.invoke(thread);
    }

    // ContextImpl normally supplies an IApplicationThread belonging to an
    // APK process registered with ActivityManager. app_process is not such a
    // process. Register this root process with a null application thread,
    // letting ActivityManager use the real Binder caller UID/PID.
    private static void register(Context context, Handler handler,
            BroadcastReceiver receiver, IntentFilter filter) throws Exception {
        Class<?> rd = Class.forName("android.app.LoadedApk$ReceiverDispatcher");
        Constructor<?> constructor = rd.getDeclaredConstructor(BroadcastReceiver.class,
            Context.class, Handler.class, Instrumentation.class, boolean.class);
        constructor.setAccessible(true);
        dispatcher = constructor.newInstance(receiver, context, handler, null, true);
        Method getReceiver = rd.getDeclaredMethod("getIIntentReceiver");
        getReceiver.setAccessible(true);
        receiverToken = getReceiver.invoke(dispatcher);
        Class<?> am = Class.forName("android.app.ActivityManager");
        Method getService = am.getDeclaredMethod("getService");
        getService.setAccessible(true);
        activityManager = getService.invoke(null);
        Class<?> iam = Class.forName("android.app.IActivityManager");
        Class<?> appThread = Class.forName("android.app.IApplicationThread");
        Class<?> intentReceiver = Class.forName("android.content.IIntentReceiver");
        if (Build.VERSION.SDK_INT >= 31) {
            Method method = iam.getMethod("registerReceiverWithFeature",
                appThread, String.class, String.class, String.class, intentReceiver,
                IntentFilter.class, String.class, int.class, int.class);
            method.invoke(activityManager, null, null, null, "wifi_smart_roam.adb",
                receiverToken, filter, null, 0,
                Build.VERSION.SDK_INT >= 33 ? Context.RECEIVER_EXPORTED : 0);
        } else {
            Method method = iam.getMethod("registerReceiver", appThread, String.class,
                intentReceiver, IntentFilter.class, String.class, int.class, int.class);
            method.invoke(activityManager, null, null, receiverToken, filter, null, 0, 0);
        }
    }

    private static void unregister() {
        if (receiverToken == null || activityManager == null) return;
        try {
            Class<?> iam = Class.forName("android.app.IActivityManager");
            iam.getMethod("unregisterReceiver", Class.forName("android.content.IIntentReceiver"))
                .invoke(activityManager, receiverToken);
        } catch (Exception ignored) { }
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
        register(context, handler, receiver, events);
        System.out.println("ADB: Wi-Fi event listener registered (no polling)");
        handler.post(apply);
        try { Looper.loop(); }
        finally { unregister(); }
    }
}
