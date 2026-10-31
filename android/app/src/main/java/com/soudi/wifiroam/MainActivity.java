package com.soudi.wifiroam;

import android.app.Activity;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.graphics.Typeface;
import android.view.View;
import android.widget.*;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.concurrent.Executors;

public class MainActivity extends Activity {
    private static final String CONF = "/data/adb/wifi_smart_roam.conf";
    private static final String ENGINE = "/data/adb/modules/wifi_smart_roam/roam.sh";
    private static final String LOG = "/data/adb/wifi_smart_roam.log";
    private final Handler ui = new Handler(Looper.getMainLooper());
    private final java.util.concurrent.ExecutorService worker = Executors.newSingleThreadExecutor();
    private Switch roaming, reconnect;
    private SeekBar threshold;
    private TextView thresholdLabel, output;
    private boolean loading = false;

    @Override public void onCreate(Bundle b) {
        super.onCreate(b);
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL); root.setPadding(32,32,32,32);
        ScrollView scroll = new ScrollView(this); scroll.addView(root); setContentView(scroll);
        TextView title = new TextView(this); title.setText("Smart Wi-Fi Roaming Companion"); title.setTextSize(24); title.setTypeface(null, Typeface.BOLD); root.addView(title);
        TextView subtitle = new TextView(this); subtitle.setText("Controls the installed wifi_smart_roam module"); root.addView(subtitle);
        roaming = new Switch(this); roaming.setText("Automatic roaming"); root.addView(roaming);
        reconnect = new Switch(this); reconnect.setText("Auto reconnect"); root.addView(reconnect);
        thresholdLabel = new TextView(this); thresholdLabel.setText("Minimum candidate signal: 60%"); thresholdLabel.setTextSize(17); root.addView(thresholdLabel);
        threshold = new SeekBar(this); threshold.setMax(99); threshold.setProgress(59); root.addView(threshold);
        TextView hint = new TextView(this); hint.setText("1–100% • Scans every 30 seconds • 60-second cooldown (module defaults)"); root.addView(hint);
        Button refresh = button(root,"Reload settings", () -> load());
        button(root,"Run one check now", () -> perform("/system/bin/sh " + ENGINE + " once", "Manual check"));
        button(root,"Show recent log", () -> perform("tail -n 80 " + LOG + " 2>/dev/null", "Recent log"));
        output = new TextView(this); output.setTextIsSelectable(true); output.setText("Loading..."); root.addView(output);
        roaming.setOnCheckedChangeListener((v,checked) -> { if (!loading) set("ENABLED", checked ? "1":"0"); });
        reconnect.setOnCheckedChangeListener((v,checked) -> { if (!loading) set("AUTO_RECONNECT", checked ? "1":"0"); });
        threshold.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            public void onProgressChanged(SeekBar bar,int value,boolean fromUser) { thresholdLabel.setText("Minimum candidate signal: " + (value+1) + "%"); }
            public void onStartTrackingTouch(SeekBar bar) {}
            public void onStopTrackingTouch(SeekBar bar) { if (!loading) set("THRESHOLD",Integer.toString(bar.getProgress()+1)); }
        });
        load();
    }
    private Button button(LinearLayout parent,String text,Runnable r) {
        Button b = new Button(this); b.setText(text); parent.addView(b); b.setOnClickListener(v->r.run()); return b;
    }
    private String root(String command) throws Exception {
        Process p = new ProcessBuilder("su").redirectErrorStream(true).start();
        try (OutputStream out=p.getOutputStream()) {
            out.write((command+"\nexit\n").getBytes(StandardCharsets.UTF_8)); out.flush();
        }
        ByteArrayOutputStream buf = new ByteArrayOutputStream();
        try (InputStream in=p.getInputStream()) { byte[] bytes=new byte[4096]; int n; while ((n=in.read(bytes))!=-1) { if (buf.size()<65536) buf.write(bytes,0,Math.min(n,65536-buf.size())); } }
        int code=p.waitFor();
        String result=buf.toString("UTF-8");
        if (code!=0) throw new IOException("Root command failed ("+code+"): "+result);
        return result;
    }
    private void run(String command, java.util.function.Consumer<String> success) {
        worker.execute(()->{ try { String result=root(command); ui.post(()->success.accept(result)); }
            catch(Exception ex){ ui.post(()->output.setText("Error: "+ex.getMessage())); } });
    }
    private void load() {
        run("test -f " + CONF + " && cat " + CONF, s -> {
            Properties props=new Properties();
            try { props.load(new StringReader(s)); } catch(Exception e) { output.setText("Invalid config: "+e); return; }
            loading=true;
            roaming.setChecked("1".equals(props.getProperty("ENABLED","0")));
            reconnect.setChecked("1".equals(props.getProperty("AUTO_RECONNECT","0")));
            try { threshold.setProgress(Math.max(0,Math.min(99,Integer.parseInt(props.getProperty("THRESHOLD","60"))-1))); } catch(NumberFormatException ignored) {}
            loading=false;
            output.setText("Settings loaded. Root access granted.");
        });
    }
    private void set(String key,String value) {
        if (!Arrays.asList("ENABLED","AUTO_RECONNECT","THRESHOLD").contains(key)) return;
        if (!value.matches("[0-9]{1,3}")) return;
        // Config is root-owned. Write through a temporary file, preserving unrelated keys.
        String cmd="test -f " + CONF + " && sed 's/^"+key+"=.*/"+key+"="+value+"/' " + CONF + " > " + CONF + ".tmp.app && chmod 600 " + CONF + ".tmp.app && mv -f " + CONF + ".tmp.app " + CONF;
        run(cmd, s -> output.setText(key+" saved as "+value));
    }
    private void perform(String cmd,String label) { run(cmd, s -> output.setText(label+"\n\n"+(s.isEmpty()?"(No output)":s))); }
    @Override protected void onDestroy() { worker.shutdownNow(); super.onDestroy(); }
}
