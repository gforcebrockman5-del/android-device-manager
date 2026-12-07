package local.adm.companion;

import android.app.Activity;
import android.content.Intent;
import android.graphics.Color;
import android.os.Bundle;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.SeekBar;
import android.widget.TextView;

public final class FillLightActivity extends Activity {
    private boolean illuminated;
    private float brightness = 1f;
    private int color = Color.WHITE;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        handle(getIntent());
    }

    @Override protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        handle(intent);
    }

    private void handle(Intent intent) {
        if (intent.getBooleanExtra("adm_stop", false)) { finish(); return; }
        if (intent.getBooleanExtra("adm_config", false)) configure();
        else illuminate();
    }

    private void configure() {
        LinearLayout layout = new LinearLayout(this);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setPadding(28, 28, 28, 28);
        TextView title = new TextView(this);
        title.setText("Screen Fill Light");
        title.setTextSize(22);
        layout.addView(title);
        scale(layout, "Brightness", 100, 100, p -> brightness = Math.max(.02f, p / 100f));
        scale(layout, "Color temperature", 7, 4, p -> color = temperatures(p));
        LinearLayout colors = new LinearLayout(this);
        for (String label : new String[]{"White", "Amber", "Rose", "Blue"}) {
            Button button = new Button(this);
            button.setAllCaps(false);
            button.setText(label);
            button.setOnClickListener(v -> color = label.equals("White") ? Color.WHITE
                    : label.equals("Amber") ? 0xffffae65 : label.equals("Rose") ? 0xffff9ab1 : 0xffa5c9ff);
            colors.addView(button, new LinearLayout.LayoutParams(0, -2, 1));
        }
        layout.addView(colors);
        Button start = new Button(this);
        start.setText("Turn on fill light");
        start.setOnClickListener(v -> illuminate());
        layout.addView(start);
        android.widget.ScrollView scroll = new android.widget.ScrollView(this);
        scroll.addView(layout);
        setContentView(scroll);
    }

    private static int temperatures(int step) {
        // Perceptual warm-to-cool presets; the panel is not a calibrated reference.
        int[] palette = {0xffffad6c, 0xffffc38e, 0xffffd7ad, 0xffffebd7, 0xffffffff,
            0xffe5eeff, 0xffd3e4ff, 0xffbed8ff};
        return palette[step];
    }

    private interface Change { void accept(int value); }

    private void scale(LinearLayout layout, String name, int max, int value, Change change) {
        TextView title = new TextView(this);
        title.setText(name);
        layout.addView(title);
        SeekBar slider = new SeekBar(this);
        slider.setMax(max);
        slider.setProgress(value);
        slider.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar bar, int p, boolean user) { change.accept(p); }
            @Override public void onStartTrackingTouch(SeekBar bar) {}
            @Override public void onStopTrackingTouch(SeekBar bar) {}
        });
        layout.addView(slider);
    }

    private void illuminate() {
        illuminated = true;
        setShowWhenLocked(true);
        setTurnScreenOn(true);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        WindowManager.LayoutParams attributes = getWindow().getAttributes();
        attributes.screenBrightness = brightness;
        if (android.os.Build.VERSION.SDK_INT >= 28)
            attributes.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
        getWindow().setAttributes(attributes);
        View lamp = new View(this);
        lamp.setBackgroundColor(color);
        lamp.setContentDescription("Screen fill light. Tap to turn off.");
        lamp.setOnClickListener(v -> finish());
        setContentView(lamp);
        immersive();
    }

    @Override public void onWindowFocusChanged(boolean focused) {
        super.onWindowFocusChanged(focused);
        if (focused && illuminated) immersive();
    }

    private void immersive() {
        if (android.os.Build.VERSION.SDK_INT >= 30) {
            getWindow().setDecorFitsSystemWindows(false);
            WindowInsetsController controller = getWindow().getInsetsController();
            if (controller != null) {
                controller.hide(WindowInsets.Type.systemBars());
                controller.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
            }
        } else getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_FULLSCREEN
                | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY);
    }

    @Override protected void onStop() {
        super.onStop();
        if (illuminated) finish();
    }
}
