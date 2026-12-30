package dev.ytmrs.mobile;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;
import java.io.File;
import java.io.FileNotFoundException;
import java.io.IOException;
import java.util.List;

/** Non-exported, grant-only read access to one verified private APK URI. */
public final class UpdateFileProvider extends ContentProvider {
    @Override public boolean onCreate() { return true; }

    private File file(Uri uri) throws FileNotFoundException {
        try {
            if (getContext() == null || uri == null || !"content".equals(uri.getScheme())
                || !(getContext().getPackageName() + ".updatefiles").equals(uri.getAuthority())
                || uri.getQuery() != null || uri.getFragment() != null)
                throw new IOException("uri");
            List<String> segments = uri.getPathSegments();
            if (segments.size() != 2 || !"apk".equals(segments.get(0))
                || !segments.get(1).matches("[0-9a-f]{64}\\.apk"))
                throw new IOException("uri");
            File folder = AndroidUpdate.safeDirectory(getContext().getCacheDir(), AndroidUpdate.HANDOFF_DIR, false);
            return AndroidUpdate.ownedFile(folder, segments.get(1));
        } catch (IOException bad) {
            throw new FileNotFoundException("Invalid update URI");
        }
    }

    @Override public ParcelFileDescriptor openFile(Uri uri, String mode) throws FileNotFoundException {
        if (!"r".equals(mode)) throw new FileNotFoundException("Read only");
        return ParcelFileDescriptor.open(file(uri), ParcelFileDescriptor.MODE_READ_ONLY);
    }

    @Override public String getType(Uri uri) {
        try {
            file(uri);
            return AndroidUpdate.MIME;
        } catch (FileNotFoundException bad) {
            return null;
        }
    }

    @Override public Cursor query(Uri uri, String[] projection, String selection,
                                  String[] args, String sortOrder) {
        File apk;
        try { apk = file(uri); }
        catch (FileNotFoundException bad) { return null; }
        String[] columns = projection == null
            ? new String[] {OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE} : projection;
        MatrixCursor cursor = new MatrixCursor(columns, 1);
        Object[] values = new Object[columns.length];
        for (int i = 0; i < columns.length; i++) {
            if (OpenableColumns.DISPLAY_NAME.equals(columns[i])) values[i] = "Vyn-update.apk";
            else if (OpenableColumns.SIZE.equals(columns[i])) values[i] = apk.length();
        }
        cursor.addRow(values);
        return cursor;
    }

    @Override public Uri insert(Uri uri, ContentValues values) { throw new UnsupportedOperationException(); }
    @Override public int update(Uri uri, ContentValues values, String selection, String[] args) { throw new UnsupportedOperationException(); }
    @Override public int delete(Uri uri, String selection, String[] args) { throw new UnsupportedOperationException(); }
}
