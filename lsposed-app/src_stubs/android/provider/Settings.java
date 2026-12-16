package android.provider;

import android.content.ContentResolver;
import android.net.Uri;

public final class Settings {
    public static final class Secure {
        public static int getInt(ContentResolver cr, String name, int def) { return def; }
        public static Uri getUriFor(String name) { return null; }
    }
}
