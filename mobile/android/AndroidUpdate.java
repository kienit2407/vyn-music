package dev.ytmrs.mobile;

import android.app.Activity;
import android.content.ClipData;
import android.content.ComponentName;
import android.content.Intent;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.content.pm.Signature;
import android.net.Uri;
import android.os.Build;
import android.os.Looper;
import android.provider.Settings;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.file.Files;
import java.security.MessageDigest;
import java.util.Locale;
import java.util.concurrent.FutureTask;
import java.util.concurrent.TimeUnit;

/** Handoff of the exact, already downloaded first-party release APK. */
final class AndroidUpdate {
    static final String MIME = "application/vnd.android.package-archive";
    // Public certificate fingerprint, never the private signing key.
    static final String RELEASE_CERT = "F5DE0DC977E51966970EE3711948387324F1DFB95F5A2E9A2A867FDE09B095B6";
    static final String SOURCE_NAME = "vyn-update.apk";
    static final String SOURCE_DIR = "vyn-updates";
    static final String HANDOFF_DIR = "vyn-update-handoff";
    static final long MAX_BYTES = 200L * 1024L * 1024L;

    private AndroidUpdate() {}

    static boolean digestValid(String sha) {
        return sha != null && sha.matches("[0-9a-fA-F]{64}");
    }

    static boolean versionValid(String version) {
        return version != null && version.length() <= 32
            && version.matches("(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)");
    }

    private static String hex(byte[] bytes) {
        StringBuilder b = new StringBuilder(bytes.length * 2);
        for (byte x : bytes) {
            b.append(Character.forDigit((x >>> 4) & 15, 16));
            b.append(Character.forDigit(x & 15, 16));
        }
        return b.toString();
    }

    private static int signatureFlags() {
        return Build.VERSION.SDK_INT >= 28
            ? PackageManager.GET_SIGNING_CERTIFICATES : PackageManager.GET_SIGNATURES;
    }

    private static long versionCode(PackageInfo info) {
        return Build.VERSION.SDK_INT >= 28 ? info.getLongVersionCode() : info.versionCode;
    }

    private static boolean matchesReleaseSigner(PackageInfo info) throws Exception {
        if (info == null) return false;
        Signature[] signatures;
        if (Build.VERSION.SDK_INT >= 28) {
            if (info.signingInfo == null || info.signingInfo.hasMultipleSigners()) return false;
            signatures = info.signingInfo.getApkContentsSigners();
        } else {
            signatures = info.signatures;
        }
        if (signatures == null || signatures.length != 1) return false;
        String actual = hex(MessageDigest.getInstance("SHA-256").digest(signatures[0].toByteArray()));
        return RELEASE_CERT.equalsIgnoreCase(actual);
    }

    // A child directory must be app-private, an ordinary directory, and not
    // redirect to another location. No external/shared storage is involved.
    static File safeDirectory(File cache, String name, boolean create) throws IOException {
        File root = cache.getCanonicalFile();
        File directory = new File(root, name);
        if (!directory.isDirectory() && create && !directory.mkdir() && !directory.isDirectory())
            throw new IOException("directory");
        if (!directory.isDirectory() || Files.isSymbolicLink(directory.toPath())
            || !directory.equals(directory.getCanonicalFile())) throw new IOException("directory");
        return directory;
    }

    static File ownedFile(File directory, String name) throws IOException {
        File result = new File(directory, name);
        if (!result.isFile() || Files.isSymbolicLink(result.toPath())
            || !result.equals(result.getCanonicalFile())
            || !directory.equals(result.getCanonicalFile().getParentFile()))
            throw new IOException("file");
        return result;
    }

    // Copy rather than grant access to the downloader's mutable path. Hash the
    // exact bytes that will be supplied to the OS installer. If a same-digest
    // staged file exists, do not overwrite a file another installer may hold.
    private static boolean copyChecked(File from, File to, String sha) throws Exception {
        MessageDigest hash = MessageDigest.getInstance("SHA-256");
        long total = 0;
        byte[] block = new byte[64 * 1024];
        try (FileInputStream in = new FileInputStream(from);
             FileOutputStream out = to == null ? null : new FileOutputStream(to)) {
            int count;
            while ((count = in.read(block)) != -1) {
                total += count;
                if (total > MAX_BYTES) return false;
                hash.update(block, 0, count);
                if (out != null) out.write(block, 0, count);
            }
            if (out != null) out.getFD().sync();
        }
        return total > 0 && sha.equalsIgnoreCase(hex(hash.digest()));
    }

    private static String onUi(Activity activity, Intent intent, String success) {
        FutureTask<String> action = new FutureTask<>(() -> {
            if (activity.isDestroyed() || activity.isFinishing()) return "error:activity";
            try {
                // Permit only a system handler; arbitrary apps must not get
                // the grant. The OS retains its own mandatory confirmation.
                PackageManager pm = activity.getPackageManager();
                int flags = PackageManager.MATCH_DEFAULT_ONLY | PackageManager.MATCH_SYSTEM_ONLY;
                java.util.List<ResolveInfo> handlers = pm.queryIntentActivities(intent, flags);
                ResolveInfo preferred = pm.resolveActivity(intent, flags);
                ResolveInfo resolve = null;
                if (preferred != null && preferred.activityInfo != null) {
                    for (ResolveInfo handler : handlers) {
                        if (handler.activityInfo != null
                            && preferred.activityInfo.packageName.equals(handler.activityInfo.packageName)
                            && preferred.activityInfo.name.equals(handler.activityInfo.name)) {
                            resolve = handler;
                            break;
                        }
                    }
                }
                // Do not launch a generic chooser (it might grant to an
                // unrelated app). A single system handler is unambiguous.
                if (resolve == null && handlers.size() == 1) resolve = handlers.get(0);
                if (resolve == null || resolve.activityInfo == null) return "error:no_installer";
                intent.setComponent(new ComponentName(resolve.activityInfo.packageName,
                    resolve.activityInfo.name));
                activity.startActivity(intent);
                return success;
            } catch (RuntimeException denied) {
                return "error:handoff";
            }
        });
        if (Looper.myLooper() == Looper.getMainLooper()) action.run();
        else activity.runOnUiThread(action);
        try {
            return action.get(4, TimeUnit.SECONDS);
        } catch (Exception late) {
            action.cancel(false); // An unstarted queued launch is canceled.
            return "error:handoff";
        }
    }

    static synchronized String open(Activity activity, String path, String sha, String version) {
        if (path == null || !digestValid(sha) || !versionValid(version)) return "error:input";
        sha = sha.toLowerCase(Locale.ROOT);
        File temporary = null;
        try {
            PackageManager pm = activity.getPackageManager();
            PackageInfo installed = pm.getPackageInfo(activity.getPackageName(), signatureFlags());
            if (!"dev.ytmrs.mobile".equals(activity.getPackageName())
                || !matchesReleaseSigner(installed)) return "error:signer";

            File sourceDir = safeDirectory(activity.getCacheDir(), SOURCE_DIR, false);
            File source = ownedFile(sourceDir, SOURCE_NAME);
            File provided = new File(path);
            if (Files.isSymbolicLink(provided.toPath())
                || !source.equals(provided.getCanonicalFile())
                || source.length() <= 0 || source.length() > MAX_BYTES)
                return "error:source";

            File stage = safeDirectory(activity.getCacheDir(), HANDOFF_DIR, true);
            File destination = new File(stage, sha + ".apk");
            File checked;
            if (destination.exists()) {
                checked = ownedFile(stage, sha + ".apk");
                if (!copyChecked(checked, null, sha)) return "error:digest";
            } else {
                // APK suffix is required by some platform archive parsers;
                // 'pending-' is not in the provider's grant-only syntax.
                temporary = File.createTempFile("pending-", ".apk", stage);
                if (!copyChecked(source, temporary, sha)) return "error:digest";
                checked = temporary;
            }
            PackageInfo archive = pm.getPackageArchiveInfo(checked.getAbsolutePath(), signatureFlags());
            if (archive == null || !activity.getPackageName().equals(archive.packageName)
                || !matchesReleaseSigner(archive)) return "error:signer";
            if (!version.equals(archive.versionName) || versionCode(archive) <= versionCode(installed))
                return "error:version";
            if (temporary != null) {
                // Only confirmed archives become grantable. Same-directory
                // rename is atomic; never overwrite a prior installer grant.
                if (destination.exists() || !temporary.renameTo(destination)) return "error:staging";
                temporary = null;
            }
            destination = ownedFile(stage, sha + ".apk");

            if (!pm.canRequestPackageInstalls()) {
                Intent settings = new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:" + activity.getPackageName()));
                // User explicitly pressed Install. Settings grants permission;
                // returning does not trigger installation automatically.
                return onUi(activity, settings, "permission_required");
            }

            Uri content = new Uri.Builder().scheme("content")
                .authority(activity.getPackageName() + ".updatefiles")
                .appendPath("apk").appendPath(sha + ".apk").build();
            Intent install = new Intent(Intent.ACTION_VIEW).setDataAndType(content, MIME)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            install.setClipData(ClipData.newRawUri("Vyn update", content));
            // This result says the system confirmation was opened, not that
            // the app is installed. User can cancel, and Android rechecks APK.
            return onUi(activity, install, "installer_opened");
        } catch (Exception invalid) {
            return "error:verification";
        } finally {
            // Only the temporary file created by this invocation, never the
            // downloaded original or a staged APK another installer may read.
            if (temporary != null) temporary.delete();
        }
    }
}
