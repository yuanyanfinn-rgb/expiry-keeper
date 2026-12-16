package com.workbuddy.expiry_keeper;

import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.hardware.Camera;
import android.os.Bundle;
import android.os.SystemClock;
import android.os.Handler;
import android.os.HandlerThread;
import android.util.Log;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;

import com.google.zxing.BarcodeFormat;
import com.google.zxing.BinaryBitmap;
import com.google.zxing.DecodeHintType;
import com.google.zxing.PlanarYUVLuminanceSource;
import com.google.zxing.Result;
import com.google.zxing.common.GlobalHistogramBinarizer;
import com.google.zxing.common.HybridBinarizer;
import com.google.zxing.qrcode.QRCodeReader;

import org.json.JSONArray;
import org.json.JSONObject;

import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Date;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * 连续扫码页：扫到即入账，实时显示是否过期，相机不停。
 * Camera 取 NV21 帧 → zxing 纯 Java 解码（不依赖 Google Play 服务）。
 * 点「完成」把所有条目一次性回传给 Flutter。
 */
public class ScanActivity extends Activity implements SurfaceHolder.Callback, Camera.PreviewCallback {

    private static final String TAG = "ExpiryScan";
    private static final int MIN_WANTED = 1280;
    private static final int MAX_WANTED = 1920;
    private static final long DUP_MS = 3000;

    private static final int C_EXPIRED = 0xFFCF3726;
    private static final int C_URGENT = 0xFFD97706;
    private static final int C_SOON = 0xFF2563C9;
    private static final int C_OK = 0xFF1F8A4C;

    private SurfaceView surface;
    private Camera camera;
    private HandlerThread worker;
    private Handler workerHandler;
    private Handler uiHandler;
    private volatile boolean decoding = false;
    private volatile boolean released = false;
    private int frameCount = 0;
    private int frameIndex = 0;
    /** 上一次自动对焦时间：连续 miss 超过 ~1.6s 自动重新对焦一次（小码容易失焦） */
    private long lastAutoFocusAt = 0;
    private byte[][] previewBuffers;
    private int previewWidth = 0, previewHeight = 0;

    /**
     * 裁切档位（按短边比例的中心正方形窗口）。
     * 取景框 = 屏幕宽 66%（约 713px @1080 屏），居中；屏宽 ↔ 帧短边 1:1（预览 1080 短边）。
     * 上限 0.62（≈670px < 713px）→ 整个裁切窗都在框内，框外的二维码不会进来。
     * 往下覆盖到 0.10（≈108px）→ 小码（成像 100~200px）也能被放大识别。
     */
    private static final double[] CROP_RATIOS = {0.62, 0.42, 0.30, 0.21, 0.15, 0.10};

    /** 整帧快速扫描全部 miss 后，兜底重试（TRY_HARDER + GlobalHistogram）的档位：小码主战场 */
    private static final double[] HARD_RATIOS = {0.21, 0.30};

    /** 单帧快速扫描时间预算（ms）：宁可丢余下档位让下一帧轮转起点，也不拖慢预览 */
    private static final long FRAME_BUDGET_MS = 26;

    /** 小于该边长就放大到 UPSCALE_TO（zxing 需要二维码 ≥约 100px；实测码要占窗口 ≥50% 才稳） */
    private static final int UPSCALE_MIN = 640;
    private static final int UPSCALE_TO = 700;

    /** 复用的放大缓冲 + x 映射表（只在 worker 线程访问） */
    private byte[] upscaleBuf = new byte[0];
    private int[] xLut = new int[0];

    private static final Map<DecodeHintType, Object> HINTS_FAST;
    private static final Map<DecodeHintType, Object> HINTS_HARD;
    static {
        Map<DecodeHintType, Object> f = new EnumMap<DecodeHintType, Object>(DecodeHintType.class);
        f.put(DecodeHintType.POSSIBLE_FORMATS, java.util.Collections.singletonList(BarcodeFormat.QR_CODE));
        HINTS_FAST = java.util.Collections.unmodifiableMap(f);

        Map<DecodeHintType, Object> h = new EnumMap<DecodeHintType, Object>(DecodeHintType.class);
        h.put(DecodeHintType.POSSIBLE_FORMATS, java.util.Collections.singletonList(BarcodeFormat.QR_CODE));
        h.put(DecodeHintType.TRY_HARDER, Boolean.TRUE);
        HINTS_HARD = java.util.Collections.unmodifiableMap(h);
    }

    private TextView counterView;
    private View cardBox;
    private TextView cardTitle;
    private TextView cardTime;
    private TextView cardState;
    private LinearLayout recentBox;

    /** 物料码（二维码第 1 段）→ 物料名。模板号(第 5 段)不参与认物。 */
    private final Map<String, String> matByCode = new HashMap<>();
    private int warn1 = 24;
    private int warn2 = 72;
    private String operatorName = "";
    private String locationName = "";

    private final List<JSONObject> items = new ArrayList<>();
    private final List<String> recentLines = new ArrayList<>();
    private String lastRaw = "";
    private long lastRawAt = 0;
    private int dupCount = 0;

    private static final Pattern CODE_RE = Pattern.compile(
            "^\\s*(\\d{6,26})\\s*\\*\\s*(\\d{1,3})\\s*\\*\\s*(\\d{2,4}-\\d{1,2}-\\d{1,2}[ T]\\d{1,2}:\\d{2})\\s*\\*\\s*(\\d{1,4})\\s*\\*\\s*(\\d{1,6})\\s*$");

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        if (checkSelfPermission(android.Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            Toast.makeText(this, "缺少相机权限", Toast.LENGTH_LONG).show();
            finish();
            return;
        }

        readConfig(getIntent());
        uiHandler = new Handler(getMainLooper());

        worker = new HandlerThread("scan-decode");
        worker.start();
        workerHandler = new Handler(worker.getLooper());

        setContentView(buildUi());
        surface.getHolder().addCallback(this);
    }

    private void readConfig(Intent it) {
        if (it == null) return;
        String cfg = it.getStringExtra("CONFIG");
        if (cfg == null) return;
        try {
            JSONObject j = new JSONObject(cfg);
            warn1 = j.optInt("warn1", 24);
            warn2 = j.optInt("warn2", 72);
            operatorName = j.optString("operator", "");
            locationName = j.optString("location", "");
            JSONArray arr = j.optJSONArray("materials");
            if (arr != null) {
                for (int i = 0; i < arr.length(); i++) {
                    JSONObject m = arr.getJSONObject(i);
                    matByCode.put(m.optString("code", ""), m.optString("name", ""));
                }
            }
        } catch (Exception e) {
            Log.w(TAG, "config parse failed: " + e.getMessage());
        }
    }

    // ---------------------------------------------------------------- UI

    private int dp(int v) {
        return (int) (getResources().getDisplayMetrics().density * v);
    }

    private View buildUi() {
        FrameLayout root = new FrameLayout(this);
        root.setBackgroundColor(Color.BLACK);

        surface = new SurfaceView(this);
        surface.setOnTouchListener(new View.OnTouchListener() {
            @Override
            public boolean onTouch(View v, MotionEvent ev) {
                if (ev.getAction() == MotionEvent.ACTION_DOWN) {
                    triggerFocus(); // 小码难对焦：点一下屏幕强制对焦（中心）
                    return true;
                }
                return false;
            }
        });
        root.addView(surface, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        int box = (int) (getResources().getDisplayMetrics().widthPixels * 0.66);
        View frame = new View(this);
        GradientDrawable gd = new GradientDrawable();
        gd.setColor(Color.TRANSPARENT);
        gd.setCornerRadius(dp(16));
        gd.setStroke(dp(2), 0xCCFFFFFF);
        frame.setBackground(gd);
        FrameLayout.LayoutParams fp = new FrameLayout.LayoutParams(box, box);
        fp.gravity = Gravity.CENTER;
        root.addView(frame, fp);

        LinearLayout top = new LinearLayout(this);
        top.setOrientation(LinearLayout.HORIZONTAL);
        top.setGravity(Gravity.CENTER_VERTICAL);
        top.setBackgroundColor(0xB3000000);
        top.setPadding(dp(16), dp(14), dp(10), dp(14));

        counterView = new TextView(this);
        counterView.setText("已扫 0 件");
        counterView.setTextColor(Color.WHITE);
        counterView.setTextSize(15);
        counterView.setTypeface(Typeface.DEFAULT_BOLD);
        top.addView(counterView, new LinearLayout.LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        TextView done = new TextView(this);
        done.setText("完 成");
        done.setTextColor(0xFF8AB4F8);
        done.setTextSize(15);
        done.setPadding(dp(14), dp(8), dp(14), dp(8));
        done.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                finishWithResult();
            }
        });
        top.addView(done);

        FrameLayout.LayoutParams tlp = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        tlp.gravity = Gravity.TOP;
        root.addView(top, tlp);

        cardBox = buildCard();
        cardBox.setVisibility(View.GONE);
        FrameLayout.LayoutParams cbp = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        cbp.gravity = Gravity.CENTER_HORIZONTAL | Gravity.TOP;
        cbp.topMargin = (getResources().getDisplayMetrics().heightPixels / 2) + (box / 2) - dp(40);
        cbp.leftMargin = dp(18);
        cbp.rightMargin = dp(18);
        root.addView(cardBox, cbp);

        LinearLayout bottom = new LinearLayout(this);
        bottom.setOrientation(LinearLayout.VERTICAL);
        bottom.setBackgroundColor(0x99000000);
        bottom.setPadding(dp(16), dp(10), dp(16), dp(20));

        TextView hint = new TextView(this);
        hint.setText("对准标签可连续扫；扫到自动记录并提示是否过期\n小码/远处识别慢：点一下屏幕对焦，或把码放进框内");
        hint.setTextColor(0xCCFFFFFF);
        hint.setTextSize(11.5f);
        bottom.addView(hint);

        recentBox = new LinearLayout(this);
        recentBox.setOrientation(LinearLayout.VERTICAL);
        recentBox.setPadding(0, dp(8), 0, 0);
        bottom.addView(recentBox);

        FrameLayout.LayoutParams blp = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        blp.gravity = Gravity.BOTTOM;
        root.addView(bottom, blp);

        return root;
    }

    private View buildCard() {
        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(16), dp(12), dp(16), dp(13));
        card.setElevation(dp(8));

        cardTitle = new TextView(this);
        cardTitle.setTextSize(17);
        cardTitle.setTypeface(Typeface.DEFAULT_BOLD);
        cardTitle.setTextColor(0xFF14181F);
        card.addView(cardTitle);

        cardTime = new TextView(this);
        cardTime.setTextSize(12.5f);
        cardTime.setTextColor(0xFF6B7280);
        cardTime.setPadding(0, dp(3), 0, 0);
        card.addView(cardTime);

        cardState = new TextView(this);
        cardState.setTextSize(13);
        cardState.setTypeface(Typeface.DEFAULT_BOLD);
        cardState.setPadding(0, dp(4), 0, 0);
        card.addView(cardState);

        return card;
    }

    private void showCard(String name, String timeText, String stateText, int color) {
        cardTitle.setText(name);
        cardTime.setText(timeText);
        cardState.setText(stateText);
        cardState.setTextColor(color);
        GradientDrawable gd = new GradientDrawable();
        gd.setColor(0xF2FFFFFF);
        gd.setCornerRadius(dp(16));
        gd.setStroke(dp(3), color);
        cardBox.setBackground(gd);
        cardBox.setVisibility(View.VISIBLE);
        cardBox.setAlpha(1f);
        uiHandler.removeCallbacks(hideCard);
        uiHandler.postDelayed(hideCard, 2800);
    }

    private final Runnable hideCard = new Runnable() {
        @Override
        public void run() {
            if (cardBox == null) return;
            cardBox.animate().alpha(0f).setDuration(200).withEndAction(new Runnable() {
                @Override
                public void run() {
                    cardBox.setVisibility(View.GONE);
                }
            }).start();
        }
    };

    private void bumpCounter() {
        counterView.setText("已扫 " + items.size() + " 件" + (dupCount > 0 ? "（重复 " + dupCount + "）" : ""));
    }

    private void appendRecent(String line, int color) {
        recentLines.add(line);
        while (recentLines.size() > 3) recentLines.remove(0);
        recentBox.removeAllViews();
        for (int i = recentLines.size() - 1; i >= 0; i--) {
            TextView tv = new TextView(this);
            tv.setText(recentLines.get(i));
            tv.setTextColor(i == recentLines.size() - 1 ? color : 0x99FFFFFF);
            tv.setTextSize(i == recentLines.size() - 1 ? 12.5f : 11.5f);
            tv.setPadding(0, dp(2), 0, dp(2));
            recentBox.addView(tv);
        }
    }

    private void finishWithResult() {
        released = true;
        releaseCamera();
        try {
            JSONObject out = new JSONObject();
            out.put("items", new JSONArray(items));
            Intent i = new Intent();
            i.putExtra("SCAN_RESULT", out.toString());
            setResult(RESULT_OK, i);
        } catch (Exception e) {
            setResult(RESULT_CANCELED);
        }
        finish();
    }

    // ---------------------------------------------------------------- Camera

    @Override
    public void surfaceCreated(SurfaceHolder holder) {
        startCamera(holder);
    }

    private void startCamera(SurfaceHolder holder) {
        try {
            camera = Camera.open();
        } catch (Exception e) {
            Toast.makeText(this, "打不开相机：" + e.getMessage(), Toast.LENGTH_LONG).show();
            finish();
            return;
        }
        try {
            Camera.Parameters p = camera.getParameters();
            List<Camera.Size> sizes = p.getSupportedPreviewSizes();
            Camera.Size best = null;
            for (Camera.Size s : sizes) {
                int longSide = Math.max(s.width, s.height);
                int shortSide = Math.min(s.width, s.height);
                if (shortSide * 16 == longSide * 9 && longSide >= MIN_WANTED && longSide <= MAX_WANTED) {
                    if (best == null || longSide > Math.max(best.width, best.height)) best = s;
                }
            }
            if (best == null) {
                for (Camera.Size s : sizes) {
                    int longSide = Math.max(s.width, s.height);
                    if (best == null || Math.abs(longSide - 1440) < Math.abs(Math.max(best.width, best.height) - 1440)) {
                        best = s;
                    }
                }
            }
            if (best != null) p.setPreviewSize(best.width, best.height);

            try {
                List<int[]> ranges = p.getSupportedPreviewFpsRange();
                int[] pick = null;
                for (int[] r : ranges) {
                    if (r == null || r.length < 2) continue;
                    if (pick == null || r[0] > pick[0] || (r[0] == pick[0] && r[1] > pick[1])) pick = r;
                }
                if (pick != null) p.setPreviewFpsRange(pick[0], pick[1]);
            } catch (Exception ignored) { }

            List<String> focusModes = p.getSupportedFocusModes();
            if (focusModes != null && focusModes.contains(Camera.Parameters.FOCUS_MODE_CONTINUOUS_PICTURE)) {
                p.setFocusMode(Camera.Parameters.FOCUS_MODE_CONTINUOUS_PICTURE);
            } else if (focusModes != null && focusModes.contains(Camera.Parameters.FOCUS_MODE_AUTO)) {
                p.setFocusMode(Camera.Parameters.FOCUS_MODE_AUTO);
            }

            camera.setParameters(p);
            camera.setDisplayOrientation(90);
            camera.setPreviewDisplay(holder);

            Camera.Size ps = p.getPreviewSize();
            previewWidth = ps.width;
            previewHeight = ps.height;
            int bufSize = previewWidth * previewHeight * 3 / 2;
            previewBuffers = new byte[][]{new byte[bufSize], new byte[bufSize]};
            camera.setPreviewCallbackWithBuffer(this);
            camera.addCallbackBuffer(previewBuffers[0]);
            camera.addCallbackBuffer(previewBuffers[1]);
            camera.startPreview();
        } catch (Exception e) {
            Log.e(TAG, "startCamera failed", e);
            Toast.makeText(this, "相机初始化失败：" + e.getMessage(), Toast.LENGTH_LONG).show();
            finish();
        }
    }

    @Override
    public void surfaceChanged(SurfaceHolder holder, int format, int width, int height) {
        if (camera != null && !released) {
            try {
                camera.stopPreview();
                camera.setPreviewDisplay(holder);
                if (previewBuffers != null && previewWidth > 0) {
                    // 用新数组：避免同一个 byte[] 被重复放回相机队列（会被两次覆盖写）
                    int n = previewWidth * previewHeight * 3 / 2;
                    previewBuffers = new byte[][]{new byte[n], new byte[n]};
                    camera.addCallbackBuffer(previewBuffers[0]);
                    camera.addCallbackBuffer(previewBuffers[1]);
                }
                camera.startPreview();
            } catch (Exception ignored) { }
        }
    }

    @Override
    public void surfaceDestroyed(SurfaceHolder holder) {
        releaseCamera();
    }

    private void releaseCamera() {
        if (camera != null) {
            try {
                camera.setPreviewCallback(null);
                camera.stopPreview();
                camera.release();
            } catch (Exception ignored) { }
            camera = null;
        }
    }

    @Override
    public void onPreviewFrame(byte[] data, Camera cam) {
        if (data == null || cam == null) return;
        if (decoding || released) {
            try { cam.addCallbackBuffer(data); } catch (Exception ignored) { }
            return;
        }
        decoding = true;
        workerHandler.post(new DecodingJob(data, cam));
    }

    // ---------------------------------------------------------------- Decode

    private class DecodingJob implements Runnable {
        private final byte[] data;
        private final int width;
        private final int height;
        private final Camera cam;

        DecodingJob(byte[] data, Camera camera) {
            this.data = data;
            this.cam = camera;
            this.width = previewWidth;
            this.height = previewHeight;
        }

        @Override
        public void run() {
            String text = null;
            try {
                text = decode(data, width, height);
            } catch (Throwable t) {
                Log.e(TAG, "decode error", t);
            }
            if (text != null && !released) {
                handleHit(text);
            } else if (!released) {
                // 长时间没识别到 → 自动重新对焦一次（小码/近距离常因失焦而慢）
                long now = SystemClock.uptimeMillis();
                if (now - lastAutoFocusAt > 1600) {
                    lastAutoFocusAt = now;
                    uiHandler.post(new Runnable() {
                        @Override
                        public void run() {
                            triggerFocus();
                        }
                    });
                }
            }
            decoding = false;
            final byte[] bufToRecycle = data;
            final Camera c = cam;
            uiHandler.post(new Runnable() {
                @Override
                public void run() {
                    try {
                        if (c != null) c.addCallbackBuffer(bufToRecycle);
                    } catch (Exception ignored) { }
                }
            });
            if (!released && ++frameCount == 60 && items.isEmpty()) {
                uiHandler.post(new Runnable() {
                    @Override
                    public void run() {
                        appendRecent("还没识别到：让码填进中间框；小码可点屏幕对焦", C_URGENT);
                    }
                });
            }
        }
    }

    private void handleHit(final String raw) {
        long now = System.currentTimeMillis();
        if (raw.equals(lastRaw) && now - lastRawAt < DUP_MS) return;
        lastRaw = raw;
        lastRawAt = now;

        final String[] parsed = parseCode(raw);
        if (parsed == null) {
            uiHandler.post(new Runnable() {
                @Override
                public void run() {
                    showCard("不是效期标签", "没有识别出标准结构", "已忽略，请扫物料标签的二维码", C_URGENT);
                    appendRecent("✗ 非效期标签，已忽略", C_URGENT);
                }
            });
            return;
        }

        final String codeId = parsed[0];
        final long exp = Long.parseLong(parsed[1]);
        final int qty = Integer.parseInt(parsed[2]);
        final String tpl = parsed[3];
        final String name = (matByCode.containsKey(codeId) && !matByCode.get(codeId).isEmpty())
                ? matByCode.get(codeId) : ("未建档物料 " + codeId);
        final long rest = exp - now;
        int color;
        String state;
        if (rest <= 0) {
            color = C_EXPIRED;
            state = "已过期 " + humanize(-rest);
        } else if (rest <= warn1 * 3600000L) {
            color = C_URGENT;
            state = "24 小时内到期 · 剩 " + humanize(rest);
        } else if (rest <= warn2 * 3600000L) {
            color = C_SOON;
            state = "3 天内到期 · 剩 " + humanize(rest);
        } else {
            color = C_OK;
            state = "正常 · 剩 " + humanize(rest);
        }

        boolean dup = false;
        for (JSONObject o : items) {
            if (raw.equals(o.optString("raw", ""))) {
                dup = true;
                break;
            }
        }
        if (dup) {
            dupCount++;
            uiHandler.post(new Runnable() {
                @Override
                public void run() {
                    bumpCounter();
                    showCard(name, "效期 " + fmtTime(exp), "这个标签本次已扫过，重复不计", C_URGENT);
                }
            });
            return;
        }

        try {
            JSONObject o = new JSONObject();
            o.put("raw", raw);
            o.put("code", codeId);
            o.put("tpl", tpl);
            o.put("exp", exp);
            o.put("qty", qty);
            o.put("name", name);
            items.add(o);
        } catch (Exception ignored) { }

        final int c = color;
        final String st = state;
        final String nm = name;
        uiHandler.post(new Runnable() {
            @Override
            public void run() {
                bumpCounter();
                showCard(nm, "效期 " + fmtTime(exp), st, c);
                appendRecent("✓ " + nm + " · " + st, c);
                try {
                    android.media.ToneGenerator tg = new android.media.ToneGenerator(
                            android.media.AudioManager.STREAM_MUSIC, 70);
                    tg.startTone(c == C_EXPIRED
                            ? android.media.ToneGenerator.TONE_CDMA_ALERT_CALL_GUARD
                            : android.media.ToneGenerator.TONE_PROP_BEEP, 100);
                } catch (Exception ignored) { }
            }
        });
    }

    private String humanize(long ms) {
        long day = 86400000L, hour = 3600000L, min = 60000L;
        long d = ms / day, h = (ms % day) / hour, m = (ms % hour) / min;
        if (d > 0) return d + " 天" + (h > 0 ? " " + h + " 小时" : "");
        if (h > 0) return h + " 小时" + (m > 0 ? " " + m + " 分" : "");
        return Math.max(1, m) + " 分钟";
    }

    private String fmtTime(long ts) {
        try {
            return new SimpleDateFormat("M月d日 HH:mm", Locale.CHINA).format(new Date(ts));
        } catch (Exception e) {
            return "--";
        }
    }

    /** 返回 {物料码(第1段), 效期毫秒, 份数, 模板号(第5段)}；不是效期标签返回 null */
    private String[] parseCode(String raw) {
        Matcher m = CODE_RE.matcher(raw);
        if (!m.find()) return null;
        Long exp = parseStamp(m.group(3).trim());
        if (exp == null) return null;
        return new String[]{m.group(1), String.valueOf(exp), m.group(4), m.group(5)};
    }

    private Long parseStamp(String s) {
        String v = s.replace('T', ' ').trim();
        String pattern = v.matches("^\\d{2}-.*") ? "yy-M-d H:m" : "yyyy-M-d H:m";
        SimpleDateFormat f = new SimpleDateFormat(pattern, Locale.US);
        f.setLenient(false);
        try {
            Date d = f.parse(v);
            return d == null ? null : d.getTime();
        } catch (Exception e) {
            return null;
        }
    }

    /**
     * 每帧扫多个尺度（不再一帧一档轮转），命中立即返回：
     *  1) 快速扫描：按 CROP_RATIOS 从 frameIndex 轮转起点依次解，全部在框内；
     *     受 FRAME_BUDGET_MS 预算限制，超时中断，下一帧起点顺延 → 所有档位都能被均匀尝试、不饿死小码档。
     *  2) 兜底重试：快扫全 miss 且预算尚可时，对 HARD_RATIOS（小码主战场）跑 TRY_HARDER + GlobalHistogram。
     * 不旋转：zxing 对方向鲁棒（基准实测 0/90/180/270 全中），直接喂原始横向帧。
     */
    private String decode(byte[] data, int width, int height) {
        final long t0 = SystemClock.uptimeMillis();
        final int w = width, h = height;
        final int n = CROP_RATIOS.length;
        final int start = (frameIndex++) % n;

        for (int k = 0; k < n; k++) {
            if (SystemClock.uptimeMillis() - t0 >= FRAME_BUDGET_MS) break;
            String r = decodeScale(data, w, h, CROP_RATIOS[(start + k) % n], HINTS_FAST, false);
            if (r != null) return r;
        }

        for (double ratio : HARD_RATIOS) {
            if (SystemClock.uptimeMillis() - t0 >= FRAME_BUDGET_MS + 14) break;
            String r = decodeScale(data, w, h, ratio, HINTS_HARD, true);
            if (r != null) return r;
        }
        return null;
    }

    /** 解一个中心正方形尺度：小窗口放大（插值到 UPSCALE_TO），大窗口直接裁原帧 */
    private String decodeScale(byte[] data, int w, int h, double ratio,
                               Map<DecodeHintType, Object> hints, boolean alsoGlobal) {
        int side = (int) (Math.min(w, h) * ratio);
        if (side < 32) return null;
        int left = (w - side) / 2;
        int top = (h - side) / 2;

        try {
            PlanarYUVLuminanceSource src;
            if (side < UPSCALE_MIN) {
                int out = UPSCALE_TO;
                byte[] buf = upscale(data, w, h, left, top, side, side, out, out);
                src = new PlanarYUVLuminanceSource(buf, out, out, 0, 0, out, out, false);
            } else {
                src = new PlanarYUVLuminanceSource(data, w, h, left, top, side, side, false);
            }
            return decodeWith(src, hints, alsoGlobal);
        } catch (Throwable t) {
            Log.w(TAG, "decodeScale failed: " + t.getMessage());
            return null;
        }
    }

    private String decodeWith(PlanarYUVLuminanceSource src, Map<DecodeHintType, Object> hints, boolean alsoGlobal) {
        try {
            Result r = new QRCodeReader().decode(new BinaryBitmap(new HybridBinarizer(src)), hints);
            if (r != null && r.getText() != null) return r.getText();
        } catch (Throwable ignored) { }
        if (alsoGlobal) {
            try {
                Result r = new QRCodeReader().decode(new BinaryBitmap(new GlobalHistogramBinarizer(src)), hints);
                if (r != null && r.getText() != null) return r.getText();
            } catch (Throwable ignored) { }
        }
        return null;
    }

    /**
     * 最近邻放大：复用 byte[] 缓冲与 x 映射表（避免每帧每档分配 ~490KB 和逐像素除法）。
     * 只填前 outW*outH 字节；调用方同步用完即弃，安全。
     */
    private byte[] upscale(byte[] src, int srcW, int srcH, int left, int top,
                           int cw, int ch, int outW, int outH) {
        int need = outW * outH;
        if (upscaleBuf.length < need) upscaleBuf = new byte[need];
        if (xLut.length != outW) xLut = new int[outW];
        for (int x = 0; x < outW; x++) {
            int sx = left + (int) ((long) x * cw / outW);
            if (sx >= srcW) sx = srcW - 1;
            xLut[x] = sx;
        }
        final byte[] out = upscaleBuf;
        final int[] xm = xLut;
        for (int y = 0; y < outH; y++) {
            int sy = top + (int) ((long) y * ch / outH);
            if (sy >= srcH) sy = srcH - 1;
            int rowBase = sy * srcW;
            int outBase = y * outW;
            for (int x = 0; x < outW; x++) {
                out[outBase + x] = src[rowBase + xm[x]];
            }
        }
        return out;
    }

    /** 点屏幕触发一次中心对焦（连续对焦模式下临时切单次 AUTO，完成后恢复） */
    private void triggerFocus() {
        final Camera c = camera;
        if (c == null) return;
        try {
            Camera.Parameters p = c.getParameters();
            String mode = p.getFocusMode();
            if (Camera.Parameters.FOCUS_MODE_AUTO.equals(mode)) {
                c.autoFocus(null);
                return;
            }
            List<String> modes = p.getSupportedFocusModes();
            if (modes == null || !modes.contains(Camera.Parameters.FOCUS_MODE_AUTO)) return;
            p.setFocusMode(Camera.Parameters.FOCUS_MODE_AUTO);
            c.setParameters(p);
            c.autoFocus(new Camera.AutoFocusCallback() {
                @Override
                public void onAutoFocus(boolean success, Camera cam) {
                    try {
                        Camera.Parameters p2 = cam.getParameters();
                        List<String> ms = p2.getSupportedFocusModes();
                        if (ms != null && ms.contains(Camera.Parameters.FOCUS_MODE_CONTINUOUS_PICTURE)) {
                            p2.setFocusMode(Camera.Parameters.FOCUS_MODE_CONTINUOUS_PICTURE);
                        } else if (ms != null && ms.contains(Camera.Parameters.FOCUS_MODE_CONTINUOUS_VIDEO)) {
                            p2.setFocusMode(Camera.Parameters.FOCUS_MODE_CONTINUOUS_VIDEO);
                        }
                        cam.setParameters(p2);
                    } catch (Exception ignored) { }
                }
            });
        } catch (Exception ignored) { }
    }

    @Override
    protected void onPause() {
        super.onPause();
        releaseCamera();
    }

    @Override
    protected void onDestroy() {
        super.onDestroy();
        released = true;
        releaseCamera();
        if (worker != null) worker.quitSafely();
    }

    @Override
    public void onBackPressed() {
        finishWithResult();
    }
}
