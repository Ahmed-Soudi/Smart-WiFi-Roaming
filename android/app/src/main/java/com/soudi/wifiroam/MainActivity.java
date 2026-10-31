
package com.soudi.wifiroam;

import android.app.Activity;
import android.graphics.Typeface;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.SeekBar;
import android.widget.Switch;
import android.widget.TextView;

public final class MainActivity extends Activity {
    private final Handler handler =
        new Handler(Looper.getMainLooper());

    private Switch roaming;
    private Switch reconnect;
    private SeekBar threshold;
    private SeekBar interval;
    private TextView thresholdLabel;
    private TextView intervalLabel;
    private TextView subtitle;
    private TextView output;

    private boolean loading;
    private boolean draggingThreshold;
    private boolean draggingInterval;
    private boolean active;
    private int seenLogRevision = -1;

    private static final int MIN_INTERVAL = 10;
    private static final int INTERVAL_STEP = 5;
    private static final int MAX_INTERVAL = 300;

    private final Runnable ticker = new Runnable() {
        @Override
        public void run() {
            if (!active) return;

            refresh();
            handler.postDelayed(this, 1500L);
        }
    };

    private static int secondsFromProgress(int progress) {
        return MIN_INTERVAL + progress * INTERVAL_STEP;
    }

    private static int progressFromSeconds(int seconds) {
        int safe = Math.max(
            MIN_INTERVAL,
            Math.min(MAX_INTERVAL, seconds));

        return Math.round(
            (safe - MIN_INTERVAL) /
            (float) INTERVAL_STEP);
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
        subtitle.setText("Connecting to module bridge...");
        root.addView(subtitle);

        roaming = new Switch(this);
        roaming.setText("Automatic roaming");
        root.addView(roaming);

        reconnect = new Switch(this);
        reconnect.setText("Auto reconnect");
        root.addView(reconnect);

        thresholdLabel = new TextView(this);
        thresholdLabel.setTextSize(17);
        thresholdLabel.setText(
            "Minimum candidate signal: 60%");
        root.addView(thresholdLabel);

        threshold = new SeekBar(this);
        threshold.setMax(99);
        threshold.setProgress(59);
        root.addView(threshold);

        intervalLabel = new TextView(this);
        intervalLabel.setTextSize(17);
        intervalLabel.setText(
            "Delay between checks: 30 seconds");
        root.addView(intervalLabel);

        interval = new SeekBar(this);
        interval.setMax(
            (MAX_INTERVAL - MIN_INTERVAL) / INTERVAL_STEP);
        interval.setProgress(progressFromSeconds(30));
        root.addView(interval);

        TextView hint = new TextView(this);
        hint.setText(
            "10–300 seconds in 5-second steps. " +
            "The delay starts after a check finishes. " +
            "Switch cooldown: 60 seconds.");
        root.addView(hint);

        button(root, "Reload settings", this::refresh);

        button(root, "Run one check now",
            () -> enqueue("CHECK"));

        button(root, "Show recent log",
            () -> enqueue("LOG"));

        output = new TextView(this);
        output.setTextIsSelectable(true);
        output.setText("Waiting for module...");
        root.addView(output);

        roaming.setOnCheckedChangeListener(
            (view, checked) -> {
                if (!loading) {
                    enqueue("SET:ENABLED:" +
                        (checked ? "1" : "0"));
                }
            });

        reconnect.setOnCheckedChangeListener(
            (view, checked) -> {
                if (!loading) {
                    enqueue("SET:AUTO_RECONNECT:" +
                        (checked ? "1" : "0"));
                }
            });

        threshold.setOnSeekBarChangeListener(
            new SeekBar.OnSeekBarChangeListener() {

                @Override
                public void onProgressChanged(
                        SeekBar bar, int value,
                        boolean fromUser) {

                    thresholdLabel.setText(
                        "Minimum candidate signal: " +
                        (value + 1) + "%");
                }

                @Override
                public void onStartTrackingTouch(
                        SeekBar bar) {

                    draggingThreshold = true;
                }

                @Override
                public void onStopTrackingTouch(
                        SeekBar bar) {

                    draggingThreshold = false;

                    if (!loading) {
                        enqueue("SET:THRESHOLD:" +
                            (bar.getProgress() + 1));
                    }
                }
            });

        interval.setOnSeekBarChangeListener(
            new SeekBar.OnSeekBarChangeListener() {

                @Override
                public void onProgressChanged(
                        SeekBar bar, int progress,
                        boolean fromUser) {

                    intervalLabel.setText(
                        "Delay between checks: " +
                        secondsFromProgress(progress) +
                        " seconds");
                }

                @Override
                public void onStartTrackingTouch(
                        SeekBar bar) {

                    draggingInterval = true;
                }

                @Override
                public void onStopTrackingTouch(
                        SeekBar bar) {

                    draggingInterval = false;

                    if (!loading) {
                        enqueue("SET:INTERVAL:" +
                            secondsFromProgress(
                                bar.getProgress()));
                    }
                }
            });
    }

    private void button(
            LinearLayout parent,
            String title,
            Runnable task) {

        Button button = new Button(this);
        button.setText(title);
        parent.addView(button);
        button.setOnClickListener(view -> task.run());
    }

    private void enqueue(String command) {
        try {
            Bundle response =
                getContentResolver().call(
                    BridgeProvider.URI,
                    "queue",
                    command,
                    null);

            if (response == null ||
                !response.getBoolean("ok", false)) {

                output.setText(
                    "The module request could not be queued.");
                return;
            }

            output.setText(
                "Queued: " + command +
                "\nWaiting for the module to apply it...");

        } catch (Exception e) {
            output.setText(
                "Bridge error: " + e.getMessage());
        }
    }

    private void refresh() {
        if (output == null) return;

        try {
            Bundle state =
                getContentResolver().call(
                    BridgeProvider.URI,
                    "read",
                    null,
                    null);

            if (state == null) {
                throw new IllegalStateException(
                    "No module bridge response");
            }

            boolean ready =
                state.getBoolean("ready", false);

            subtitle.setText(ready
                ? "Connected to root module (app has no root permission)"
                : "Waiting for the root module service...");

            roaming.setEnabled(ready);
            reconnect.setEnabled(ready);
            threshold.setEnabled(ready);
            interval.setEnabled(ready);

            if (ready) {
                loading = true;

                try {
                    roaming.setChecked(
                        state.getInt("ENABLED", 0) == 1);

                    reconnect.setChecked(
                        state.getInt("AUTO_RECONNECT", 0) == 1);

                    if (!draggingThreshold) {
                        int value = Math.max(
                            1,
                            Math.min(
                                100,
                                state.getInt("THRESHOLD", 60)));

                        threshold.setProgress(value - 1);
                    }

                    if (!draggingInterval) {
                        interval.setProgress(
                            progressFromSeconds(
                                state.getInt("INTERVAL", 30)));
                    }
                } finally {
                    loading = false;
                }
            }

            int logRevision =
                state.getInt("log_revision", 0);

            if (seenLogRevision < 0) {
                seenLogRevision = logRevision;

            } else if (logRevision != seenLogRevision) {
                seenLogRevision = logRevision;

                output.setText(
                    state.getString("log", "(No output)"));
            }

        } catch (Exception e) {
            loading = false;

            subtitle.setText("Module bridge unavailable");

            roaming.setEnabled(false);
            reconnect.setEnabled(false);
            threshold.setEnabled(false);
            interval.setEnabled(false);

            output.setText(
                "Bridge error: " + e.getMessage());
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
