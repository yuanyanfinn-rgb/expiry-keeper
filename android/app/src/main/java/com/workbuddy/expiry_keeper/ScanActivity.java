package com.workbuddy.expiry_keeper;

import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Insets;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.hardware.Camera;
import android.os.Build;
import android.os.Bundle;
import android.os.SystemClock;
import android.util.Log;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;

import com.google.zxing.BarcodeFormat;
import com.google.zxing.BinaryBitmap;
import com.google.zxing.DecodeHintType;
import com.google.zxing.PlanarYUVLuminanceSource;
import com.google.zxing.Result;
import com.google.zxing.ResultPoint;
import com.google.zxing.common.GlobalHistogramBinarizer;
import com.google.zxing.common.HybridBinarizer;
import com.google.zxing.multi.qrcode.QRCodeMultiReader;
import com.google.zxing.qrcode.QRCodeReader;

import org.json.JSONArray;
import org.json.JSONObject;

import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.Collections;
import java.util.Date;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * 连续扫码页（多码同框版）：
 * - 整帧多二维码同时识别（zxing QRCodeMultiReader，一个镜头扫遍整排），扫到即入账；
 * - 每个识别到的二维码**下方实时标注信息**：彩色状态角标（已过期 X / 今日到期 / 剩 X）+ 物料名 + 到期时间；
 * - 同标签 3 秒冷却、本次重复不计数；点「完成」把所有条目一次性回传 Flutter。
 */
public class ScanActivity extends Activity implements SurfaceHolder.Callback, Camera.PreviewCallback {

    private static final String TAG = "ExpiryScan";
    private static final int MIN_WANTED = 1280;
    private static final int MAX_WANTED = 1920;
    private static final long DUP_MS = 3000;
    /** 码离开画面后标注保留时长（防抖动闪烁） */
    private static final long LABEL_TTL_MS = 1500;

    private static final int C_EXPIRED = 0xFFC0301F;
    private static final int C_URGENT = 0xFFB45309;
    private static final int C_SOON = 0xFF4338CA;
    private static final int C_OK = 0xFF187A43;
    private static final int C_GRAY = 0xFF6B7280;

    /** 黑底上的提示文字色（底色色值偏深，黑底上提亮后才够对比度） */
    private static int onDark(int c) {
        if (c == C_EXPIRED) return 0xFFFF8A7A;
        if (c == C_URGENT) return 0xFFFFB454;
        if (c == C_SOON) return 0xFFA5B4FC;
        if (c == C_OK) return 0xFF6CC98F;
        return 0xFFFFFFFF;
    }

    private SurfaceView surface;
    private Camera camera;
    private android.os.HandlerThread worker;
    private android.os.Handler workerHandler;
    private android.os.Handler uiHandler;
    private volatile boolean decoding = false;
    private volatile boolean released = false;
    private int frameCount = 0;
    /** 上一次自动对焦时间：连续 miss 超过 ~1.6s 自动重新对焦一次（小码容易失焦） */
    private long lastAutoFocusAt = 0;
    private byte[][] previewBuffers;
    private int previewWidth = 0, previewHeight = 0;

    private static final Map<DecodeHintType, Object> HINTS_MULTI;
    private static final Map<DecodeHintType, Object> HINTS_HARD;
    static {
        Map<DecodeHintType, Object> f = new EnumMap<>(DecodeHintType.class);
        f.put(DecodeHintType.POSSIBLE_FORMATS, Collections.singletonList(BarcodeFormat.QR_CODE));
        HINTS_MULTI = Collections.unmodifiableMap(f);

        Map<DecodeHintType, Object> h = new EnumMap<>(DecodeHintType.class);
        h.put(DecodeHintType.POSSIBLE_FORMATS, Collections.singletonList(BarcodeFormat.QR_CODE));
        h.put(DecodeHintType.TRY_HARDER, Boolean.TRUE);
        HINTS_HARD = Collections.unmodifiableMap(h);
    }

    private TextView counterView;
    private LinearLayout recentBox;
    private LabelOverlay overlay;

    /** 物料码（二维码第 1 段）→ 物料名。模板号(第 5 段)不参与认物。 */
    private final Map<String, String> matByCode = new HashMap<>();
    private int warn1 = 24;
    private int warn2 = 72;
    private String operatorName = "";
    private String locationName = "";

    private final List<JSONObject> items = new ArrayList<>();
    private final List<String> recentLines = new ArrayList<>();
    /** 同一 raw 的 3 秒冷却（多码同框：按码各自冷却） */
    private final Map<String, Long> rawSeenAt = new HashMap<>();
    private int dupCount = 0;

    /** 所有可见码的标注（worker 线程写、UI 线程画） */
    private final Map<String, Label> labels = Collections.synchronizedMap(new LinkedHashMap<String, Label>());

    /** 一帧解码命中：码内容 + 定位点（缓冲坐标） */
    private static final class RawHit {
        final String text;
        final ResultPoint[] pts;
        RawHit(String text, ResultPoint[] pts) { this.text = text; this.pts = pts; }
    }

    /** 单个二维码的标注卡（状态角标 + 物料名 + 到期时间） */
    private static final class Label {
        final String raw;
        float x, y;          // 卡片左上角（屏幕坐标，已平滑）
        float tx, ty;        // 目标位置
        boolean positioned;
        String badge = "";
        int color = C_OK;
        String l1 = "";
        String l2 = "";
        float cardW, cardH;    // 实测卡尺寸（首帧为 0 时用估算值）
        float boxL, boxT, boxR, boxB; // 码外框（屏幕坐标）
        boolean hasBox;
        long lastSeen;
        Label(String raw) { this.raw = raw; }
    }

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
        uiHandler = new android.os.Handler(getMainLooper());

        worker = new android.os.HandlerThread("scan-decode");
        worker.start();
        workerHandler = new android.os.Handler(worker.getLooper());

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

    private float sp(float v) {
        return v * getResources().getDisplayMetrics().scaledDensity;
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

        // 码下标注层（每个识别到的二维码下方一张信息卡）
        overlay = new LabelOverlay(this);
        root.addView(overlay, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        LinearLayout top = new LinearLayout(this);
        top.setOrientation(LinearLayout.HORIZONTAL);
        top.setGravity(Gravity.CENTER_VERTICAL);
        top.setBackgroundColor(0x99000000);
        top.setPadding(dp(16), dp(12), dp(10), dp(12));
        // 顶栏让出状态栏 / 挖孔安全区（与 iOS safeAreaInsets 对齐）
        top.setOnApplyWindowInsetsListener(new View.OnApplyWindowInsetsListener() {
            @Override
            public WindowInsets onApplyWindowInsets(View v, WindowInsets insets) {
                int topInset;
                if (Build.VERSION.SDK_INT >= 30) {
                    Insets bars = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                    topInset = bars.top;
                } else {
                    topInset = insets.getSystemWindowInsetTop();
                }
                v.setPadding(dp(16), dp(10) + topInset, dp(10), dp(10));
                return insets;
            }
        });

        counterView = new TextView(this);
        counterView.setText("已扫 0 件");
        counterView.setTextColor(Color.WHITE);
        counterView.setTextSize(15);
        counterView.setTypeface(Typeface.DEFAULT_BOLD);
        top.addView(counterView, new LinearLayout.LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        TextView done = new TextView(this);
        done.setText("完成");
        done.setTextColor(0xFF8AB4F8);
        done.setTextSize(16);
        done.setGravity(Gravity.CENTER);
        done.setMinHeight(dp(48));
        done.setMinWidth(dp(72));
        done.setPadding(dp(14), dp(10), dp(14), dp(10));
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

        LinearLayout bottom = new LinearLayout(this);
        bottom.setOrientation(LinearLayout.VERTICAL);
        bottom.setBackgroundColor(0x99000000);
        bottom.setPadding(dp(16), dp(10), dp(16), dp(16));
        bottom.setOnApplyWindowInsetsListener(new View.OnApplyWindowInsetsListener() {
            @Override
            public WindowInsets onApplyWindowInsets(View v, WindowInsets insets) {
                int bottomInset;
                if (Build.VERSION.SDK_INT >= 30) {
                    Insets bars = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                    bottomInset = bars.bottom;
                } else {
                    bottomInset = insets.getSystemWindowInsetBottom();
                }
                v.setPadding(dp(16), dp(10), dp(16), dp(16) + bottomInset);
                return insets;
            }
        });

        TextView hint = new TextView(this);
        hint.setText("对准标签连续扫 · 同框多码一次全识别\n小码对不上焦：点一下屏幕");
        hint.setTextColor(0xD9FFFFFF);
        hint.setTextSize(12.5f);
        hint.setLineSpacing(dp(2), 1f);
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
            tv.setTextColor(i == recentLines.size() - 1 ? onDark(color) : 0x99FFFFFF);
            tv.setTextSize(i == recentLines.size() - 1 ? 13f : 12f);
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

    // ---------------------------------------------------------------- 码下标注

    /** 在每个识别到的二维码下方画信息卡的覆盖层 */
    private final class LabelOverlay extends View {
        private final Paint cardPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint strokePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint badgeBgPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint badgeTextPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint l1Paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint l2Paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint boxStrokePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint boxFillPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final RectF rect = new RectF();

        LabelOverlay(android.content.Context c) {
            super(c);
            cardPaint.setColor(0xF2FFFFFF);
            strokePaint.setStyle(Paint.Style.STROKE);
            strokePaint.setStrokeWidth(1.5f * getResources().getDisplayMetrics().density);
            badgeTextPaint.setColor(Color.WHITE);
            badgeTextPaint.setTypeface(Typeface.DEFAULT_BOLD);
            badgeTextPaint.setTextSize(sp(9.5f));
            l1Paint.setColor(0xFF14181F);
            l1Paint.setTypeface(Typeface.DEFAULT_BOLD);
            l1Paint.setTextSize(sp(10.5f));
            l2Paint.setColor(0xFF6B7280);
            l2Paint.setTextSize(sp(9.5f));
            boxStrokePaint.setStyle(Paint.Style.STROKE);
            boxStrokePaint.setStrokeWidth(2.5f * getResources().getDisplayMetrics().density);
            boxStrokePaint.setStrokeJoin(Paint.Join.ROUND);
            boxFillPaint.setStyle(Paint.Style.FILL);
        }

        @Override
        protected void onDraw(Canvas canvas) {
            super.onDraw(canvas);
            List<Label> snap;
            synchronized (labels) {
                snap = new ArrayList<>(labels.values());
            }
            // 先画码外框，再画信息卡（卡浮在框上层）
            for (Label lb : snap) {
                drawCodeBox(canvas, lb);
            }
            for (Label lb : snap) {
                drawLabel(canvas, lb);
            }
        }

        /** 给识别到的二维码描一圈彩色方框（跟随效期状态着色） */
        private void drawCodeBox(Canvas canvas, Label lb) {
            if (!lb.hasBox) return;
            rect.set(lb.boxL, lb.boxT, lb.boxR, lb.boxB);
            boxFillPaint.setColor((lb.color & 0x00FFFFFF) | 0x26000000); // 半透明填充
            canvas.drawRoundRect(rect, dp(8), dp(8), boxFillPaint);
            boxStrokePaint.setColor(lb.color);
            canvas.drawRoundRect(rect, dp(8), dp(8), boxStrokePaint);
        }

        private void drawLabel(Canvas canvas, Label lb) {
            // 位置平滑跟随
            if (!lb.positioned) {
                lb.x = lb.tx;
                lb.y = lb.ty;
                lb.positioned = true;
            }
            lb.x += (lb.tx - lb.x) * 0.35f;
            lb.y += (lb.ty - lb.y) * 0.35f;

            float pad = dp(8);
            float badgeH = dp(16);
            float lineH = sp(13);
            float badgeW = badgeTextPaint.measureText(lb.badge) + dp(12);
            float w1 = l1Paint.measureText(lb.l1);
            float w2 = l2Paint.measureText(lb.l2);
            float cardW = Math.max(badgeW, Math.max(w1, w2)) + pad * 2;
            float cardH = pad + badgeH + dp(3) + lineH + dp(1) + lineH + pad;
            lb.cardW = cardW;
            lb.cardH = cardH;

            float left = lb.x, top = lb.y;
            rect.set(left, top, left + cardW, top + cardH);
            canvas.drawRoundRect(rect, dp(10), dp(10), cardPaint);
            strokePaint.setColor(lb.color);
            canvas.drawRoundRect(rect, dp(10), dp(10), strokePaint);

            // 状态角标（左上胶囊）
            rect.set(left + pad, top + pad, left + pad + badgeW, top + pad + badgeH);
            badgeBgPaint.setColor(lb.color);
            canvas.drawRoundRect(rect, dp(8), dp(8), badgeBgPaint);
            canvas.drawText(lb.badge, left + pad + dp(6), top + pad + badgeH - dp(4), badgeTextPaint);

            float ty = top + pad + badgeH + dp(3) + lineH - dp(2);
            canvas.drawText(lb.l1, left + pad, ty, l1Paint);
            canvas.drawText(lb.l2, left + pad, ty + lineH + dp(1), l2Paint);
        }
    }

    /** 取定位点外接框，映射到屏幕后把标注卡放到码下方（居中、防出界） */
    private void placeLabel(Label lb, ResultPoint[] pts) {
        if (pts == null || pts.length == 0 || previewWidth <= 0 || previewHeight <= 0) return;
        float minX = Float.MAX_VALUE, minY = Float.MAX_VALUE, maxX = -Float.MAX_VALUE, maxY = -Float.MAX_VALUE;
        for (ResultPoint p : pts) {
            if (p == null) continue;
            float[] xy = mapToScreen(p.getX(), p.getY());
            minX = Math.min(minX, xy[0]); maxX = Math.max(maxX, xy[0]);
            minY = Math.min(minY, xy[1]); maxY = Math.max(maxY, xy[1]);
        }
        if (minX > maxX) return;
        float w = overlay.getWidth(), h = overlay.getHeight();
        if (w <= 0 || h <= 0) return;
        // 记录码的外框（定位点外接框略外扩，包住整个二维码）
        float boxPad = Math.max(maxX - minX, maxY - minY) * 0.12f;
        lb.boxL = minX - boxPad;
        lb.boxT = minY - boxPad;
        lb.boxR = maxX + boxPad;
        lb.boxB = maxY + boxPad;
        lb.hasBox = true;
        float cardW = lb.cardW > 0 ? lb.cardW : dp(110); // 首帧未实测时的估算
        float cardH = lb.cardH > 0 ? lb.cardH : dp(60);
        float cx = (minX + maxX) / 2f;
        float top = maxY + dp(6);
        float left = cx - cardW / 2f;
        if (left < dp(6)) left = dp(6);
        if (left + cardW > w - dp(6)) left = w - cardW - dp(6);
        if (top + cardH > h - dp(96)) top = minY - cardH - dp(6); // 下方放不下 → 放码上方
        if (top < dp(56)) top = dp(56);
        lb.tx = left;
        lb.ty = top;
    }

    /**
     * 标注卡两两防重叠：重叠的按最小穿透轴推开（等分位移），迭代两轮收敛。
     * 只改目标位置 tx/ty，绘制端继续平滑跟随，视觉上是缓慢让位。
     */
    private void resolveOverlaps(List<Label> snap) {
        int n = snap.size();
        if (n < 2) return;
        float w = overlay.getWidth(), h = overlay.getHeight();
        if (w <= 0 || h <= 0) return;
        float gap = dp(3);
        for (int iter = 0; iter < 2; iter++) {
            for (int i = 0; i < n; i++) {
                for (int j = i + 1; j < n; j++) {
                    Label a = snap.get(i), b = snap.get(j);
                    float aw = a.cardW > 0 ? a.cardW : dp(110), ah = a.cardH > 0 ? a.cardH : dp(60);
                    float bw = b.cardW > 0 ? b.cardW : dp(110), bh = b.cardH > 0 ? b.cardH : dp(60);
                    float overlapX = Math.min(a.tx + aw, b.tx + bw) - Math.max(a.tx, b.tx);
                    float overlapY = Math.min(a.ty + ah, b.ty + bh) - Math.max(a.ty, b.ty);
                    if (overlapX <= 0 || overlapY <= 0) continue;
                    if (overlapX <= overlapY) {
                        float push = (overlapX + gap) / 2f;
                        if (a.tx + aw / 2f <= b.tx + bw / 2f) { a.tx -= push; b.tx += push; }
                        else { a.tx += push; b.tx -= push; }
                    } else {
                        float push = (overlapY + gap) / 2f;
                        if (a.ty + ah / 2f <= b.ty + bh / 2f) { a.ty -= push; b.ty += push; }
                        else { a.ty += push; b.ty -= push; }
                    }
                }
            }
        }
        // 推开后夹回屏内
        for (Label lb : snap) {
            float cw = lb.cardW > 0 ? lb.cardW : dp(110), ch = lb.cardH > 0 ? lb.cardH : dp(60);
            if (lb.tx < dp(6)) lb.tx = dp(6);
            if (lb.tx + cw > w - dp(6)) lb.tx = Math.max(dp(6), w - cw - dp(6));
            if (lb.ty < dp(56)) lb.ty = dp(56);
            if (lb.ty + ch > h - dp(20)) lb.ty = Math.max(dp(56), h - ch - dp(20));
        }
    }

    /** 缓冲坐标 → 屏幕坐标（setDisplayOrientation(90)，预览拉伸铺满 SurfaceView） */
    private float[] mapToScreen(float bx, float by) {
        int bw = previewWidth, bh = previewHeight;
        float sx = (bh - 1 - by) / bh * overlay.getWidth();
        float sy = bx / bw * overlay.getHeight();
        return new float[]{sx, sy};
    }

    /** 更新一帧里所有可见码的标注内容与位置；清理离场超过 LABEL_TTL_MS 的标注 */
    private void updateLabels(List<RawHit> hits) {
        long now = System.currentTimeMillis();
        synchronized (labels) {
            for (RawHit hit : hits) {
                Label lb = labels.get(hit.text);
                if (lb == null) {
                    lb = new Label(hit.text);
                    labels.put(hit.text, lb);
                }
                fillLabel(lb, hit.text, now);
                placeLabel(lb, hit.pts);
                lb.lastSeen = now;
            }
            Iterator<Map.Entry<String, Label>> it = labels.entrySet().iterator();
            while (it.hasNext()) {
                if (now - it.next().getValue().lastSeen > LABEL_TTL_MS) it.remove();
            }
            // 同框多卡两两避让，防止标注互相叠压
            resolveOverlaps(new ArrayList<>(labels.values()));
        }
        uiHandler.post(new Runnable() {
            @Override
            public void run() {
                if (overlay != null) overlay.invalidate();
            }
        });
    }

    /** 按二维码内容生成角标/物料名/到期时间（不能解析的也给一条「非效期标签」标注） */
    private void fillLabel(Label lb, String raw, long now) {
        String[] p = parseCode(raw);
        if (p == null) {
            lb.badge = "非效期标签";
            lb.color = C_GRAY;
            lb.l1 = "没有识别出标准结构";
            lb.l2 = "已忽略，不计数";
            return;
        }
        String codeId = p[0];
        long exp = Long.parseLong(p[1]);
        String name = (matByCode.containsKey(codeId) && !matByCode.get(codeId).isEmpty())
                ? matByCode.get(codeId) : ("未建档物料 " + codeId);
        long rest = exp - now;
        if (rest <= 0) {
            lb.badge = "已过期 " + humanize(-rest);
            lb.color = C_EXPIRED;
        } else if (rest <= warn1 * 3600000L) {
            boolean today = isSameDay(exp, now);
            lb.badge = today ? "今日到期" : ("剩 " + humanize(rest));
            lb.color = C_URGENT;
        } else if (rest <= warn2 * 3600000L) {
            lb.badge = "剩 " + humanize(rest);
            lb.color = C_SOON;
        } else {
            lb.badge = "剩 " + humanize(rest);
            lb.color = C_OK;
        }
        lb.l1 = name;
        lb.l2 = "到期 " + fmtTime(exp);
    }

    private static boolean isSameDay(long a, long b) {
        Calendar ca = Calendar.getInstance();
        ca.setTimeInMillis(a);
        Calendar cb = Calendar.getInstance();
        cb.setTimeInMillis(b);
        return ca.get(Calendar.YEAR) == cb.get(Calendar.YEAR)
                && ca.get(Calendar.DAY_OF_YEAR) == cb.get(Calendar.DAY_OF_YEAR);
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

    // ---------------------------------------------------------------- Decode（整帧多码）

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
            List<RawHit> hits = null;
            try {
                hits = decodeMulti(data, width, height);
            } catch (Throwable t) {
                Log.e(TAG, "decode error", t);
            }
            if (hits != null && !hits.isEmpty() && !released) {
                updateLabels(hits);
                for (RawHit hit : hits) {
                    handleHit(hit.text);
                }
            } else if (!released) {
                // 没识别到也刷新一次（清理离场标注）；长时间 miss → 自动重新对焦
                if (!labels.isEmpty()) updateLabels(Collections.<RawHit>emptyList());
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
                        appendRecent("还没识别到：把标签放进取景范围；小码可点屏幕对焦", C_URGENT);
                    }
                });
            }
        }
    }

    /**
     * 整帧多二维码识别：QRCodeMultiReader 一次找出同框所有码；
     * 全 miss 时用单码 + GlobalHistogram 兜底。
     */
    private List<RawHit> decodeMulti(byte[] data, int w, int h) {
        List<RawHit> out = new ArrayList<>();
        PlanarYUVLuminanceSource src = new PlanarYUVLuminanceSource(data, w, h, 0, 0, w, h, false);
        try {
            Result[] rs = new QRCodeMultiReader().decodeMultiple(new BinaryBitmap(new HybridBinarizer(src)), HINTS_MULTI);
            if (rs != null) {
                for (Result r : rs) {
                    if (r != null && r.getText() != null) out.add(new RawHit(r.getText(), r.getResultPoints()));
                }
            }
        } catch (Throwable ignored) { }
        if (out.isEmpty()) {
            try {
                Result r = new QRCodeReader().decode(new BinaryBitmap(new GlobalHistogramBinarizer(src)), HINTS_HARD);
                if (r != null && r.getText() != null) out.add(new RawHit(r.getText(), r.getResultPoints()));
            } catch (Throwable ignored) { }
        }
        return out;
    }

    /** 入账逻辑：同 raw 3 秒冷却；整串重复不计数 */
    private void handleHit(final String raw) {
        long now = System.currentTimeMillis();
        Long prev = rawSeenAt.get(raw);
        if (prev != null && now - prev < DUP_MS) return;
        rawSeenAt.put(raw, now);

        final String[] parsed = parseCode(raw);
        if (parsed == null) {
            uiHandler.post(new Runnable() {
                @Override
                public void run() {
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
                    appendRecent("✗ " + name + " · 这个标签本次已扫过，重复不计", C_URGENT);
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
