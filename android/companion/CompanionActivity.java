package local.adm.companion;

import android.app.Activity;
import android.content.Intent;
import android.content.IntentFilter;
import android.graphics.Color;
import android.os.BatteryManager;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.os.Handler;
import android.os.Looper;
import android.os.PowerManager;
import android.os.StatFs;
import android.os.SystemClock;
import android.text.InputFilter;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.EditText;
import android.widget.GridLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.SeekBar;
import android.widget.Switch;
import android.widget.TextView;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.BufferedInputStream;
import java.io.BufferedOutputStream;
import java.io.ByteArrayOutputStream;
import java.io.EOFException;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.TimeUnit;

public final class CompanionActivity extends Activity {
    private static final String[] MODES = {"Trackpad", "Numeric Keypad", "Macro Pad",
        "Drawing Tablet", "Stream Control", "Device Telemetry", "Virtual Gamepad"};
    private static final int GREEN = 0xff58e2a9;
    private final Handler main = new Handler(Looper.getMainLooper());
    private Link link;
    private int port;
    private String pc = "";
    private String mode = "";
    private JSONArray macros = new JSONArray();
    private boolean gamepadAvailable;
    private LinearLayout body;
    private TextView status;
    private long lastTap;
    private float sensitivity = 1.0f;
    private boolean natural = false;
    private boolean accelerated = false;
    private static final int TELEMETRY_MS = 3000;
    private final Runnable sample = new Runnable() {
        @Override public void run() {
            if (!"Device Telemetry".equals(mode) || link == null) return;
            JSONObject values = telemetry(battery());
            send(values);
            status.setText(line("Telemetry active") + "\n" + values.optInt("percent", 0) + "% battery");
            main.postDelayed(this, TELEMETRY_MS);
        }
    };

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        port = getIntent().getIntExtra("adm_port", 0);
        sensitivity = getPreferences(MODE_PRIVATE).getFloat("sensitivity", 1);
        natural = getPreferences(MODE_PRIVATE).getBoolean("natural", false);
        accelerated = getPreferences(MODE_PRIVATE).getBoolean("accelerated", false);
        home("Disconnected");
    }

    @Override protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        disconnect();
        port = intent.getIntExtra("adm_port", 0);
        home("Disconnected");
    }

    private int dp(float value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }

    private TextView label(String value, float size, int color) {
        TextView view = new TextView(this);
        view.setText(value);
        view.setTextSize(size);
        view.setTextColor(color);
        view.setPadding(0, dp(6), 0, dp(6));
        return view;
    }

    private void layout(String title, boolean scroll) {
        body = new LinearLayout(this);
        body.setOrientation(LinearLayout.VERTICAL);
        body.setPadding(dp(16), dp(10), dp(16), dp(10));
        body.setBackgroundColor(Color.BLACK);
        body.addView(label("ADM  /  " + title, 22, Color.WHITE));
        status = label("", 14, GREEN);
        body.addView(status);
        if (scroll) {
            ScrollView page = new ScrollView(this);
            page.setFillViewport(true);
            page.setBackgroundColor(Color.BLACK);
            page.addView(body);
            setContentView(page);
        } else setContentView(body);
    }

    private Button button(String title, Runnable action) {
        Button button = new Button(this);
        button.setText(title);
        button.setAllCaps(false);
        button.setOnClickListener(view -> action.run());
        return button;
    }

    private void add(String title, Runnable action) { body.addView(button(title, action)); }

    private String line(String text) {
        int percent = battery().optInt("percent", -1);
        return text + (pc.isEmpty() ? "" : " · " + pc) + (percent < 0 ? "" : " · " + percent + "%");
    }

    private void home(String message) {
        setRequestedOrientation(android.content.pm.ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED);
        mode = "";
        main.removeCallbacks(sample);
        getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        layout("Companion", true);
        status.setText(line(message));
        add("Fill Light", () -> {
            disconnect();
            home("Disconnected");
            startActivity(new Intent(this, FillLightActivity.class).putExtra("adm_config", true));
        });
        if (pc.isEmpty() && port >= 1024 && port <= 65535 && link == null) {
            EditText entry = new EditText(this);
            entry.setSingleLine();
            entry.setFilters(new InputFilter[]{ new InputFilter.LengthFilter(12) });
            entry.setHint("Code shown on PC");
            body.addView(entry);
            add("Connect", () -> connect(entry.getText().toString().trim().toLowerCase(java.util.Locale.ROOT)));
        } else if (link != null) add("Disconnect", () -> { disconnect(); home("Disconnected"); });
        for (String name : MODES) {
            Button control = button(name, () -> send(json("type", "mode", "mode", name)));
            control.setEnabled(!pc.isEmpty() && (!name.equals("Virtual Gamepad") || gamepadAvailable));
            body.addView(control);
        }
        add("Settings", this::settings);
        body.addView(label("Your ex-daily driver's retirement plan.", 13, 0xffaeb6bf));
    }

    private void settings() {
        layout("Settings", true);
        status.setText(line("Trackpad preferences"));
        body.addView(label("Cursor sensitivity", 15, Color.WHITE));
        SeekBar slider = new SeekBar(this);
        slider.setMax(25);
        slider.setProgress(Math.round((sensitivity - .5f) * 10));
        slider.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar v, int p, boolean user) { sensitivity = .5f + p / 10f; }
            @Override public void onStartTrackingTouch(SeekBar v) {}
            @Override public void onStopTrackingTouch(SeekBar v) { saveSettings(); }
        });
        body.addView(slider);
        Switch scroll = new Switch(this);
        scroll.setText("Natural scrolling");
        scroll.setChecked(natural);
        scroll.setOnCheckedChangeListener((v, checked) -> { natural = checked; saveSettings(); });
        body.addView(scroll);
        Switch accel = new Switch(this);
        accel.setText("Acceleration");
        accel.setChecked(accelerated);
        accel.setOnCheckedChangeListener((v, checked) -> { accelerated = checked; saveSettings(); });
        body.addView(accel);
        gamepadSlider("Gamepad stick dead zone", "gamepad_deadzone", .12f, .01f, .0f, 40);
        gamepadSlider("Gamepad stick sensitivity", "gamepad_sensitivity", 1f, .1f, .5f, 20);
        add("Return to menu", () -> home(pc.isEmpty() ? "Disconnected" : "Desktop connected"));
    }

    private void gamepadSlider(String title,String key,float defaultValue,float step,float minimum,int max) {
        body.addView(label(title,15,Color.WHITE));
        SeekBar slider=new SeekBar(this);
        slider.setMax(max);
        slider.setProgress(Math.round((getPreferences(MODE_PRIVATE).getFloat(key,defaultValue)-minimum)/step));
        slider.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar bar,int value,boolean user) {
                if(user)getPreferences(MODE_PRIVATE).edit().putFloat(key,minimum+step*value).apply();
            }
            @Override public void onStartTrackingTouch(SeekBar bar) {}
            @Override public void onStopTrackingTouch(SeekBar bar) {}
        });
        body.addView(slider);
    }

    private void saveSettings() {
        getPreferences(MODE_PRIVATE).edit().putFloat("sensitivity", sensitivity)
                .putBoolean("natural", natural).putBoolean("accelerated", accelerated).apply();
    }

    private void selectMode(String name) {
        if (name.isEmpty()) { home("Desktop connected"); return; }
        mode = name;
        main.removeCallbacks(sample);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        boolean gamepad = "Virtual Gamepad".equals(name);
        if(gamepad) setRequestedOrientation(android.content.pm.ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE);
        boolean surface = "Trackpad".equals(name) || "Drawing Tablet".equals(name) || gamepad;
        layout(name, !surface);
        status.setText(line("Active · " + name));
        LinearLayout toolbar = new LinearLayout(this);
        toolbar.addView(button("Return to menu", () -> send(json("type", "mode", "mode", ""))));
        toolbar.addView(button("Disconnect", () -> { disconnect(); home("Disconnected"); }));
        body.addView(toolbar);
        if (gamepad) {
            float deadzone=getPreferences(MODE_PRIVATE).getFloat("gamepad_deadzone",.12f);
            float speed=getPreferences(MODE_PRIVATE).getFloat("gamepad_sensitivity",1f);
            body.addView(new GamepadView(this,deadzone,speed,(seq,axes,buttons,hat) ->
                send(json("type","gamepad","seq",seq,"axes",axes,"buttons",buttons,"hat",hat))),
                new LinearLayout.LayoutParams(-1,0,1));
        } else if (surface) {
            boolean drawing = "Drawing Tablet".equals(name);
            View pad = new View(this);
            pad.setBackgroundColor(0xff07090a);
            pad.setContentDescription(drawing ? "Absolute drawing pointer" : "Touch surface");
            pad.setOnTouchListener(new Surface(drawing));
            body.addView(pad, new LinearLayout.LayoutParams(-1, 0, 1));
            if (!drawing) {
                LinearLayout clicks = new LinearLayout(this);
                for (String side : new String[]{"left", "right"}) {
                    clicks.addView(button(side.equals("left") ? "Left click" : "Right click", () -> click(side)),
                            new LinearLayout.LayoutParams(0, -2, 1));
                }
                body.addView(clicks);
            }
        } else if ("Numeric Keypad".equals(name)) {
            String[] captions = {"7","8","9","÷","4","5","6","×","1","2","3","−","0",".","Enter","+","Backspace","Num Lock"};
            String[] keys = {"KP7","KP8","KP9","KPDIV","KP4","KP5","KP6","KPMULT","KP1","KP2","KP3","KPMINUS",
                "KP0","KPDECIMAL","KPENTER","KPPLUS","BACKSPACE","NUMLOCK"};
            GridLayout grid = new GridLayout(this);
            grid.setColumnCount(4);
            for (int i = 0; i < keys.length; i++) {
                final String key = keys[i];
                grid.addView(button(captions[i], () -> send(json("type", "key", "key", key))));
            }
            body.addView(grid);
        } else if ("Device Telemetry".equals(name)) {
            body.addView(label("Battery and device readings are shared only while this mode is active.", 15, Color.WHITE));
            main.post(sample);
        } else {
            if ("Stream Control".equals(name))
                body.addView(label("Sends the hotkeys configured on the PC. Check stream state in your production app.", 14, Color.WHITE));
            for (int i = 0; i < macros.length(); i++) {
                final String caption = macros.optString(i);
                if (!caption.isEmpty()) add(caption, () -> {
                    if ("Stream Control".equals(mode)) {
                        new android.app.AlertDialog.Builder(this).setTitle("Run stream shortcut?")
                                .setMessage(caption).setNegativeButton("Cancel", null)
                                .setPositiveButton("Run", (dialog, which) -> send(json("type", "macro", "label", caption))).show();
                    } else send(json("type", "macro", "label", caption));
                });
            }
        }
    }

    private void click(String side) { mouse(side, true); mouse(side, false); }
    private void mouse(String side, boolean down) { send(json("type", "button", "button", side, "down", down)); }
    private void coordinates(String kind, Number x, Number y) { send(json("type", kind, "x", x, "y", y)); }

    private final class Surface implements View.OnTouchListener {
        private final boolean drawing;
        private float x, y, distance, scrollX, scrollY;
        private boolean multi, drag;
        private long started;
        private int pointer;

        Surface(boolean drawing) { this.drawing = drawing; }

        @Override public boolean onTouch(View view, MotionEvent event) {
            int what = event.getActionMasked();
            if (what == MotionEvent.ACTION_DOWN) {
                pointer = event.getPointerId(0);
                x = event.getX(); y = event.getY();
                multi = drag = false;
                scrollX = scrollY = distance = 0;
                started = SystemClock.uptimeMillis();
                if (drawing) { position(view, x, y); mouse("left", true); drag = true; }
                return true;
            }
            if (what == MotionEvent.ACTION_POINTER_DOWN && !drawing) {
                if (drag) { mouse("left", false); drag = false; }
                multi = true;
                x = (event.getX(0) + event.getX(1)) / 2;
                y = (event.getY(0) + event.getY(1)) / 2;
                return true;
            }
            if (what == MotionEvent.ACTION_MOVE) {
                if (drawing) {
                    int index = event.findPointerIndex(pointer);
                    if (index >= 0) position(view, event.getX(index), event.getY(index));
                } else if (multi && event.getPointerCount() == 2) {
                    float nextX = (event.getX(0) + event.getX(1)) / 2;
                    float nextY = (event.getY(0) + event.getY(1)) / 2;
                    distance += Math.abs(nextX - x) + Math.abs(nextY - y);
                    scrollX += (nextX - x) / dp(24);
                    scrollY += (nextY - y) / dp(24);
                    int hs = clamp((int) scrollX, 8), vs = clamp((int) scrollY, 8);
                    if (hs != 0 || vs != 0) coordinates("scroll", natural ? hs : -hs, natural ? -vs : vs);
                    scrollX -= hs; scrollY -= vs; x = nextX; y = nextY;
                } else if (!multi) {
                    float dx = event.getX() - x, dy = event.getY() - y;
                    distance += Math.abs(dx) + Math.abs(dy);
                    if (!drag && lastTap > 0 && started - lastTap < 340 && distance > dp(9)) {
                        mouse("left", true); drag = true;
                    }
                    float scale = sensitivity * (accelerated ? Math.min(2f, 1f + (Math.abs(dx) + Math.abs(dy)) / dp(32)) : 1f);
                    int ix = clamp(Math.round(dx * scale), 250), iy = clamp(Math.round(dy * scale), 250);
                    if (ix != 0 || iy != 0) coordinates("move", ix, iy);
                    x = event.getX(); y = event.getY();
                }
                return true;
            }
            if (drawing && what == MotionEvent.ACTION_POINTER_UP && event.getPointerId(event.getActionIndex()) == pointer) {
                if (drag) mouse("left", false);
                drag = false;
            }
            if (what == MotionEvent.ACTION_UP || what == MotionEvent.ACTION_CANCEL) {
                if (drag) mouse("left", false);
                else if (!drawing && what == MotionEvent.ACTION_UP && distance < dp(12)
                        && SystemClock.uptimeMillis() - started < 340) {
                    click(multi ? "right" : "left");
                    lastTap = multi ? 0 : SystemClock.uptimeMillis();
                    view.performClick();
                }
                drag = false;
            }
            return true;
        }

        private int clamp(int value, int bound) { return Math.min(bound, Math.max(-bound, value)); }
        private void position(View view, float x, float y) {
            coordinates("absolute", Math.min(1., Math.max(0., x / Math.max(1, view.getWidth()))),
                    Math.min(1., Math.max(0., y / Math.max(1, view.getHeight()))));
        }
    }

    private JSONObject battery() {
        JSONObject value = json("type", "telemetry");
        Intent state = registerReceiver(null, new IntentFilter(Intent.ACTION_BATTERY_CHANGED));
        if (state != null) {
            int level = state.getIntExtra(BatteryManager.EXTRA_LEVEL, -1);
            int scale = state.getIntExtra(BatteryManager.EXTRA_SCALE, 0);
            if (level >= 0 && scale > 0) put(value, "percent", Math.round(level * 100f / scale));
            int missing = Integer.MIN_VALUE;
            for (String[] fields : new String[][]{{"voltage", "millivolts"},
                    {"temperature", "temperature_tenths_c"}, {"status", "status"}}) {
                int reading = state.getIntExtra(fields[0], missing);
                if (reading != missing) put(value, fields[1], reading);
            }
        }
        return value;
    }

    private JSONObject telemetry(JSONObject value) {
        BatteryManager battery = getSystemService(BatteryManager.class);
        if (battery != null) {
            String[] names = {"current_ua", "average_current_ua", "charge_uah", "energy_nwh"};
            int[] codes = {BatteryManager.BATTERY_PROPERTY_CURRENT_NOW, BatteryManager.BATTERY_PROPERTY_CURRENT_AVERAGE,
                BatteryManager.BATTERY_PROPERTY_CHARGE_COUNTER, BatteryManager.BATTERY_PROPERTY_ENERGY_COUNTER};
            for (int i = 0; i < codes.length; i++) {
                long reading = battery.getLongProperty(codes[i]);
                if (reading != Long.MIN_VALUE) put(value, names[i], reading);
            }
        }
        if (Build.VERSION.SDK_INT >= 29) {
            PowerManager power = getSystemService(PowerManager.class);
            if (power != null) put(value, "thermal_status", power.getCurrentThermalStatus());
        }
        put(value, "free_bytes", new StatFs(Environment.getDataDirectory().getAbsolutePath()).getAvailableBytes());
        return value;
    }

    private void connect(String code) {
        if (!code.matches("[a-f0-9]{12}") || link != null) { status.setText("Check the 12-character code on the PC."); return; }
        Link connection = new Link(port, code);
        link = connection;
        status.setText("Connecting to desktop…");
        new Thread(connection::read, "ADM session reader").start();
    }

    private void send(JSONObject message) {
        Link connection = link;
        if (connection != null && !connection.events.offer(message)) {
            disconnect(); home("Disconnected · input queue exceeded");
        }
    }

    private void received(Link owner, JSONObject message) {
        if (link != owner) return;
        String type = message.optString("type");
        if ("ready".equals(type) && message.optInt("version") == BuildInfo.PROTOCOL) {
            pc = message.optString("pc");
            gamepadAvailable=message.optBoolean("gamepad",false);
            JSONArray labels = message.optJSONArray("macros");
            macros = labels == null ? new JSONArray() : labels;
            home("Desktop connected");
        } else if ("mode".equals(type)) selectMode(message.optString("mode"));
        else if ("error".equals(type)) {
            disconnect();
            home(message.optString("message", "Session ended"));
        }
    }

    private void disconnect() {
        Link connection = link;
        link = null;
        pc = "";
        gamepadAvailable=false;
        mode = "";
        main.removeCallbacks(sample);
        getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        if (connection != null) connection.close();
    }

    @Override public void onBackPressed() {
        if (!mode.isEmpty()) send(json("type", "mode", "mode", ""));
        else if (link != null) { disconnect(); home("Disconnected"); }
        else super.onBackPressed();
    }

    @Override protected void onPause() {
        super.onPause();
        if (link != null) {
            disconnect();
            home("Disconnected · app left foreground");
        }
    }

    private static JSONObject json(Object... fields) {
        JSONObject value = new JSONObject();
        for (int i = 0; i < fields.length; i += 2) put(value, (String) fields[i], fields[i + 1]);
        return value;
    }

    private static void put(JSONObject value, String name, Object item) {
        try { value.put(name, item); } catch (JSONException invalid) { throw new IllegalArgumentException(invalid); }
    }

    private final class Link {
        final Socket socket = new Socket();
        final ArrayBlockingQueue<JSONObject> events = new ArrayBlockingQueue<>(96);
        final int localPort;
        final String code;

        Link(int localPort, String code) { this.localPort = localPort; this.code = code; }

        void read() {
            try {
                socket.connect(new InetSocketAddress("127.0.0.1", localPort), 2500);
                socket.setTcpNoDelay(true);
                BufferedOutputStream output = new BufferedOutputStream(socket.getOutputStream());
                write(output, json("type", "hello", "version", BuildInfo.PROTOCOL, "code", code));
                socket.setSoTimeout(4000);
                BufferedInputStream input = new BufferedInputStream(socket.getInputStream());
                JSONObject first = frame(input);
                if (!"ready".equals(first.optString("type")) || first.optInt("version") != BuildInfo.PROTOCOL) throw new IOException("Invalid greeting");
                socket.setSoTimeout(0);
                main.post(() -> received(this, first));
                new Thread(() -> pump(output), "ADM session writer").start();
                while (!socket.isClosed()) {
                    JSONObject message = frame(input);
                    main.post(() -> received(this, message));
                }
            } catch (IOException | JSONException ignored) {
                // Reconnecting requires a fresh, explicitly authorized desktop session.
            } finally {
                close();
                main.post(() -> {
                    if (link == this) { disconnect(); home("Disconnected · start another session on the PC"); }
                });
            }
        }

        void pump(BufferedOutputStream output) {
            try {
                while (!socket.isClosed()) {
                    JSONObject event = events.poll(1, TimeUnit.SECONDS);
                    write(output, event == null ? json("type", "ping") : event);
                }
            } catch (IOException ignored) {
                close();
            } catch (InterruptedException interrupted) {
                Thread.currentThread().interrupt();
                close();
            }
        }

        JSONObject frame(BufferedInputStream input) throws IOException, JSONException {
            ByteArrayOutputStream line = new ByteArrayOutputStream();
            int ch;
            while ((ch = input.read()) != '\n') {
                if (ch == -1) throw new EOFException();
                if (line.size() >= 4095) throw new IOException("Frame too large");
                line.write(ch);
            }
            return new JSONObject(new String(line.toByteArray(), StandardCharsets.UTF_8));
        }

        void write(BufferedOutputStream output, JSONObject value) throws IOException {
            output.write((value.toString() + "\n").getBytes(StandardCharsets.UTF_8));
            output.flush();
        }

        void close() {
            try { socket.close(); } catch (IOException ignored) {}
        }
    }
}
