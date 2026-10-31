
package com.soudi.wifiroam;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.SharedPreferences;
import android.database.Cursor;
import android.net.Uri;
import android.os.Binder;
import android.os.Bundle;
import android.os.Process;

public final class BridgeProvider extends ContentProvider {
    public static final Uri URI =
        Uri.parse("content://com.soudi.wifiroam.bridge");

    private static final String PREFS = "bridge_state_v1";
    private static final int MAX_QUEUE = 2048;

    @Override
    public boolean onCreate() {
        return getContext() != null;
    }

    private SharedPreferences prefs() {
        return getContext().getSharedPreferences(PREFS, 0);
    }

    private static boolean validRequest(String value) {
        return "CHECK".equals(value)
            || "LOG".equals(value)
            || value.matches("SET:(ENABLED|AUTO_RECONNECT):[01]")
            || value.matches("SET:THRESHOLD:(100|[1-9][0-9]?)");
    }

    @Override
    public synchronized Bundle call(
            String method, String arg, Bundle extras) {

        final int caller = Binder.getCallingUid();
        final boolean fromApp = caller == Process.myUid();
        final boolean fromRoot = caller == Process.ROOT_UID;

        if (!fromApp && !fromRoot) {
            throw new SecurityException(
                "Smart Wi-Fi Roaming bridge: unauthorized UID " + caller);
        }

        if (!"read".equals(method)
                && !"queue".equals(method)
                && !fromRoot) {
            throw new SecurityException(
                "Only the root module may invoke " + method);
        }

        SharedPreferences p = prefs();
        Bundle result = new Bundle();

        switch (method) {
            case "read":
                result.putBoolean("ready",
                    System.currentTimeMillis()
                        - p.getLong("published_at", 0) < 20000L);

                result.putInt("ENABLED", p.getInt("ENABLED", 0));
                result.putInt("AUTO_RECONNECT",
                    p.getInt("AUTO_RECONNECT", 0));
                result.putInt("THRESHOLD",
                    p.getInt("THRESHOLD", 60));

                result.putString("log", p.getString("log", ""));
                result.putInt("log_revision",
                    p.getInt("log_revision", 0));
                return result;

            case "queue":
                if (arg == null || !validRequest(arg)) {
                    result.putBoolean("ok", false);
                    return result;
                }

                String existing = p.getString("queue", "");

                if (existing.length() + arg.length() + 1 > MAX_QUEUE) {
                    result.putBoolean("ok", false);
                    return result;
                }

                result.putBoolean("ok",
                    p.edit()
                        .putString("queue", existing + arg + "\n")
                        .commit());
                return result;

            case "take":
                String queue = p.getString("queue", "");

                if (queue.isEmpty()) {
                    result.putString("command", "NONE");
                    return result;
                }

                int split = queue.indexOf('\n');

                if (split < 0) {
                    p.edit().remove("queue").commit();
                    result.putString("command", "NONE");
                    return result;
                }

                String command = queue.substring(0, split);

                if (!p.edit()
                        .putString("queue", queue.substring(split + 1))
                        .commit()) {
                    result.putString("command", "NONE");
                    return result;
                }

                result.putString("command", command);
                return result;

            case "publish":
                if (arg == null ||
                    !arg.matches("[01]:[01]:(100|[1-9][0-9]?)")) {
                    result.putBoolean("ok", false);
                    return result;
                }

                String[] parts = arg.split(":");

                result.putBoolean("ok",
                    p.edit()
                        .putInt("ENABLED", Integer.parseInt(parts[0]))
                        .putInt("AUTO_RECONNECT", Integer.parseInt(parts[1]))
                        .putInt("THRESHOLD", Integer.parseInt(parts[2]))
                        .putLong("published_at",
                            System.currentTimeMillis())
                        .commit());
                return result;

            case "report":
                String report = arg == null ? "" : arg;

                if (report.length() > 12000) {
                    report = report.substring(report.length() - 12000);
                }

                result.putBoolean("ok",
                    p.edit()
                        .putString("log", report)
                        .putInt("log_revision",
                            p.getInt("log_revision", 0) + 1)
                        .commit());
                return result;

            default:
                throw new IllegalArgumentException(
                    "Unknown bridge method");
        }
    }

    @Override
    public Cursor query(
            Uri uri,
            String[] projection,
            String selection,
            String[] selectionArgs,
            String sortOrder) {
        throw new UnsupportedOperationException();
    }

    @Override
    public String getType(Uri uri) {
        return null;
    }

    @Override
    public Uri insert(Uri uri, ContentValues values) {
        throw new UnsupportedOperationException();
    }

    @Override
    public int delete(
            Uri uri, String selection, String[] selectionArgs) {
        throw new UnsupportedOperationException();
    }

    @Override
    public int update(
            Uri uri,
            ContentValues values,
            String selection,
            String[] selectionArgs) {
        throw new UnsupportedOperationException();
    }
}
