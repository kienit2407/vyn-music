package dev.ytmrs.mobile;

import android.content.Context;
import android.content.SharedPreferences;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.util.Arrays;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

// App-specific nonexportable AES key; only authenticated ciphertext reaches prefs.
// No plaintext record, OAuth state, or system logging.
final class LinkVault {
    private static final String ALIAS = "dev.ytmrs.mobile.vyn-link.v1";
    private static final String PREFS = "vyn-link-vault-v1";
    private static final int RECORD = 48, IV = 12, TAG = 16;

    private static boolean valid(String id) {
        return id != null && id.matches("[0-9a-f]{16}");
    }
    private static boolean valid(byte[] record) {
        if (record == null || record.length != RECORD) return false;
        for (int i = 0; i < 16; i++) {
            int c = record[i] & 255;
            if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'))) return false;
        }
        return true;
    }
    private static boolean unlocked(Context context) {
        android.os.UserManager user = context.getSystemService(android.os.UserManager.class);
        android.app.KeyguardManager lock = context.getSystemService(android.app.KeyguardManager.class);
        return user != null && lock != null && user.isUserUnlocked() && !lock.isDeviceLocked();
    }
    private static byte[] aad(String peer) {
        return (ALIAS + ":" + peer).getBytes(StandardCharsets.US_ASCII);
    }
    private static SharedPreferences prefs(Context context) {
        return context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }
    private static SecretKey key(boolean create) throws Exception {
        KeyStore store = KeyStore.getInstance("AndroidKeyStore");
        store.load(null);
        java.security.Key existing = store.getKey(ALIAS, null);
        if (existing instanceof SecretKey) return (SecretKey) existing;
        if (existing != null || !create) return null;
        KeyGenerator generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
        generator.init(new KeyGenParameterSpec.Builder(ALIAS,
                KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
            .setKeySize(256)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setRandomizedEncryptionRequired(true)
            .build());
        return generator.generateKey();
    }
    static synchronized boolean save(Context context, String peer, byte[] record) {
        try {
            if (!unlocked(context) || !valid(peer) || !valid(record)) return false;
            SecretKey k = key(true);
            if (k == null) return false;
            Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
            cipher.init(Cipher.ENCRYPT_MODE, k);
            cipher.updateAAD(aad(peer));
            byte[] iv = cipher.getIV();
            byte[] sealed = cipher.doFinal(record);
            if (iv.length != IV || sealed.length != RECORD + TAG) return false;
            byte[] blob = new byte[IV + RECORD + TAG];
            System.arraycopy(iv, 0, blob, 0, IV);
            System.arraycopy(sealed, 0, blob, IV, sealed.length);
            return prefs(context).edit().putString(peer, Base64.encodeToString(blob, Base64.NO_WRAP)).commit();
        } catch (Exception unavailable) {
            return false;
        } finally {
            if (record != null) Arrays.fill(record, (byte) 0);
        }
    }
    static synchronized byte[] load(Context context, String peer) {
        try {
            if (!unlocked(context) || !valid(peer)) return null;
            String encoded = prefs(context).getString(peer, null);
            if (encoded == null || encoded.length() > 128) return null;
            byte[] blob = Base64.decode(encoded, Base64.NO_WRAP);
            if (blob.length != IV + RECORD + TAG) return null;
            SecretKey k = key(false);
            if (k == null) return null;
            Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
            cipher.init(Cipher.DECRYPT_MODE, k, new GCMParameterSpec(TAG * 8, blob, 0, IV));
            cipher.updateAAD(aad(peer));
            byte[] record = cipher.doFinal(blob, IV, blob.length - IV);
            if (valid(record)) return record;
            Arrays.fill(record, (byte) 0);
            return null;
        } catch (Exception unavailable) {
            return null;
        }
    }
    static synchronized boolean remove(Context context, String peer) {
        try {
            return valid(peer) && prefs(context).edit().remove(peer).commit();
        } catch (Exception unavailable) {
            return false;
        }
    }
}
