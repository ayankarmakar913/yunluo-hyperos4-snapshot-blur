package io.github.yunluo.snapshotblur;

import android.app.Application;
import android.app.Instrumentation;
import android.content.ContentResolver;
import android.content.Context;
import android.content.res.Configuration;
import android.database.ContentObserver;
import android.graphics.BlendMode;
import android.graphics.BlendModeColorFilter;
import android.graphics.RenderEffect;
import android.graphics.Shader;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.os.Process;
import android.os.SystemProperties;
import android.provider.Settings;
import android.view.View;

import java.io.PrintWriter;
import java.util.Collections;
import java.util.Map;
import java.util.Set;
import java.util.WeakHashMap;
import java.util.concurrent.atomic.AtomicBoolean;

import de.robv.android.xposed.IXposedHookLoadPackage;
import de.robv.android.xposed.XC_MethodHook;
import de.robv.android.xposed.XposedBridge;
import de.robv.android.xposed.XposedHelpers;
import de.robv.android.xposed.callbacks.XC_LoadPackage;

public final class HookInit implements IXposedHookLoadPackage {
    private static final String TAG = "[YunluoSnapshotBlur] ";
    private static final String SYSUI_PKG = "com.android.systemui";
    private static final String SETTING_ADV_TEXTURES = "background_blur_enable";
    private static final String PROP_POLICY = "debug.sysui.screenshot_blur.policy";
    private static final String PROP_MODE = "debug.sysui.screenshot_blur";
    private static final String PROP_SCALE = "debug.sysui.screenshot_blur.scale";
    private static final String PROP_RATIO = "debug.sysui.screenshot_blur.ratio";
    private static final String PROP_BG = "debug.sysui.screenshot_blur.capture_in_bg";
    private static final String PROP_ENGINE = "debug.sysui.screenshot_blur.engine";
    private static final String PROP_QS_LIVE = "debug.sysui.screenshot_blur.qs_live";

    private static final String PROP_Y_POLICY = "debug.yunluo.snapshot_blur.policy";
    private static final String PROP_Y_SCALE = "debug.yunluo.snapshot_blur.scale";
    private static final String PROP_Y_RATIO = "debug.yunluo.snapshot_blur.ratio";
    private static final String PROP_Y_BG = "debug.yunluo.snapshot_blur.capture_in_bg";
    private static final String PROP_Y_ENGINE = "debug.yunluo.snapshot_blur.engine";
    private static final String PROP_Y_QS_LIVE = "debug.yunluo.snapshot_blur.qs_live";
    private static final String PROP_Y_DIM = "debug.yunluo.snapshot_blur.dim";
    private static final String PROP_Y_SAT = "debug.yunluo.snapshot_blur.sat";
    private static final String PROP_Y_BRIGHT = "debug.yunluo.snapshot_blur.bright";
    private static final String PROP_Y_CONTRAST = "debug.yunluo.snapshot_blur.contrast";

    private static final String CLS_SHADE_BLUR = "com.miui.systemui.shade.blur.ShadeBlurController";
    private static final String CLS_SHADE_BLUR_MI_OPEN_LAMBDA = CLS_SHADE_BLUR + "$miBlurOpen$1";
    private static final String CLS_BLEND_IMPL = "com.miui.systemui.shade.blur.ShadeBlendBlurControllerImpl";
    private static final String CLS_BLUR_PROVIDER = CLS_BLEND_IMPL + "$BlurProvider";
    private static final String CLS_BLEND_BG = CLS_BLEND_IMPL + "$BlendBackground";
    private static final String CLS_SCREENSHOT_HELPER = "com.miui.systemui.shade.blur.ScreenshotDrawableHelper";
    private static final String CLS_SCREENSHOT_LAMBDA0 = CLS_SCREENSHOT_HELPER + "$$ExternalSyntheticLambda0";
    private static final String CLS_SOLID_LAMBDA0 = "com.miui.systemui.shade.blur.ShadeSolidBackgroundController$$ExternalSyntheticLambda0";
    private static final String CLS_SYSUI_BLUR_UTILS = "com.android.systemui.statusbar.notification.utils.BlurUtilsImpl";

    private static final String CLS_PLUGIN_CTX_WRAPPER = "com.android.systemui.shared.plugins.PluginInstance$PluginContextWrapper";
    private static final String CLS_PLUGIN_FACTORY = "com.android.systemui.shared.plugins.PluginInstance$PluginFactory";
    private static final String CLS_PLUGIN_INSTANCE_FACTORY = "com.android.systemui.shared.plugins.PluginInstance$Factory";

    private static final int RENDER_EFFECT_TINT = 0x4d000000;

    private static volatile boolean sSysuiHooked;
    private static volatile boolean sSysuiInitialized;
    private static volatile boolean sSysuiScreenshotBlur;
    private static volatile int sLastAdvTextures = -1;
    private static volatile boolean sPluginLoaded;
    private static volatile int sBlendHooks;
    private static volatile int sRenderEffectHooks;
    private static volatile int sPluginHooks;

    private static volatile XC_MethodHook.Unhook sAttachUnhook;
    private static volatile XC_MethodHook.Unhook sCallOnCreateUnhook;

    private static final AtomicBoolean sBootstrapped = new AtomicBoolean(false);
    private static final AtomicBoolean sObserverRegistered = new AtomicBoolean(false);
    private static final AtomicBoolean sRestartScheduled = new AtomicBoolean(false);

    private static final ThreadLocal<Boolean> sReadingRawProp = new ThreadLocal<Boolean>() {
        @Override
        protected Boolean initialValue() {
            return Boolean.FALSE;
        }
    };

    private static final Map<ClassLoader, Boolean> sCheckedLoaders =
            Collections.synchronizedMap(new WeakHashMap<ClassLoader, Boolean>());

    private interface Condition {
        boolean test();
    }

    private static final Condition COND_SNAPSHOT = new Condition() {
        @Override
        public boolean test() {
            return isSnapshotActive();
        }
    };

    private static final Condition COND_QS_STATIC = new Condition() {
        @Override
        public boolean test() {
            return isQsStaticMode();
        }
    };

    @Override
    public void handleLoadPackage(XC_LoadPackage.LoadPackageParam lpparam) {
        if (!SYSUI_PKG.equals(lpparam.packageName)) {
            return;
        }
        if (lpparam.processName != null && !SYSUI_PKG.equals(lpparam.processName)) {
            return;
        }
        if (sSysuiHooked) {
            return;
        }
        sSysuiHooked = true;

        final ClassLoader sysuiCl = lpparam.classLoader;
        try {
            sAttachUnhook = XposedHelpers.findAndHookMethod(
                    Application.class, "attach", Context.class, new XC_MethodHook() {
                        @Override
                        protected void afterHookedMethod(MethodHookParam param) {
                            Context appCtx = (param.thisObject instanceof Context)
                                    ? (Context) param.thisObject
                                    : (param.args != null && param.args.length > 0 && param.args[0] instanceof Context
                                            ? (Context) param.args[0] : null);
                            if (appCtx == null) {
                                return;
                            }
                            if (!SYSUI_PKG.equals(appCtx.getPackageName())) {
                                return;
                            }
                            unhookBootstrap();
                            if (sBootstrapped.compareAndSet(false, true)) {
                                ClassLoader targetCl = (appCtx.getClassLoader() != null)
                                        ? appCtx.getClassLoader() : sysuiCl;
                                bootstrapSystemUi(appCtx, targetCl);
                            }
                        }
                    });
        } catch (Throwable t) {
            XposedBridge.log(t);
        }

        try {
            sCallOnCreateUnhook = XposedHelpers.findAndHookMethod(
                    Instrumentation.class, "callApplicationOnCreate", Application.class, new XC_MethodHook() {
                        @Override
                        protected void beforeHookedMethod(MethodHookParam param) {
                            Application app = (param.args != null && param.args.length > 0
                                    && param.args[0] instanceof Application)
                                    ? (Application) param.args[0] : null;
                            if (app == null || !SYSUI_PKG.equals(app.getPackageName())) {
                                return;
                            }
                            unhookBootstrap();
                            if (sBootstrapped.compareAndSet(false, true)) {
                                ClassLoader targetCl = (app.getClassLoader() != null)
                                        ? app.getClassLoader() : sysuiCl;
                                bootstrapSystemUi(app, targetCl);
                            } else if (!sObserverRegistered.get()) {
                                registerAdvancedTexturesObserver(app);
                            }
                        }
                    });
        } catch (Throwable t) {
            XposedBridge.log(t);
        }
    }

    private static void unhookBootstrap() {
        XC_MethodHook.Unhook h1 = sAttachUnhook;
        if (h1 != null) {
            sAttachUnhook = null;
            try {
                h1.unhook();
            } catch (Throwable ignored) {
            }
        }
        XC_MethodHook.Unhook h2 = sCallOnCreateUnhook;
        if (h2 != null) {
            sCallOnCreateUnhook = null;
            try {
                h2.unhook();
            } catch (Throwable ignored) {
            }
        }
    }

    private static void bootstrapSystemUi(Context ctx, ClassLoader cl) {
        registerAdvancedTexturesObserver(ctx);

        boolean wantSnapshot = resolveWantSnapshot(ctx);
        String policy = getNormalizedPolicy();
        sSysuiScreenshotBlur = wantSnapshot;
        sSysuiInitialized = true;

        if (!wantSnapshot) {
            // Zero-touch dormant mode when Advanced Textures is ON (or policy=0):
            // do not hook SystemProperties, ShadeBlurController, ShadeBlendBlurControllerImpl,
            // ScreenshotDrawableHelper, BlurUtilsImpl, or MIUISystemUIPlugin.
            XposedBridge.log(TAG + "Zero-touch dormant mode (policy=" + policy
                    + ", advTextures=" + sLastAdvTextures
                    + ", propMode=" + getIntProp(PROP_MODE, 0)
                    + ") - no SystemUI/blur hooks installed");
            return;
        }

        XposedBridge.log(TAG + "Arming snapshot blur hooks in SystemUI (policy=" + policy
                + ", advTextures=" + sLastAdvTextures
                + ", engine=" + getConfiguredEngine()
                + ", qsLive=" + getConfiguredQsLive()
                + ", scale=" + getConfiguredScale()
                + ", ratio=" + getConfiguredRatio() + ")");

        hookSystemPropertiesForSysui();
        syncStaticDebugFields(cl, Boolean.TRUE);
        hookShadeBlurState(cl);
        hookBlendBlurController(cl);
        hookRenderEffectEngine(cl);
        hookModalContainerBlur(cl);
        hookPluginLoaders(cl);
    }

    private static String getProp(String key, String def) {
        sReadingRawProp.set(Boolean.TRUE);
        try {
            String val = SystemProperties.get(key, def);
            return (val == null || val.isEmpty()) ? def : val;
        } catch (Throwable t) {
            return def;
        } finally {
            sReadingRawProp.set(Boolean.FALSE);
        }
    }

    private static int getIntProp(String key, int def) {
        sReadingRawProp.set(Boolean.TRUE);
        try {
            return SystemProperties.getInt(key, def);
        } catch (Throwable t) {
            return def;
        } finally {
            sReadingRawProp.set(Boolean.FALSE);
        }
    }

    private static boolean getBooleanProp(String key, boolean def) {
        sReadingRawProp.set(Boolean.TRUE);
        try {
            return SystemProperties.getBoolean(key, def);
        } catch (Throwable t) {
            return def;
        } finally {
            sReadingRawProp.set(Boolean.FALSE);
        }
    }

    private static String getConfigString(String yKey, String sKey, String def) {
        String v = getProp(yKey, "");
        if (!v.isEmpty()) {
            return v;
        }
        v = getProp(sKey, "");
        return v.isEmpty() ? def : v;
    }

    private static int getConfigInt(String yKey, String sKey, int def) {
        String raw = getConfigString(yKey, sKey, "");
        if (!raw.isEmpty()) {
            try {
                return Integer.parseInt(raw.trim());
            } catch (Throwable ignored) {
            }
        }
        return def;
    }

    private static boolean getConfigBoolean(String yKey, String sKey, boolean def) {
        String raw = getConfigString(yKey, sKey, "");
        if ("1".equals(raw) || "true".equalsIgnoreCase(raw)) {
            return true;
        }
        if ("0".equals(raw) || "false".equalsIgnoreCase(raw)) {
            return false;
        }
        return def;
    }

    private static int getConfiguredScale() {
        return Math.max(1, Math.min(8, getConfigInt(PROP_Y_SCALE, PROP_SCALE, 1)));
    }

    private static int getConfiguredRatio() {
        return Math.max(0, Math.min(300, getConfigInt(PROP_Y_RATIO, PROP_RATIO, 60)));
    }

    private static boolean getConfiguredBg() {
        return getConfigBoolean(PROP_Y_BG, PROP_BG, false);
    }

    private static String getConfiguredEngine() {
        return "sf".equalsIgnoreCase(getConfigString(PROP_Y_ENGINE, PROP_ENGINE, "render_effect"))
                ? "sf" : "render_effect";
    }

    private static int getConfiguredQsLive() {
        return getConfigInt(PROP_Y_QS_LIVE, PROP_QS_LIVE, 0) == 1 ? 1 : 0;
    }

    private static String getNormalizedPolicy() {
        String p = getConfigString(PROP_Y_POLICY, PROP_POLICY, "auto");
        if ("1".equals(p) || "on".equalsIgnoreCase(p) || "always".equalsIgnoreCase(p) || "snapshot".equalsIgnoreCase(p)) {
            return "1";
        }
        if ("0".equals(p) || "off".equalsIgnoreCase(p) || "live".equalsIgnoreCase(p) || "disable".equalsIgnoreCase(p)) {
            return "0";
        }
        return "auto";
    }

    private static int readAdvTexturesSetting(Context ctx) {
        if (ctx == null) {
            return sLastAdvTextures;
        }
        try {
            ContentResolver cr = ctx.getContentResolver();
            if (cr != null) {
                int val = Settings.Secure.getInt(cr, SETTING_ADV_TEXTURES, 0);
                int norm = (val == 1) ? 1 : 0;
                sLastAdvTextures = norm;
                return norm;
            }
        } catch (Throwable t) {
            XposedBridge.log(t);
        }
        return sLastAdvTextures;
    }

    private static boolean resolveWantSnapshot(Context ctx) {
        String policy = getNormalizedPolicy();
        if ("1".equals(policy)) {
            readAdvTexturesSetting(ctx);
            return true;
        }
        if ("0".equals(policy)) {
            readAdvTexturesSetting(ctx);
            return false;
        }
        int adv = readAdvTexturesSetting(ctx);
        if (adv == 1 || adv == 0) {
            return adv == 0;
        }
        return getIntProp(PROP_MODE, 0) < 0;
    }

    private static void hookSystemPropertiesForSysui() {
        try {
            XposedHelpers.findAndHookMethod(
                    SystemProperties.class, "getInt", String.class, int.class, new XC_MethodHook() {
                        @Override
                        protected void beforeHookedMethod(MethodHookParam param) {
                            if (Boolean.TRUE.equals(sReadingRawProp.get()) || !isSnapshotActive()) {
                                return;
                            }
                            if (param.args == null || param.args.length < 1 || !(param.args[0] instanceof String)) {
                                return;
                            }
                            String key = (String) param.args[0];
                            if (PROP_MODE.equals(key)) {
                                param.setResult(-1);
                            } else if (PROP_SCALE.equals(key)) {
                                param.setResult(getConfiguredScale());
                            } else if (PROP_RATIO.equals(key)) {
                                param.setResult(getConfiguredRatio());
                            }
                        }
                    });
            XposedHelpers.findAndHookMethod(
                    SystemProperties.class, "getBoolean", String.class, boolean.class, new XC_MethodHook() {
                        @Override
                        protected void beforeHookedMethod(MethodHookParam param) {
                            if (Boolean.TRUE.equals(sReadingRawProp.get()) || !isSnapshotActive()) {
                                return;
                            }
                            if (param.args == null || param.args.length < 1 || !(param.args[0] instanceof String)) {
                                return;
                            }
                            String key = (String) param.args[0];
                            if (PROP_BG.equals(key)) {
                                param.setResult(Boolean.valueOf(getConfiguredBg()));
                            }
                        }
                    });
        } catch (Throwable t) {
            XposedBridge.log(t);
        }
    }

    private static void syncStaticDebugFields(ClassLoader cl, Boolean explicitWantSnapshot) {
        try {
            Class<?> shadeBlurCls = XposedHelpers.findClassIfExists(CLS_SHADE_BLUR, cl);
            if (shadeBlurCls != null) {
                int mode = (explicitWantSnapshot != null)
                        ? (explicitWantSnapshot ? -1 : 1)
                        : getIntProp(PROP_MODE, 0);
                XposedHelpers.setStaticIntField(shadeBlurCls, "DEBUG_USE_SCREENSHOT_BLUR", mode);
            }
            Class<?> helperCls = XposedHelpers.findClassIfExists(CLS_SCREENSHOT_HELPER, cl);
            if (helperCls != null) {
                int scale = getConfiguredScale();
                int ratio = getConfiguredRatio();
                boolean bg = getConfiguredBg();
                XposedHelpers.setStaticIntField(helperCls, "DEBUG_SCALE", scale);
                XposedHelpers.setStaticIntField(helperCls, "DEBUG_SCREENSHOT_BLUR_RATIO", ratio);
                XposedHelpers.setStaticBooleanField(helperCls, "DEBUG_CAPTURE_IN_BG", bg);
            }
        } catch (Throwable t) {
            XposedBridge.log(t);
        }
    }

    private static void registerAdvancedTexturesObserver(Context ctx) {
        if (ctx == null || sObserverRegistered.get()) {
            return;
        }
        try {
            Context appCtx = ctx.getApplicationContext();
            final Context observeCtx = (appCtx != null) ? appCtx : ctx;
            ContentResolver cr = observeCtx.getContentResolver();
            Uri uri = Settings.Secure.getUriFor(SETTING_ADV_TEXTURES);
            if (cr != null && uri != null && sObserverRegistered.compareAndSet(false, true)) {
                try {
                    cr.registerContentObserver(uri, false, new ContentObserver(new Handler(Looper.getMainLooper())) {
                        @Override
                        public void onChange(boolean selfChange) {
                            int adv = readAdvTexturesSetting(observeCtx);
                            String policy = getNormalizedPolicy();
                            if (!"auto".equals(policy)) {
                                XposedBridge.log(TAG + "Advanced textures changed (val=" + adv + "), ignored under policy=" + policy);
                                return;
                            }
                            boolean wantSnapshot = (adv == 0);
                            if (wantSnapshot != sSysuiScreenshotBlur && sRestartScheduled.compareAndSet(false, true)) {
                                XposedBridge.log(TAG + "Advanced textures changed (val=" + adv
                                        + ") -> restarting SystemUI to switch screenshotBlur=" + wantSnapshot);
                                new Handler(Looper.getMainLooper()).postDelayed(new Runnable() {
                                    @Override
                                    public void run() {
                                        Process.killProcess(Process.myPid());
                                    }
                                }, 250L);
                            }
                        }
                    });
                    XposedBridge.log(TAG + "Registered background_blur_enable observer");
                } catch (Throwable inner) {
                    sObserverRegistered.set(false);
                    throw inner;
                }
            }
        } catch (Throwable t) {
            XposedBridge.log(t);
        }
    }

    private static boolean isSnapshotActive() {
        if (sSysuiInitialized) {
            return sSysuiScreenshotBlur;
        }
        String policy = getNormalizedPolicy();
        if ("1".equals(policy)) {
            return true;
        }
        if ("0".equals(policy)) {
            return false;
        }
        return getIntProp(PROP_MODE, 0) < 0;
    }

    private static boolean useRenderEffectEngine() {
        return !"sf".equalsIgnoreCase(getConfiguredEngine());
    }

    private static boolean isQsStaticMode() {
        return isSnapshotActive() && getConfiguredQsLive() == 0;
    }

    private static void hookShadeBlurState(final ClassLoader cl) {
        hookMethodSafe(cl, CLS_SHADE_BLUR_MI_OPEN_LAMBDA, "invokeSuspend", Object.class, new XC_MethodHook() {
            @Override
            protected void beforeHookedMethod(MethodHookParam param) {
                if (isSnapshotActive()) {
                    param.setResult(Boolean.FALSE);
                }
            }
        });

        final Class<?> shadeBlurCls = XposedHelpers.findClassIfExists(CLS_SHADE_BLUR, cl);
        if (shadeBlurCls == null) {
            return;
        }

        try {
            XposedBridge.hookAllConstructors(shadeBlurCls, new XC_MethodHook() {
                @Override
                protected void beforeHookedMethod(MethodHookParam param) {
                    Context ctx = null;
                    if (param.args != null && param.args.length > 1 && param.args[1] instanceof Context) {
                        ctx = (Context) param.args[1];
                    }
                    boolean want = resolveWantSnapshot(ctx);
                    syncStaticDebugFields(cl, Boolean.valueOf(want));
                }

                @Override
                protected void afterHookedMethod(MethodHookParam param) {
                    Context ctx = null;
                    try {
                        Object c = XposedHelpers.getObjectField(param.thisObject, "context");
                        if (c instanceof Context) {
                            ctx = (Context) c;
                        }
                    } catch (Throwable ignored) {
                    }
                    boolean want = resolveWantSnapshot(ctx);
                    int debugStatic = 0;
                    try {
                        debugStatic = XposedHelpers.getStaticIntField(shadeBlurCls, "DEBUG_USE_SCREENSHOT_BLUR");
                    } catch (Throwable ignored) {
                    }
                    boolean actual = XposedHelpers.getBooleanField(param.thisObject, "screenshotBlur");
                    boolean origActual = actual;
                    if (actual != want) {
                        XposedHelpers.setBooleanField(param.thisObject, "screenshotBlur", want);
                        actual = want;
                    }
                    sSysuiScreenshotBlur = actual;
                    sSysuiInitialized = true;
                    registerAdvancedTexturesObserver(ctx);
                    XposedBridge.log(TAG + "ShadeBlurController initialized: policy=" + getNormalizedPolicy()
                            + " advTextures=" + sLastAdvTextures
                            + " screenshotBlur=" + actual
                            + " (orig=" + origActual + ", static=" + debugStatic + ")"
                            + " engine=" + getConfiguredEngine()
                            + " qs_live=" + getConfiguredQsLive()
                            + " blendHooks=" + sBlendHooks
                            + " renderEffectHooks=" + sRenderEffectHooks);
                }
            });
        } catch (Throwable t) {
            XposedBridge.log(t);
        }

        try {
            XposedHelpers.findAndHookMethod(shadeBlurCls, "dump", PrintWriter.class, String[].class,
                    new XC_MethodHook() {
                        @Override
                        protected void afterHookedMethod(MethodHookParam param) {
                            if (param.args != null && param.args.length > 0 && param.args[0] instanceof PrintWriter) {
                                PrintWriter pw = (PrintWriter) param.args[0];
                                pw.println("  [YunluoSnapshotBlur] hooked=true"
                                        + " policy=" + getNormalizedPolicy()
                                        + " advTextures=" + sLastAdvTextures
                                        + " active=" + isSnapshotActive()
                                        + " screenshotBlur=" + sSysuiScreenshotBlur
                                        + " initialized=" + sSysuiInitialized
                                        + " engine=" + getConfiguredEngine()
                                        + " qs_live=" + getConfiguredQsLive()
                                        + " blendHooks=" + sBlendHooks
                                        + " renderEffectHooks=" + sRenderEffectHooks
                                        + " pluginLoaded=" + sPluginLoaded
                                        + " pluginHooks=" + sPluginHooks);
                            }
                        }
                    });
        } catch (Throwable t) {
            XposedBridge.log(t);
        }
    }

    private static void hookBlendBlurController(ClassLoader cl) {
        int count = 0;

        count += hookMethodSafe(cl, CLS_BLUR_PROVIDER, "setEnabled",
                boolean.class, forceArgWhen(0, Boolean.FALSE, COND_SNAPSHOT));
        count += hookMethodSafe(cl, CLS_BLUR_PROVIDER, "setPassBlur",
                boolean.class, forceArgWhen(0, Boolean.FALSE, COND_SNAPSHOT));
        count += hookMethodSafe(cl, CLS_BLUR_PROVIDER, "setBlurRatio",
                float.class, forceArgWhen(0, 0f, COND_SNAPSHOT));
        count += hookMethodSafe(cl, CLS_BLUR_PROVIDER, "applyGlassBlurBlurRatio",
                skipWhen(COND_SNAPSHOT));
        count += hookMethodSafe(cl, CLS_BLUR_PROVIDER, "updateMaxRadius",
                int.class, int.class, int.class, new XC_MethodHook() {
                    @Override
                    protected void beforeHookedMethod(MethodHookParam param) {
                        if (isSnapshotActive()) {
                            param.args[0] = 0;
                            param.args[1] = 0;
                            param.args[2] = 0;
                        }
                    }
                });

        count += hookMethodSafe(cl, CLS_BLEND_BG, "setEnabled",
                boolean.class, forceArgWhen(0, Boolean.FALSE, COND_SNAPSHOT));
        count += hookMethodSafe(cl, CLS_BLEND_BG, "applyBlendColors",
                skipWhen(COND_SNAPSHOT));

        count += hookMethodSafe(cl, CLS_BLEND_IMPL, "boostBlurEffect",
                boolean.class, forceArgWhen(0, Boolean.FALSE, COND_SNAPSHOT));
        count += hookMethodSafe(cl, CLS_BLEND_IMPL, "getSupportBoostBlur",
                returnConstWhen(Boolean.FALSE, COND_SNAPSHOT));

        sBlendHooks = count;
    }

    private static void hookRenderEffectEngine(final ClassLoader cl) {
        int count = 0;

        Class<?> helperCls = XposedHelpers.findClassIfExists(CLS_SCREENSHOT_HELPER, cl);
        if (helperCls != null) {
            try {
                XposedBridge.hookAllConstructors(helperCls, new XC_MethodHook() {
                    @Override
                    protected void afterHookedMethod(MethodHookParam param) {
                        syncStaticDebugFields(cl, sSysuiInitialized ? Boolean.valueOf(sSysuiScreenshotBlur) : null);
                    }
                });
            } catch (Throwable t) {
                XposedBridge.log(t);
            }
        }

        count += hookMethodSafe(cl, CLS_SCREENSHOT_LAMBDA0, "invoke", new XC_MethodHook() {
            @Override
            protected void beforeHookedMethod(MethodHookParam param) {
                if (isSnapshotActive() && useRenderEffectEngine()) {
                    param.setResult(null);
                }
            }
        });

        count += hookMethodSafe(cl, CLS_SOLID_LAMBDA0, "invoke", new XC_MethodHook() {
            @Override
            protected void beforeHookedMethod(MethodHookParam param) {
                if (!isSnapshotActive()) {
                    return;
                }
                try {
                    Class<?> helperCls = XposedHelpers.findClassIfExists(CLS_SCREENSHOT_HELPER, cl);
                    if (helperCls != null) {
                        int ratio = XposedHelpers.getStaticIntField(helperCls, "DEBUG_SCREENSHOT_BLUR_RATIO");
                        int dim = Math.max(0, Math.min(80, SystemProperties.getInt(PROP_Y_DIM, 30)));
                        int sat = Math.max(50, Math.min(200, SystemProperties.getInt(PROP_Y_SAT, 100)));
                        int bright = Math.max(50, Math.min(150, SystemProperties.getInt(PROP_Y_BRIGHT, 100)));
                        int contrast = Math.max(50, Math.min(150, SystemProperties.getInt(PROP_Y_CONTRAST, 100)));

                        RenderEffect effect = null;
                        if (ratio > 0 && useRenderEffectEngine()) {
                            effect = RenderEffect.createBlurEffect(
                                    (float) ratio, (float) ratio, Shader.TileMode.CLAMP);
                        }
                        if (sat != 100 || bright != 100 || contrast != 100) {
                            android.graphics.ColorMatrix cm = new android.graphics.ColorMatrix();
                            if (sat != 100) {
                                cm.setSaturation(sat / 100f);
                            }
                            if (bright != 100 || contrast != 100) {
                                float c = contrast / 100f;
                                float b = (bright - 100) / 100f * 255f;
                                float t = 128f * (1f - c) + b;
                                cm.postConcat(new android.graphics.ColorMatrix(new float[] {
                                    c, 0, 0, 0, t,
                                    0, c, 0, 0, t,
                                    0, 0, c, 0, t,
                                    0, 0, 0, 1, 0
                                }));
                            }
                            RenderEffect colorEffect = RenderEffect.createColorFilterEffect(
                                    new android.graphics.ColorMatrixColorFilter(cm));
                            effect = (effect != null)
                                    ? RenderEffect.createChainEffect(colorEffect, effect)
                                    : colorEffect;
                        }
                        if (dim > 0) {
                            int alpha = Math.max(0, Math.min(255, Math.round(dim * 255f / 100f)));
                            int tint = (alpha << 24);
                            RenderEffect dimEffect = RenderEffect.createColorFilterEffect(
                                    new BlendModeColorFilter(tint, BlendMode.SRC_ATOP));
                            effect = (effect != null)
                                    ? RenderEffect.createChainEffect(dimEffect, effect)
                                    : dimEffect;
                        }
                        if (effect != null) {
                            param.setResult(effect);
                        }
                    }
                } catch (Throwable t) {
                    XposedBridge.log(t);
                }
            }
        });

        sRenderEffectHooks = count;
    }

    private static void hookModalContainerBlur(ClassLoader cl) {
        sBlendHooks += hookMethodSafe(cl, CLS_SYSUI_BLUR_UTILS, "applyModalContainerBlur",
                float.class, View.class, forceArgWhen(0, 0f, COND_QS_STATIC));
    }

    private static void hookPluginLoaders(ClassLoader cl) {
        Class<?> ctxWrapperCls = XposedHelpers.findClassIfExists(CLS_PLUGIN_CTX_WRAPPER, cl);
        if (ctxWrapperCls != null) {
            hookAllMethodsSafe(ctxWrapperCls, "getClassLoader", new XC_MethodHook() {
                @Override
                protected void afterHookedMethod(MethodHookParam param) {
                    Object res = param.getResult();
                    if (res instanceof ClassLoader) {
                        maybeHookPlugin((ClassLoader) res);
                    }
                }
            });
        }

        Class<?> pluginFactoryCls = XposedHelpers.findClassIfExists(CLS_PLUGIN_FACTORY, cl);
        if (pluginFactoryCls != null) {
            XC_MethodHook classLoaderCapture = new XC_MethodHook() {
                @Override
                protected void afterHookedMethod(MethodHookParam param) {
                    Object res = param.getResult();
                    if (res instanceof ClassLoader) {
                        maybeHookPlugin((ClassLoader) res);
                    }
                }
            };
            hookAllMethodsSafe(pluginFactoryCls, "createClassLoader", classLoaderCapture);
            hookAllMethodsSafe(pluginFactoryCls, "createPlugin", new XC_MethodHook() {
                @Override
                protected void afterHookedMethod(MethodHookParam param) {
                    Object res = param.getResult();
                    if (res != null) {
                        maybeHookPlugin(res.getClass().getClassLoader());
                    }
                }
            });
        }

        Class<?> factoryCls = XposedHelpers.findClassIfExists(CLS_PLUGIN_INSTANCE_FACTORY, cl);
        if (factoryCls != null) {
            hookAllMethodsSafe(factoryCls, "create", new XC_MethodHook() {
                @Override
                protected void afterHookedMethod(MethodHookParam param) {
                    Object instance = param.getResult();
                    if (instance == null) {
                        return;
                    }
                    try {
                        Object pCtx = XposedHelpers.callMethod(instance, "getPluginContext");
                        if (pCtx instanceof Context) {
                            maybeHookPlugin(((Context) pCtx).getClassLoader());
                        }
                    } catch (Throwable ignored) {
                    }
                }
            });
        }
    }

    private static void maybeHookPlugin(ClassLoader cl) {
        if (cl == null) {
            return;
        }
        synchronized (sCheckedLoaders) {
            if (sCheckedLoaders.containsKey(cl)) {
                return;
            }
            sCheckedLoaders.put(cl, Boolean.TRUE);
        }

        if (XposedHelpers.findClassIfExists("miui.systemui.util.MiBlurCompat", cl) == null) {
            return;
        }

        sPluginLoaded = true;
        int count = 0;

        String miBlurCompat = "miui.systemui.util.MiBlurCompat";
        count += hookMethodSafe(cl, miBlurCompat, "getBackgroundMaterialOpened",
                Context.class, returnConstWhen(Boolean.FALSE, COND_QS_STATIC));
        count += hookMethodSafe(cl, miBlurCompat, "getBackgroundMaterialOpened",
                Configuration.class, returnConstWhen(Boolean.FALSE, COND_QS_STATIC));
        count += hookMethodSafe(cl, miBlurCompat, "getBackgroundMaterialOpenedInDefaultTheme",
                Context.class, returnConstWhen(Boolean.FALSE, COND_QS_STATIC));
        count += hookMethodSafe(cl, miBlurCompat, "isForcePremiumBlurAvailable",
                Context.class, returnConstWhen(Boolean.FALSE, COND_QS_STATIC));
        count += hookMethodSafe(cl, miBlurCompat, "setMiViewBlurModeCompat",
                View.class, int.class, forceArgWhen(1, 0, COND_QS_STATIC));
        count += hookMethodSafe(cl, miBlurCompat, "setMiBackgroundBlurModeCompat",
                View.class, int.class, forceArgWhen(1, 0, COND_QS_STATIC));
        count += hookMethodSafe(cl, miBlurCompat, "setMiBackgroundBlurRadiusCompat",
                View.class, int.class, forceArgWhen(1, 0, COND_QS_STATIC));
        count += hookMethodSafe(cl, miBlurCompat, "setPassWindowBlurEnabledCompat",
                View.class, boolean.class, forceArgWhen(1, Boolean.FALSE, COND_QS_STATIC));
        count += hookMethodSafe(cl, miBlurCompat, "setForceEnablePassBlurCompat",
                View.class, boolean.class, forceArgWhen(1, Boolean.FALSE, COND_QS_STATIC));
        count += hookMethodSafe(cl, miBlurCompat, "setMixEffectEnabledCompat",
                View.class, boolean.class, forceArgWhen(1, Boolean.FALSE, COND_QS_STATIC));
        count += hookMethodSafe(cl, miBlurCompat, "setMiSelfBlurType",
                View.class, int.class, forceArgWhen(1, 0, COND_QS_STATIC));
        count += hookMethodSafe(cl, miBlurCompat, "setMiPassBlurFps",
                View.class, int.class, returnConstWhen(Boolean.FALSE, COND_QS_STATIC));

        String ccUtils = "miui.systemui.controlcenter.utils.ControlCenterUtils";
        count += hookMethodSafe(cl, ccUtils, "getBackgroundMaterialOpenedWithoutSuperPower",
                Context.class, returnConstWhen(Boolean.FALSE, COND_QS_STATIC));
        count += hookMethodSafe(cl, ccUtils, "getBionicsMaterial",
                Context.class, returnConstWhen(Boolean.FALSE, COND_QS_STATIC));

        String bgStyle = "miui.systemui.util.MiBackgroundStyle";
        count += hookMethodSafe(cl, bgStyle, "isBionicsActive",
                Context.class, returnConstWhen(Boolean.FALSE, COND_QS_STATIC));
        count += hookMethodSafe(cl, bgStyle, "isBionicsMode",
                returnConstWhen(Boolean.FALSE, COND_QS_STATIC));
        count += hookMethodSafe(cl, bgStyle, "isClassicMode",
                returnConstWhen(Boolean.TRUE, COND_QS_STATIC));
        count += hookMethodSafe(cl, bgStyle, "setBackgroundBlurRadius",
                View.class, int.class, int.class, int.class, skipWhen(COND_QS_STATIC));
        count += hookMethodSafe(cl, bgStyle, "setMiGlassBlurRadius",
                View.class, int.class, int.class, skipWhen(COND_QS_STATIC));
        count += hookMethodSafe(cl, bgStyle, "setMiGlassCompat",
                View.class, float[].class, skipWhen(COND_QS_STATIC));
        count += hookMethodSafe(cl, bgStyle, "setMiGlassSdfMaxSizeCompat",
                View.class, float.class, float.class, skipWhen(COND_QS_STATIC));
        count += hookMethodSafe(cl, bgStyle, "setMiBloomStrokeCompat",
                View.class, float[].class, skipWhen(COND_QS_STATIC));
        count += hookMethodSafe(cl, bgStyle, "setMiBackgroundBlurEnhanceFlagCompat",
                View.class, int.class, int.class, skipWhen(COND_QS_STATIC));
        count += hookMethodSafe(cl, bgStyle, "setMiViewMaterialType",
                View.class, int.class, forceArgWhen(1, 0, COND_QS_STATIC));
        count += hookAllMethodsSafe(XposedHelpers.findClassIfExists(bgStyle, cl),
                "enableBlurEnhanceFlag", skipWhen(COND_QS_STATIC));

        String blurUtils = "miui.systemui.util.BlurUtils";
        count += hookMethodSafe(cl, blurUtils, "isBlurDisabled",
                returnConstWhen(Boolean.TRUE, COND_QS_STATIC));
        count += hookMethodSafe(cl, blurUtils, "applyBlur",
                View.class, int.class, int.class, float.class, int.class, skipWhen(COND_QS_STATIC));
        count += hookAllMethodsSafe(XposedHelpers.findClassIfExists(blurUtils, cl),
                "setBackgroundBlur", skipWhen(COND_QS_STATIC));

        String blurUtilsExt = "miui.systemui.util.BlurUtilsExt";
        count += hookMethodSafe(cl, blurUtilsExt, "applyBlur",
                View.class, float.class, boolean.class, skipWhen(COND_QS_STATIC));

        String miuiBlurUtils = "miuix.core.util.MiuiBlurUtils";
        count += hookMethodSafe(cl, miuiBlurUtils, "isEnable",
                returnConstWhen(Boolean.FALSE, COND_QS_STATIC));
        count += hookMethodSafe(cl, miuiBlurUtils, "isEffectEnable",
                Context.class, returnConstWhen(Boolean.FALSE, COND_QS_STATIC));
        count += hookMethodSafe(cl, miuiBlurUtils, "setBackgroundBlurRadius",
                View.class, int.class, forceArgWhen(1, 0, COND_QS_STATIC));
        count += hookMethodSafe(cl, miuiBlurUtils, "setBackgroundBlurMode",
                View.class, int.class, forceArgWhen(1, 0, COND_QS_STATIC));
        count += hookMethodSafe(cl, miuiBlurUtils, "setViewBlurMode",
                View.class, int.class, forceArgWhen(1, 0, COND_QS_STATIC));
        count += hookMethodSafe(cl, miuiBlurUtils, "setPassWindowBlurEnabled",
                View.class, boolean.class, forceArgWhen(1, Boolean.FALSE, COND_QS_STATIC));
        count += hookAllMethodsSafe(XposedHelpers.findClassIfExists(miuiBlurUtils, cl),
                "setBackgroundBlur", forceArgWhen(1, 0, COND_QS_STATIC));
        count += hookMethodSafe(cl, miuiBlurUtils, "setMiGlassBlurRadius",
                View.class, int.class, int.class, returnConstWhen(Boolean.FALSE, COND_QS_STATIC));
        count += hookMethodSafe(cl, miuiBlurUtils, "setGlass",
                View.class, float[].class, returnConstWhen(Boolean.FALSE, COND_QS_STATIC));

        sPluginHooks = count;
        XposedBridge.log(TAG + "Hooked MIUISystemUIPlugin methods count=" + count);
    }

    private static int hookMethodSafe(ClassLoader cl, String clsName, String methodName, Object... typesAndCb) {
        try {
            Class<?> cls = XposedHelpers.findClassIfExists(clsName, cl);
            if (cls == null) {
                XposedBridge.log(TAG + "Missing class: " + clsName);
                return 0;
            }
            XposedHelpers.findAndHookMethod(cls, methodName, typesAndCb);
            return 1;
        } catch (Throwable t) {
            XposedBridge.log(TAG + "Failed hook " + clsName + "." + methodName + ": " + t);
            return 0;
        }
    }

    private static int hookAllMethodsSafe(Class<?> cls, String methodName, XC_MethodHook cb) {
        if (cls == null) {
            return 0;
        }
        try {
            Set<XC_MethodHook.Unhook> hooks = XposedBridge.hookAllMethods(cls, methodName, cb);
            return (hooks == null || hooks.isEmpty()) ? 0 : hooks.size();
        } catch (Throwable t) {
            XposedBridge.log(TAG + "Failed hookAll " + cls.getName() + "." + methodName + ": " + t);
            return 0;
        }
    }

    private static XC_MethodHook forceArgWhen(final int index, final Object val, final Condition cond) {
        return new XC_MethodHook() {
            @Override
            protected void beforeHookedMethod(MethodHookParam param) {
                if (cond.test() && param.args != null && param.args.length > index) {
                    param.args[index] = val;
                }
            }
        };
    }

    private static XC_MethodHook returnConstWhen(final Object val, final Condition cond) {
        return new XC_MethodHook() {
            @Override
            protected void beforeHookedMethod(MethodHookParam param) {
                if (cond.test()) {
                    param.setResult(val);
                }
            }
        };
    }

    private static XC_MethodHook skipWhen(final Condition cond) {
        return new XC_MethodHook() {
            @Override
            protected void beforeHookedMethod(MethodHookParam param) {
                if (cond.test()) {
                    param.setResult(null);
                }
            }
        };
    }
}
