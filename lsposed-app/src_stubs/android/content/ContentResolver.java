package android.content;

import android.database.ContentObserver;
import android.net.Uri;

public abstract class ContentResolver {
    public final void registerContentObserver(Uri uri, boolean notifyForDescendants, ContentObserver observer) {}
}
