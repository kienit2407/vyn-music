package dev.ytmrs.mobile;

import android.os.CancellationSignal;
import android.accounts.Account;
import android.content.Intent;
import com.google.android.gms.auth.api.identity.AuthorizationRequest;
import com.google.android.gms.auth.api.identity.AuthorizationResult;
import com.google.android.gms.auth.api.identity.Identity;
import com.google.android.gms.common.api.Scope;
import java.util.Collections;
import androidx.credentials.Credential;
import androidx.credentials.CredentialManager;
import androidx.credentials.CredentialManagerCallback;
import androidx.credentials.CustomCredential;
import androidx.credentials.GetCredentialRequest;
import androidx.credentials.GetCredentialResponse;
import androidx.credentials.ClearCredentialStateRequest;
import androidx.credentials.exceptions.GetCredentialException;
import androidx.credentials.exceptions.GetCredentialCancellationException;
import androidx.credentials.exceptions.ClearCredentialException;
import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption;
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential;

/** Credential Manager identifies the user. Authorization supplies a short-lived read or explicit write grant. */
public final class GoogleIdentity {
    public static final int ABI = 4;
    // Credential Manager expects the Web client audience. Android package/SHA registration is separate.
    private static final String WEB_CLIENT = BuildConfig.VYN_GOOGLE_WEB_CLIENT_ID;
    private static native void complete(long generation, String name, String email, String photo, String token, int status);

    private static final String READ = "https://www.googleapis.com/auth/youtube.readonly";
    private static final String WRITE = "https://www.googleapis.com/auth/youtube.force-ssl";
    private static String name, email, photo;
    private static long pending;
    private static int operation;

    private static void finish(long id, AuthorizationResult result, int status) {
        if (pending != id) return;
        pending = 0;
        boolean write = result != null && result.getGrantedScopes().contains(WRITE);
        boolean read = result != null && result.getGrantedScopes().contains(READ);
        String token = write || (operation != 5 && read) ? result.getAccessToken() : null;
        // Profile sign-in succeeded even if optional playlist consent was declined.
        complete(id, name, email, photo, token, operation == 1 ? 1 : status);
    }

    public static void consentResult(PlayerActivity activity, int resultCode, Intent data) {
        if (pending == 0) return;
        if (resultCode != android.app.Activity.RESULT_OK || data == null) {
            finish(pending, null, 0);
            return;
        }
        try {
            finish(pending, Identity.getAuthorizationClient(activity).getAuthorizationResultFromIntent(data), 1);
        } catch (Exception failure) {
            finish(pending, null, -1);
        }
    }

    private static void authorize(PlayerActivity activity, int op, long id) {
        pending = id;
        operation = op;
        try {
            AuthorizationRequest request = AuthorizationRequest.builder()
                .setAccount(new Account(email, "com.google"))
                .setRequestedScopes(Collections.singletonList(new Scope(op == 5 ? WRITE : READ))).build();
            Identity.getAuthorizationClient(activity).authorize(request)
                .addOnSuccessListener(grant -> {
                    if (pending != id) return;
                    if (!grant.hasResolution()) {
                        finish(id, grant, 1);
                    } else if (op == 4 || activity.isDestroyed()) {
                        finish(id, null, 0);
                    } else {
                        try {
                            activity.startIntentSenderForResult(grant.getPendingIntent().getIntentSender(),
                                PlayerActivity.YOUTUBE_CONSENT, null, 0, 0, 0);
                        } catch (Exception unavailable) { finish(id, null, -1); }
                    }
                }).addOnFailureListener(error -> finish(id, null, -1))
                  .addOnCanceledListener(() -> finish(id, null, 0));
        } catch (RuntimeException unavailable) { finish(id, null, -1); }
    }

    public static void start(PlayerActivity activity, int operation, long generation) {
        activity.runOnUiThread(() -> {
            if (activity.isDestroyed() || operation == 0) { complete(generation,null,null,null,null,0); return; }
            try {
                if (operation == 3 || operation == 4 || operation == 5) {
                    authorize(activity, operation, generation);
                    return;
                }
                CredentialManager manager = CredentialManager.create(activity);
                if (operation == 2) {
                    manager.clearCredentialStateAsync(new ClearCredentialStateRequest(), null,
                        activity::runOnUiThread, new CredentialManagerCallback<Void,ClearCredentialException>() {
                          @Override public void onResult(Void ignored) { name = email = photo = null; complete(generation,null,null,null,null,1); }
                          @Override public void onError(ClearCredentialException failed) { complete(generation,null,null,null,null,-1); }
                        });
                    return;
                }
                if (operation != 1) { complete(generation,null,null,null,null,-1); return; }
                GetCredentialRequest request = new GetCredentialRequest.Builder()
                    .addCredentialOption(new GetSignInWithGoogleOption.Builder(WEB_CLIENT).build()).build();
                manager.getCredentialAsync(activity, request, new CancellationSignal(), activity::runOnUiThread,
                    new CredentialManagerCallback<GetCredentialResponse,GetCredentialException>() {
                        @Override public void onResult(GetCredentialResponse result) {
                            Credential raw = result.getCredential();
                            if (!(raw instanceof CustomCredential) ||
                                !GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL.equals(raw.getType())) {
                                complete(generation,null,null,null,null,-1); return;
                            }
                            try {
                                GoogleIdTokenCredential identity = GoogleIdTokenCredential.createFrom(raw.getData());
                                name = identity.getDisplayName();
                                email = identity.getEmail();
                                android.net.Uri uri = identity.getProfilePictureUri();
                                photo = uri == null ? null : uri.toString();
                                authorize(activity, 1, generation);
                            } catch (Exception invalid) { complete(generation,null,null,null,null,-1); }
                        }
                        @Override public void onError(GetCredentialException error) {
                            complete(generation,null,null,null,null,error instanceof GetCredentialCancellationException ? 0 : -1);
                        }
                    });
            } catch (RuntimeException unavailable) { complete(generation,null,null,null,null,-1); }
        });
    }
}
