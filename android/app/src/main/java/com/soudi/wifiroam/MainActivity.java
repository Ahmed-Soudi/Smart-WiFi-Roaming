
package com.soudi.wifiroam;

import android.app.Activity;
import android.app.AlertDialog;
import android.util.Base64;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.Map;
import android.app.DatePickerDialog;
import android.app.TimePickerDialog;
import android.graphics.Typeface;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.View;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.LinearLayout;
import android.widget.RadioButton;
import android.widget.RadioGroup;
import android.widget.ScrollView;
import android.widget.SeekBar;
import android.widget.Switch;
import android.widget.TextView;
import java.util.Calendar;
import java.util.Locale;

public final class MainActivity extends Activity {
    private static final int MIN_INTERVAL = 10;
    private static final int INTERVAL_STEP = 5;
    private static final int MAX_INTERVAL = 300;
    private static final int COOLDOWN_STEP = 5;
    private static final int MAX_COOLDOWN = 300;

    private final Handler handler = new Handler(Looper.getMainLooper());

    private Switch roaming;
    private Switch reconnect;
    private Switch pauseCharging;
    private Switch adbEnabled;
    private Button adbChoose;
    private Button adbRefresh;
    private TextView adbSummary;
    private String adbState = "0;;;WAITING";
    private Switch scheduleEnabled;
    private RadioGroup scheduleMode;
    private RadioButton scheduleOnce;
    private RadioButton scheduleWeekly;
    private Button scheduleDateButton;
    private Button scheduleOffButton;
    private Button scheduleOnButton;
    private LinearLayout scheduleDaysContainer;
    private final CheckBox[] scheduleDays = new CheckBox[7];
    private TextView scheduleStatus;
    private String scheduleDate;
    private String scheduleOff = "2300";
    private String scheduleOn = "0700";
    private boolean scheduleDirty;
    private String schedulePending = null;
    private SeekBar threshold;
    private SeekBar interval;
    private SeekBar cooldown;
    private TextView thresholdLabel;
    private TextView intervalLabel;
    private TextView cooldownLabel;
    private TextView subtitle;
    private TextView output;

    private boolean loading;
    private boolean draggingThreshold;
    private boolean draggingInterval;
    private boolean draggingCooldown;
    private boolean active;
    private boolean connectedBefore;
    private boolean userRequestedAction;
    private int seenLogRevision = -1;

    private final Runnable ticker = new Runnable() {
        @Override
        public void run() {
            if (!active) return;
            refresh();
            handler.postDelayed(this, 1500L);
        }
    };

    private static int secondsFromIntervalProgress(int progress) {
        return MIN_INTERVAL + progress * INTERVAL_STEP;
    }

    private static int intervalProgressFromSeconds(int seconds) {
        int safe = Math.max(MIN_INTERVAL, Math.min(MAX_INTERVAL, seconds));
        return Math.round((safe - MIN_INTERVAL) / (float) INTERVAL_STEP);
    }

    private static int secondsFromCooldownProgress(int progress) {
        return progress * COOLDOWN_STEP;
    }

    private static int cooldownProgressFromSeconds(int seconds) {
        int safe = Math.max(0, Math.min(MAX_COOLDOWN, seconds));
        return Math.round(safe / (float) COOLDOWN_STEP);
    }

    @Override
    public void onCreate(Bundle state) {
        super.onCreate(state);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(32, 32, 32, 32);

        ScrollView scroll = new ScrollView(this);
        scroll.addView(root);
        setContentView(scroll);

        TextView title = new TextView(this);
        title.setText("Smart Wi-Fi Roaming");
        title.setTextSize(24);
        title.setTypeface(null, Typeface.BOLD);
        root.addView(title);

        subtitle = new TextView(this);
        subtitle.setText("Checking module connection...");
        root.addView(subtitle);

        roaming = new Switch(this);
        roaming.setText("Automatic roaming");
        root.addView(roaming);

        reconnect = new Switch(this);
        reconnect.setText("Auto reconnect");
        root.addView(reconnect);

        pauseCharging = new Switch(this);
        pauseCharging.setText("Pause while charging");
        root.addView(pauseCharging);

        TextView chargingHint = new TextView(this);
        chargingHint.setText(
                "ON: Pause roaming when plugged into any charger.\n" +
                "OFF: Keep roaming active when using a power bank.");
        root.addView(chargingHint);

        thresholdLabel = new TextView(this);
        thresholdLabel.setTextSize(17);
        thresholdLabel.setText("Signal threshold (scan + candidate): 60%");
        root.addView(thresholdLabel);

        threshold = new SeekBar(this);
        threshold.setMax(99);
        threshold.setProgress(59);
        root.addView(threshold);

        intervalLabel = new TextView(this);
        intervalLabel.setTextSize(17);
        intervalLabel.setText("Signal check interval: 30 seconds");
        root.addView(intervalLabel);

        interval = new SeekBar(this);
        interval.setMax((MAX_INTERVAL - MIN_INTERVAL) / INTERVAL_STEP);
        interval.setProgress(intervalProgressFromSeconds(30));
        root.addView(interval);

        cooldownLabel = new TextView(this);
        cooldownLabel.setTextSize(17);
        cooldownLabel.setText("Cooldown after confirmed switch: 60 seconds");
        root.addView(cooldownLabel);

        cooldown = new SeekBar(this);
        cooldown.setMax(MAX_COOLDOWN / COOLDOWN_STEP);
        cooldown.setProgress(cooldownProgressFromSeconds(60));
        root.addView(cooldown);

        TextView hint = new TextView(this);
        hint.setText("Signal check interval: 10–300 seconds.\n" +
                "Full scan only if disconnected or current signal is weak.\n" +
                "Weak-signal scans back off to save battery.\n" +
                "Cooldown: 0–300 seconds (0 = off).\n" +
                "Cooldown starts after a confirmed switch.\n" +
                "Failed switches have no cooldown.\n" +
                "Failures can retry at the next check.");
        root.addView(hint);


        TextView adbTitle = new TextView(this);
        adbTitle.setText("Wireless ADB / scrcpy");
        adbTitle.setTextSize(21);
        adbTitle.setTypeface(null, Typeface.BOLD);
        root.addView(adbTitle);

        adbEnabled = new Switch(this);
        adbEnabled.setText("Manage wireless debugging on trusted Wi-Fi");
        root.addView(adbEnabled);
        adbSummary = new TextView(this);
        adbSummary.setText("Waiting for module...");
        root.addView(adbSummary);

        adbChoose = new Button(this);
        adbChoose.setText("Select trusted Wi-Fi access points");
        root.addView(adbChoose);
        adbChoose.setOnClickListener(v -> chooseAdbNetworks());
        adbRefresh = new Button(this);
        adbRefresh.setText("Refresh current Wi-Fi");
        root.addView(adbRefresh);
        adbRefresh.setOnClickListener(v -> enqueue("ADB:REFRESH"));
        TextView adbHint = new TextView(this);
        adbHint.setText("Connect to each private network, approve it in Android's Wireless debugging settings, then select it here. ADB follows network changes independently of roaming and charging pause. It uses Android's normal encrypted pairing; no port 5555. Turn automation off to stop managing ADB.");
        root.addView(adbHint);
        adbEnabled.setOnCheckedChangeListener((view, checked) -> {
            if (!loading) enqueue("ADB:ENABLE:" + (checked ? "1" : "0"));
        });

        TextView calendarTitle = new TextView(this);
        calendarTitle.setText("Wi-Fi calendar");
        calendarTitle.setTextSize(21);
        calendarTitle.setTypeface(null, Typeface.BOLD);
        root.addView(calendarTitle);

        TextView calendarHint = new TextView(this);
        calendarHint.setText(
            "Automatically turn Wi-Fi OFF and back ON. Choose a date " +
            "or recurring weekdays. Schedule is OFF until you enable it. " +
            "All times use this phone's local timezone.");
        root.addView(calendarHint);

        scheduleEnabled = new Switch(this);
        scheduleEnabled.setText("Enable Wi-Fi schedule");
        root.addView(scheduleEnabled);

        scheduleMode = new RadioGroup(this);
        scheduleMode.setOrientation(RadioGroup.HORIZONTAL);
        scheduleOnce = new RadioButton(this);
        scheduleOnce.setId(View.generateViewId());
        scheduleOnce.setText("Calendar date");
        scheduleWeekly = new RadioButton(this);
        scheduleWeekly.setId(View.generateViewId());
        scheduleWeekly.setText("Every week");
        scheduleMode.addView(scheduleOnce);
        scheduleMode.addView(scheduleWeekly);
        root.addView(scheduleMode);
        scheduleWeekly.setChecked(true);

        Calendar today = Calendar.getInstance();
        scheduleDate = String.format(Locale.US, "%04d%02d%02d",
                today.get(Calendar.YEAR),
                today.get(Calendar.MONTH) + 1,
                today.get(Calendar.DAY_OF_MONTH));

        scheduleDateButton = new Button(this);
        root.addView(scheduleDateButton);
        scheduleDateButton.setOnClickListener(view -> {
            int year = Integer.parseInt(scheduleDate.substring(0, 4));
            int month = Integer.parseInt(scheduleDate.substring(4, 6)) - 1;
            int day = Integer.parseInt(scheduleDate.substring(6, 8));
            new DatePickerDialog(this, (picker, y, m, d) -> {
                scheduleDate = String.format(Locale.US, "%04d%02d%02d",
                        y, m + 1, d);
                markScheduleDirty();
                updateScheduleLabels();
            }, year, month, day).show();
        });

        scheduleDaysContainer = new LinearLayout(this);
        scheduleDaysContainer.setOrientation(LinearLayout.VERTICAL);
        root.addView(scheduleDaysContainer);

        TextView repeatTitle = new TextView(this);
        repeatTitle.setText("Repeat on these days:");
        scheduleDaysContainer.addView(repeatTitle);
        String[] dayNames = {"Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"};
        for (int rowNumber = 0; rowNumber < 2; rowNumber++) {
            LinearLayout dayRow = new LinearLayout(this);
            dayRow.setOrientation(LinearLayout.HORIZONTAL);
            scheduleDaysContainer.addView(dayRow);
            for (int i = rowNumber * 4; i < Math.min(7, (rowNumber + 1) * 4); i++) {
                CheckBox day = new CheckBox(this);
                day.setText(dayNames[i]);
                day.setChecked(true);
                scheduleDays[i] = day;
                dayRow.addView(day);
                day.setOnCheckedChangeListener((view, checked) -> markScheduleDirty());
            }
        }

        scheduleOffButton = new Button(this);
        root.addView(scheduleOffButton);
        scheduleOffButton.setOnClickListener(view -> pickScheduleTime(true));

        scheduleOnButton = new Button(this);
        root.addView(scheduleOnButton);
        scheduleOnButton.setOnClickListener(view -> pickScheduleTime(false));

        scheduleStatus = new TextView(this);
        scheduleStatus.setText("Schedule disabled. Set your calendar and save.");
        root.addView(scheduleStatus);
        button(root, "Save Wi-Fi schedule", this::saveSchedule);

        scheduleEnabled.setOnCheckedChangeListener(
                (view, checked) -> markScheduleDirty());
        scheduleMode.setOnCheckedChangeListener((group, id) -> {
            markScheduleDirty();
            updateScheduleLabels();
        });
        updateScheduleLabels();

        button(root, "Reload settings", () -> {
            scheduleDirty = false;
            schedulePending = null;
            refresh();
        });
        button(root, "Run one check now", () -> enqueue("CHECK"));
        button(root, "Show recent log", () -> enqueue("LOG"));

        output = new TextView(this);
        output.setTextIsSelectable(true);
        output.setText("Loading settings...");
        root.addView(output);

        roaming.setOnCheckedChangeListener((view, checked) -> {
            if (!loading) enqueue("SET:ENABLED:" + (checked ? "1" : "0"));
        });

        reconnect.setOnCheckedChangeListener((view, checked) -> {
            if (!loading) enqueue("SET:AUTO_RECONNECT:" + (checked ? "1" : "0"));
        });

        pauseCharging.setOnCheckedChangeListener((view, checked) -> {
            if (!loading) enqueue("SET:PAUSE_WHILE_CHARGING:" +
                    (checked ? "1" : "0"));
        });

        threshold.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override
            public void onProgressChanged(SeekBar bar, int value, boolean fromUser) {
                thresholdLabel.setText("Signal threshold (scan + candidate): " + (value + 1) + "%");
            }

            @Override
            public void onStartTrackingTouch(SeekBar bar) {
                draggingThreshold = true;
            }

            @Override
            public void onStopTrackingTouch(SeekBar bar) {
                draggingThreshold = false;
                if (!loading) enqueue("SET:THRESHOLD:" + (bar.getProgress() + 1));
            }
        });

        interval.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override
            public void onProgressChanged(SeekBar bar, int value, boolean fromUser) {
                intervalLabel.setText("Signal check interval: " +
                        secondsFromIntervalProgress(value) + " seconds");
            }

            @Override
            public void onStartTrackingTouch(SeekBar bar) {
                draggingInterval = true;
            }

            @Override
            public void onStopTrackingTouch(SeekBar bar) {
                draggingInterval = false;
                if (!loading) enqueue("SET:INTERVAL:" +
                        secondsFromIntervalProgress(bar.getProgress()));
            }
        });

        cooldown.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override
            public void onProgressChanged(SeekBar bar, int value, boolean fromUser) {
                int seconds = secondsFromCooldownProgress(value);
                cooldownLabel.setText(seconds == 0
                        ? "Cooldown after confirmed switch: Off"
                        : "Cooldown after confirmed switch: " + seconds + " seconds");
            }

            @Override
            public void onStartTrackingTouch(SeekBar bar) {
                draggingCooldown = true;
            }

            @Override
            public void onStopTrackingTouch(SeekBar bar) {
                draggingCooldown = false;
                if (!loading) enqueue("SET:COOLDOWN:" +
                        secondsFromCooldownProgress(bar.getProgress()));
            }
        });
    }


    private static String apName(String entry) {
        String[] parts = entry.split(":", 2);
        String id = parts[0];
        String mac = id.replaceAll("(.{2})(?!$)", "$1:");
        try {
            return new String(Base64.decode(parts[1], Base64.DEFAULT),
                    StandardCharsets.UTF_8) + " (" + mac + ")";
        } catch (Exception e) {
            return mac;
        }
    }

    private void chooseAdbNetworks() {
        String[] p = adbState.split(";", -1);
        if (p.length != 4) return;
        Map<String, String> entries = new LinkedHashMap<>();
        LinkedHashSet<String> selected = new LinkedHashSet<>();
        if (!p[1].isEmpty()) for (String entry : p[1].split(",")) {
            String id = entry.split(":", 2)[0];
            entries.put(id, entry);
            selected.add(id);
        }
        final String currentId = p[2].isEmpty() ? "" : p[2].split(":", 2)[0];
        if (!currentId.isEmpty()) entries.put(currentId, p[2]);
        if (entries.isEmpty()) {
            new AlertDialog.Builder(this).setTitle("No access point available")
                .setMessage("Connect to a trusted Wi-Fi network and tap Refresh current Wi-Fi.")
                .setPositiveButton("OK", null).show();
            return;
        }
        String[] ids = entries.keySet().toArray(new String[0]);
        String[] labels = new String[ids.length];
        boolean[] checked = new boolean[ids.length];
        for (int i = 0; i < ids.length; i++) {
            labels[i] = apName(entries.get(ids[i])) +
                (ids[i].equals(currentId) ? " • connected" : "");
            checked[i] = selected.contains(ids[i]);
        }
        new AlertDialog.Builder(this)
            .setTitle("Trusted access points")
            .setMultiChoiceItems(labels, checked, (dialog, which, value) -> checked[which] = value)
            .setNegativeButton("Cancel", null)
            .setPositiveButton("Save", (dialog, which) -> {
                StringBuilder payload = new StringBuilder("ADB:SELECT:");
                boolean first = true;
                for (int i = 0; i < ids.length; i++) if (checked[i]) {
                    if (!first) payload.append(',');
                    payload.append(ids[i]);
                    first = false;
                }
                enqueue(payload.toString());
            }).show();
    }

    private void refreshAdb(Bundle state) {
        adbState = state.getString("ADB_STATE", "0;;;WAITING");
        String[] p = adbState.split(";", -1);
        if (p.length != 4) return;
        adbEnabled.setChecked("1".equals(p[0]));
        int count = p[1].isEmpty() ? 0 : p[1].split(",").length;
        String status;
        switch (p[3]) {
            case "TRUSTED": status = "Trusted access point: ADB requested ON."; break;
            case "BLOCKED": status = "Untrusted or disconnected: ADB requested OFF."; break;
            case "MANUAL": status = "Automation OFF. Android manages ADB normally."; break;
            case "ERROR": status = "ADB setting could not be changed. Check module log."; break;
            default: status = "Waiting for Wi-Fi event listener.";
        }
        adbSummary.setText("Current: " + (p[2].isEmpty() ? "Not connected" : apName(p[2])) +
            "\nTrusted access points: " + count + "\n" + status);
    }

    private void markScheduleDirty() {
        if (!loading) {
            scheduleDirty = true;
            if (scheduleStatus != null)
                scheduleStatus.setText("Unsaved schedule changes. Tap Save Wi-Fi schedule.");
        }
    }

    private void updateScheduleLabels() {
        if (scheduleDateButton == null) return;
        scheduleDateButton.setText("Date: " +
            scheduleDate.substring(0, 4) + "-" +
            scheduleDate.substring(4, 6) + "-" +
            scheduleDate.substring(6, 8));
        scheduleOffButton.setText("Turn Wi-Fi OFF at " +
            scheduleOff.substring(0, 2) + ":" + scheduleOff.substring(2));
        scheduleOnButton.setText("Turn Wi-Fi ON at " +
            scheduleOn.substring(0, 2) + ":" + scheduleOn.substring(2));
        boolean once = scheduleOnce.isChecked();
        scheduleDateButton.setVisibility(once ? View.VISIBLE : View.GONE);
        scheduleDaysContainer.setVisibility(once ? View.GONE : View.VISIBLE);
    }

    private void pickScheduleTime(boolean off) {
        String time = off ? scheduleOff : scheduleOn;
        int hour = Integer.parseInt(time.substring(0, 2));
        int minute = Integer.parseInt(time.substring(2));
        new TimePickerDialog(this, (picker, h, m) -> {
            String picked = String.format(Locale.US, "%02d%02d", h, m);
            if (off) scheduleOff = picked;
            else scheduleOn = picked;
            markScheduleDirty();
            updateScheduleLabels();
        }, hour, minute, true).show();
    }

    private String schedulePayload() {
        StringBuilder mask = new StringBuilder();
        for (CheckBox box : scheduleDays)
            mask.append(box.isChecked() ? '1' : '0');
        return "SCHEDULE:" + (scheduleEnabled.isChecked() ? "1" : "0") +
            ":" + (scheduleOnce.isChecked() ? "ONCE" : "WEEKLY") +
            ":" + scheduleDate + ":" + scheduleOff + ":" + scheduleOn +
            ":" + mask.toString();
    }

    private void saveSchedule() {
        if (scheduleOff.equals(scheduleOn)) {
            scheduleStatus.setText("Choose different OFF and ON times.");
            return;
        }
        String payload = schedulePayload();
        if (scheduleWeekly.isChecked() && payload.endsWith(":0000000")) {
            scheduleStatus.setText("Select at least one weekday.");
            return;
        }
        schedulePending = payload;
        scheduleDirty = true;
        enqueue(payload);
        scheduleStatus.setText("Saving calendar through the root module...");
    }

    private void button(LinearLayout parent, String title, Runnable task) {
        Button button = new Button(this);
        button.setText(title);
        parent.addView(button);
        button.setOnClickListener(view -> task.run());
    }

    private void enqueue(String command) {
        userRequestedAction = true;

        try {
            Bundle response = getContentResolver().call(
                    BridgeProvider.URI, "queue", command, null);

            if (response == null || !response.getBoolean("ok", false)) {
                output.setText("The module request could not be queued.");
                return;
            }

            output.setText("Queued: " + command +
                    "\nWaiting for the module to apply it...");

        } catch (Exception e) {
            output.setText("Bridge error: " + e.getMessage());
        }
    }

    private void refresh() {
        if (output == null) return;

        try {
            Bundle state = getContentResolver().call(
                    BridgeProvider.URI, "read", null, null);

            if (state == null) {
                throw new IllegalStateException("No module bridge response");
            }

            boolean ready = state.getBoolean("ready", false);
            subtitle.setText(ready
                    ? "Connected to root module (app has no root permission)"
                    : "Root module service unavailable");

            adbEnabled.setEnabled(ready);
            adbChoose.setEnabled(ready);
            adbRefresh.setEnabled(ready);
            roaming.setEnabled(ready);
            reconnect.setEnabled(ready);
            pauseCharging.setEnabled(ready);
            threshold.setEnabled(ready);
            interval.setEnabled(ready);
            cooldown.setEnabled(ready);
            scheduleEnabled.setEnabled(ready);
            scheduleOnce.setEnabled(ready);
            scheduleWeekly.setEnabled(ready);
            scheduleDateButton.setEnabled(ready);
            scheduleOffButton.setEnabled(ready);
            scheduleOnButton.setEnabled(ready);
            for (CheckBox day : scheduleDays) day.setEnabled(ready);

            if (ready) {
                loading = true;
                try {
                    refreshAdb(state);
                    roaming.setChecked(state.getInt("ENABLED", 1) == 1);
                    reconnect.setChecked(state.getInt("AUTO_RECONNECT", 1) == 1);
                    pauseCharging.setChecked(
                            state.getInt("PAUSE_WHILE_CHARGING", 1) == 1);

                    String publishedSchedule = "SCHEDULE:" +
                        state.getInt("SCHEDULE_ENABLED", 0) + ":" +
                        state.getString("SCHEDULE_MODE", "WEEKLY") + ":" +
                        state.getString("SCHEDULE_DATE", "20261208") + ":" +
                        state.getString("SCHEDULE_START", "2300") + ":" +
                        state.getString("SCHEDULE_END", "0700") + ":" +
                        state.getString("SCHEDULE_DAYS", "1111111");

                    if (schedulePending != null &&
                            publishedSchedule.equals(schedulePending)) {
                        schedulePending = null;
                        scheduleDirty = false;
                        scheduleStatus.setText("Wi-Fi calendar schedule saved.");
                    }

                    if (!scheduleDirty) {
                        scheduleEnabled.setChecked(
                            state.getInt("SCHEDULE_ENABLED", 0) == 1);
                        if ("ONCE".equals(state.getString("SCHEDULE_MODE", "WEEKLY")))
                            scheduleOnce.setChecked(true);
                        else
                            scheduleWeekly.setChecked(true);
                        scheduleDate = state.getString("SCHEDULE_DATE", scheduleDate);
                        scheduleOff = state.getString("SCHEDULE_START", "2300");
                        scheduleOn = state.getString("SCHEDULE_END", "0700");
                        String mask = state.getString("SCHEDULE_DAYS", "1111111");
                        if (mask.length() == 7) {
                            for (int i = 0; i < 7; i++)
                                scheduleDays[i].setChecked(mask.charAt(i) == '1');
                        }
                        updateScheduleLabels();
                        if (schedulePending == null && !scheduleDirty) {
                            scheduleStatus.setText(
                                scheduleEnabled.isChecked()
                                    ? "Schedule enabled. Times use your device clock."
                                    : "Schedule disabled.");
                        }
                    }

                    if (!draggingThreshold) {
                        int value = Math.max(1, Math.min(100,
                                state.getInt("THRESHOLD", 60)));
                        threshold.setProgress(value - 1);
                    }

                    if (!draggingInterval) {
                        interval.setProgress(intervalProgressFromSeconds(
                                state.getInt("INTERVAL", 30)));
                    }

                    if (!draggingCooldown) {
                        cooldown.setProgress(cooldownProgressFromSeconds(
                                state.getInt("COOLDOWN", 60)));
                    }
                } finally {
                    loading = false;
                }

                if (!connectedBefore && !userRequestedAction) {
                    output.setText("Settings synchronized with the root module.");
                }
                connectedBefore = true;

            } else {
                if (connectedBefore && !userRequestedAction) {
                    output.setText("Module connection lost. Check the module service.");
                } else if (!connectedBefore && !userRequestedAction) {
                    output.setText("Module service is not responding yet.");
                }
                connectedBefore = false;
            }

            int logRevision = state.getInt("log_revision", 0);
            if (seenLogRevision < 0) {
                seenLogRevision = logRevision;
            } else if (logRevision != seenLogRevision) {
                seenLogRevision = logRevision;
                output.setText(state.getString("log", "(No output)"));
            }

        } catch (Exception e) {
            loading = false;
            connectedBefore = false;
            subtitle.setText("Module bridge unavailable");
            adbEnabled.setEnabled(false);
            adbChoose.setEnabled(false);
            adbRefresh.setEnabled(false);
            roaming.setEnabled(false);
            reconnect.setEnabled(false);
            pauseCharging.setEnabled(false);
            threshold.setEnabled(false);
            interval.setEnabled(false);
            cooldown.setEnabled(false);
            scheduleEnabled.setEnabled(false);
            scheduleOnce.setEnabled(false);
            scheduleWeekly.setEnabled(false);
            scheduleDateButton.setEnabled(false);
            scheduleOffButton.setEnabled(false);
            scheduleOnButton.setEnabled(false);
            for (CheckBox day : scheduleDays) day.setEnabled(false);
            output.setText("Bridge error: " + e.getMessage());
        }
    }

    @Override
    protected void onResume() {
        super.onResume();
        active = true;
        handler.removeCallbacks(ticker);
        handler.post(ticker);
    }

    @Override
    protected void onPause() {
        active = false;
        handler.removeCallbacks(ticker);
        super.onPause();
    }
}
