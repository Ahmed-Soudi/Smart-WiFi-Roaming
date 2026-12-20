
package com.soudi.wifiroam;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.SharedPreferences;
import android.database.Cursor;
import android.net.Uri;
import android.os.Binder;
import android.os.Bundle;
import android.os.Process;
import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeParseException;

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

    private static int validInterval(String value) {
        if (value == null ||
            !value.matches("[1-9][0-9]{1,2}")) {
            return -1;
        }

        int seconds = Integer.parseInt(value);

        return seconds >= 10 &&
               seconds <= 300 &&
               seconds % 5 == 0 ? seconds : -1;
    }

    private static int validCooldown(String value) {
        if (value == null ||
            !value.matches("(0|[1-9][0-9]{0,2})")) {
            return -1;
        }

        int seconds = Integer.parseInt(value);

        return seconds <= 300 &&
               seconds % 5 == 0 ? seconds : -1;
    }


    // enabled:mode:YYYYMMDD:HHMM:HHMM:Mon..Sun bitmap
    private static boolean validSchedule(String value) {
        if (value == null) return false;
        String[] parts = value.split(":", -1);
        if (parts.length != 6 ||
                !parts[0].matches("[01]") ||
                !parts[1].matches("ONCE|WEEKLY") ||
                !parts[2].matches("[0-9]{8}") ||
                !parts[3].matches("[0-9]{4}") ||
                !parts[4].matches("[0-9]{4}") ||
                !parts[5].matches("[01]{7}")) return false;

        try {
            LocalDate.parse(parts[2], DateTimeFormatter.BASIC_ISO_DATE);
        } catch (DateTimeParseException e) {
            return false;
        }

        for (int i = 3; i <= 4; i++) {
            int hour = Integer.parseInt(parts[i].substring(0, 2));
            int minute = Integer.parseInt(parts[i].substring(2, 4));
            if (hour > 23 || minute > 59) return false;
        }
        if (parts[3].equals(parts[4])) return false;
        if ("WEEKLY".equals(parts[1]) && "0000000".equals(parts[5]))
            return false;
        return true;
    }

    private static boolean validRequest(String value) {
        if (value == null) return false;

        if ("ADB:REFRESH".equals(value) || value.matches("ADB:ENABLE:[01]") ||
            (value.length() <= 1035 && value.matches("ADB:SELECT:(?:[0-9a-f]{12}(?:,[0-9a-f]{12})*)?")))
            return true;

        if ("CHECK".equals(value) ||
            "LOG".equals(value)) return true;

        if (value.startsWith("SCHEDULE:")) {
            return validSchedule(
                value.substring("SCHEDULE:".length()));
        }

        if (value.matches(
                "SET:(ENABLED|AUTO_RECONNECT|PAUSE_WHILE_CHARGING):[01]"))
            return true;

        if (value.matches(
                "SET:THRESHOLD:(100|[1-9][0-9]?)"))
            return true;

        if (value.startsWith("SET:INTERVAL:")) {
            return validInterval(
                value.substring(
                    "SET:INTERVAL:".length())) >= 0;
        }

        if (value.startsWith("SET:COOLDOWN:")) {
            return validCooldown(
                value.substring(
                    "SET:COOLDOWN:".length())) >= 0;
        }

        return false;
    }

    @Override
    public synchronized Bundle call(
            String method,
            String arg,
            Bundle extras) {

        int caller = Binder.getCallingUid();

        boolean fromApp = caller == Process.myUid();
        boolean fromRoot = caller == Process.ROOT_UID;

        if (!fromApp && !fromRoot) {
            throw new SecurityException(
                "Unauthorized bridge caller: " + caller);
        }

        if (!"read".equals(method) &&
            !"queue".equals(method) &&
            !fromRoot) {
            throw new SecurityException(
                "Only module root may invoke " + method);
        }

        SharedPreferences p = prefs();
        Bundle result = new Bundle();

        switch (method) {
            case "read":
                result.putBoolean(
                    "ready",
                    System.currentTimeMillis() -
                    p.getLong("published_at", 0) < 20000L);

                result.putInt(
                    "ENABLED",
                    p.getInt("ENABLED", 1));

                result.putInt(
                    "AUTO_RECONNECT",
                    p.getInt("AUTO_RECONNECT", 1));

                result.putInt(
                    "THRESHOLD",
                    p.getInt("THRESHOLD", 60));

                result.putInt(
                    "INTERVAL",
                    p.getInt("INTERVAL", 30));

                result.putInt(
                    "COOLDOWN",
                    p.getInt("COOLDOWN", 60));

                result.putInt(
                    "PAUSE_WHILE_CHARGING",
                    p.getInt("PAUSE_WHILE_CHARGING", 1));

                result.putInt("SCHEDULE_ENABLED",
                    p.getInt("SCHEDULE_ENABLED", 0));
                result.putString("SCHEDULE_MODE",
                    p.getString("SCHEDULE_MODE", "WEEKLY"));
                result.putString("SCHEDULE_DATE",
                    p.getString("SCHEDULE_DATE", "20261208"));
                result.putString("SCHEDULE_START",
                    p.getString("SCHEDULE_START", "2300"));
                result.putString("SCHEDULE_END",
                    p.getString("SCHEDULE_END", "0700"));
                result.putString("SCHEDULE_DAYS",
                    p.getString("SCHEDULE_DAYS", "1111111"));

                result.putString("ADB_STATE", p.getString("ADB_STATE", "0;;;WAITING"));

                result.putString(
                    "log",
                    p.getString("log", ""));

                result.putInt(
                    "log_revision",
                    p.getInt("log_revision", 0));

                return result;

            case "queue":
                if (!validRequest(arg)) {
                    result.putBoolean("ok", false);
                    return result;
                }

                String existing =
                    p.getString("queue", "");

                if (existing.length() +
                    arg.length() + 1 > MAX_QUEUE) {
                    result.putBoolean("ok", false);
                    return result;
                }

                result.putBoolean(
                    "ok",
                    p.edit()
                        .putString(
                            "queue",
                            existing + arg + "\n")
                        .commit());

                return result;

            case "take":
                String queue =
                    p.getString("queue", "");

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

                String command =
                    queue.substring(0, split);

                if (!p.edit()
                        .putString(
                            "queue",
                            queue.substring(split + 1))
                        .commit()) {
                    result.putString("command", "NONE");
                    return result;
                }

                result.putString("command", command);
                return result;

            case "publish":
                // ENABLED:AUTO_RECONNECT:THRESHOLD:
                // INTERVAL:COOLDOWN:PAUSE_WHILE_CHARGING
                if (arg == null || !arg.matches(
                    "[01]:[01]:(100|[1-9][0-9]?):[1-9][0-9]{1,2}:(0|[1-9][0-9]{0,2}):[01]")) {
                    result.putBoolean("ok", false);
                    return result;
                }

                String[] parts = arg.split(":");

                int interval = validInterval(parts[3]);
                int cooldown = validCooldown(parts[4]);

                if (interval < 0 || cooldown < 0) {
                    result.putBoolean("ok", false);
                    return result;
                }

                result.putBoolean(
                    "ok",
                    p.edit()
                        .putInt(
                            "ENABLED",
                            Integer.parseInt(parts[0]))
                        .putInt(
                            "AUTO_RECONNECT",
                            Integer.parseInt(parts[1]))
                        .putInt(
                            "THRESHOLD",
                            Integer.parseInt(parts[2]))
                        .putInt("INTERVAL", interval)
                        .putInt("COOLDOWN", cooldown)
                        .putInt("PAUSE_WHILE_CHARGING",
                            Integer.parseInt(parts[5]))
                        .putLong(
                            "published_at",
                            System.currentTimeMillis())
                        .commit());

                return result;

            case "publishAdb":
                if (arg == null || arg.length() > 25000 ||
                    !arg.matches("[01];(?:[0-9a-f]{12}:[A-Za-z0-9+/=]{1,256}(?:,[0-9a-f]{12}:[A-Za-z0-9+/=]{1,256})*)?;(?:[0-9a-f]{12}:[A-Za-z0-9+/=]{1,256})?;(MANUAL|TRUSTED|BLOCKED|WAITING|ERROR)")) {
                    result.putBoolean("ok", false);
                    return result;
                }
                result.putBoolean("ok", p.edit().putString("ADB_STATE", arg).commit());
                return result;

            case "publishSchedule":
                if (!validSchedule(arg)) {
                    result.putBoolean("ok", false);
                    return result;
                }
                String[] calendar = arg.split(":", -1);
                result.putBoolean("ok",
                    p.edit()
                        .putInt("SCHEDULE_ENABLED",
                            Integer.parseInt(calendar[0]))
                        .putString("SCHEDULE_MODE", calendar[1])
                        .putString("SCHEDULE_DATE", calendar[2])
                        .putString("SCHEDULE_START", calendar[3])
                        .putString("SCHEDULE_END", calendar[4])
                        .putString("SCHEDULE_DAYS", calendar[5])
                        .commit());
                return result;

            case "report":
                String report =
                    arg == null ? "" : arg;

                if (report.length() > 12000) {
                    report = report.substring(
                        report.length() - 12000);
                }

                result.putBoolean(
                    "ok",
                    p.edit()
                        .putString("log", report)
                        .putInt(
                            "log_revision",
                            p.getInt("log_revision", 0) + 1)
                        .commit());

                return result;

            default:
                throw new IllegalArgumentException(
                    "Unknown bridge method: " + method);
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
    public Uri insert(
            Uri uri,
            ContentValues values) {
        throw new UnsupportedOperationException();
    }

    @Override
    public int delete(
            Uri uri,
            String selection,
            String[] selectionArgs) {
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
