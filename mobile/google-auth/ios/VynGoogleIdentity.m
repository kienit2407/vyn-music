#import <UIKit/UIKit.h>
#import <GoogleSignIn/GoogleSignIn.h>
#include <stdint.h>

typedef void (*VynGoogleResult)(uint64_t, const char *, const char *, const char *, const char *, int);
static NSString *const readScope = @"https://www.googleapis.com/auth/youtube.readonly";
static NSString *const writeScope = @"https://www.googleapis.com/auth/youtube.force-ssl";

static void finish(uint64_t generation, VynGoogleResult done, GIDGoogleUser *user, NSError *error, BOOL write) {
    if (!user || error) {
        BOOL canceled = [error.domain isEqualToString:kGIDSignInErrorDomain] && error.code == kGIDSignInErrorCodeCanceled;
        done(generation, NULL, NULL, NULL, NULL, canceled ? 0 : -1);
        return;
    }
    BOOL hasWrite = [user.grantedScopes containsObject:writeScope];
    BOOL allowed = hasWrite || (!write && [user.grantedScopes containsObject:readScope]);
    NSString *token = allowed ? user.accessToken.tokenString : nil;
    done(generation, user.profile.name.UTF8String, user.profile.email.UTF8String,
         [user.profile imageURLWithDimension:160].absoluteString.UTF8String, token.UTF8String, 1);
}

// Only interactive sign-in and an explicit retry may present consent.
void vyn_google_start_v4(int op, UIViewController *controller, uint64_t generation, VynGoogleResult done) {
    GIDSignIn *sdk = GIDSignIn.sharedInstance;
    if (op == 0) {
        [sdk restorePreviousSignInWithCompletion:^(GIDGoogleUser *user, NSError *error) {
            if (!user || error) { done(generation, NULL, NULL, NULL, NULL, 0); return; }
            finish(generation, done, user, nil, NO);
        }];
    } else if (op == 1) {
        [sdk signInWithPresentingViewController:controller hint:nil additionalScopes:@[readScope]
            completion:^(GIDSignInResult *result, NSError *error) {
                finish(generation, done, result.user, error, NO);
            }];
    } else if (op == 2) {
        [sdk signOut];
        done(generation, NULL, NULL, NULL, NULL, 1);
    } else if (!sdk.currentUser) {
        done(generation, NULL, NULL, NULL, NULL, 0);
    } else if (op == 5 && ![sdk.currentUser.grantedScopes containsObject:writeScope]) {
        // Separate incremental consent, only after an explicit confirmed edit.
        [sdk.currentUser addScopes:@[writeScope] presentingViewController:controller
            completion:^(GIDSignInResult *result, NSError *error) {
                finish(generation, done, result.user, error, YES);
            }];
    } else if (op == 3 && ![sdk.currentUser.grantedScopes containsObject:readScope]
               && ![sdk.currentUser.grantedScopes containsObject:writeScope]) {
        [sdk.currentUser addScopes:@[readScope] presentingViewController:controller
            completion:^(GIDSignInResult *result, NSError *error) {
                finish(generation, done, result.user, error, NO);
            }];
    } else {
        [sdk.currentUser refreshTokensIfNeededWithCompletion:^(GIDGoogleUser *user, NSError *error) {
            finish(generation, done, user, error, op == 5);
        }];
    }
}
BOOL vyn_google_handle_url(NSURL *url) {
    NSString *client = [NSBundle.mainBundle objectForInfoDictionaryKey:@"GIDClientID"];
    if (![client isKindOfClass:NSString.class] || ![client hasSuffix:@".apps.googleusercontent.com"]) return NO;
    NSArray<NSString *> *parts = [[client componentsSeparatedByString:@"."] reverseObjectEnumerator].allObjects;
    if (![url.scheme isEqualToString:[parts componentsJoinedByString:@"."]]) return NO;
    return [GIDSignIn.sharedInstance handleURL:url];
}
