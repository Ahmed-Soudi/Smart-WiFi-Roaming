
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;

/**
 * Root-only app_process helper to request connection to an
 * existing saved Wi-Fi network.
 *
 * Network IDs are supplied dynamically. No saved passwords,
 * SSIDs, or network IDs are hard-coded into this helper.
 */
public final class WifiConnect {
    private WifiConnect() {
    }

    public static void main(String[] args) {
        try {
            if (args.length != 1 ||
                    !args[0].matches("[0-9]+")) {
                throw new IllegalArgumentException(
                    "Usage: WifiConnect <saved-network-id>");
            }

            int networkId = Integer.parseInt(args[0]);

            Class<?> iBinder =
                Class.forName("android.os.IBinder");

            Class<?> serviceManager =
                Class.forName("android.os.ServiceManager");

            Method getService =
                serviceManager.getDeclaredMethod(
                    "getService", String.class);

            getService.setAccessible(true);

            Object binder =
                getService.invoke(null, "wifi");

            if (binder == null) {
                throw new IllegalStateException(
                    "Wi-Fi Binder service is unavailable");
            }

            Class<?> stub =
                Class.forName(
                    "android.net.wifi.IWifiManager$Stub");

            Method asInterface =
                stub.getMethod("asInterface", iBinder);

            asInterface.setAccessible(true);

            Object wifi =
                asInterface.invoke(null, binder);

            if (wifi == null) {
                throw new IllegalStateException(
                    "IWifiManager is unavailable");
            }

            Class<?> api =
                Class.forName(
                    "android.net.wifi.IWifiManager");

            Method connect = null;

            for (Method candidate : api.getMethods()) {
                Class<?>[] p =
                    candidate.getParameterTypes();

                if (candidate.getName().equals("connect")
                        && p.length >= 3
                        && p.length <= 6
                        && p[0].getName().equals(
                            "android.net.wifi.WifiConfiguration")
                        && p[1] == int.class) {

                    connect = candidate;
                    break;
                }
            }

            if (connect == null) {
                throw new NoSuchMethodException(
                    "IWifiManager.connect(config, networkId, ...) not found");
            }

            Class<?>[] types =
                connect.getParameterTypes();

            Object[] params =
                new Object[types.length];

            // Existing saved configuration is used unchanged.
            params[0] = null;
            params[1] = networkId;

            for (int i = 2; i < types.length; i++) {
                String type = types[i].getName();

                if (types[i] == int.class) {
                    params[i] = 0;

                } else if (types[i] == String.class) {
                    params[i] = "com.android.shell";

                } else if (type.equals(
                        "android.os.IBinder")) {

                    params[i] =
                        Class.forName("android.os.Binder")
                            .getDeclaredConstructor()
                            .newInstance();

                } else if (type.equals(
                        "android.os.Bundle")) {

                    params[i] =
                        Class.forName("android.os.Bundle")
                            .getDeclaredConstructor()
                            .newInstance();

                } else if (type.equals(
                        "android.net.wifi.IActionListener")) {

                    // The module checks the actual Wi-Fi
                    // connection after making this request.
                    params[i] = null;

                } else {
                    throw new IllegalStateException(
                        "Unsupported connect argument: " +
                        type);
                }
            }

            connect.setAccessible(true);
            connect.invoke(wifi, params);

            System.out.println(
                "WifiConnect: connection requested for saved network ID " +
                networkId);

        } catch (Throwable failure) {
            Throwable cause = failure;

            if (failure instanceof InvocationTargetException
                    && ((InvocationTargetException) failure)
                        .getCause() != null) {

                cause =
                    ((InvocationTargetException) failure)
                        .getCause();
            }

            System.err.println(
                "WifiConnect ERROR: " + cause);

            cause.printStackTrace(System.err);

            System.exit(1);
        }
    }
}
