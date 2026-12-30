#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <AVFoundation/AVFoundation.h>
#import <Network/Network.h>
#import <dlfcn.h>
#import <math.h>

// UIKit's link delegate is selected by the mobile Winit entry point. It does
// not own or replace Winit's window, notifications, text input, or event loop.
extern int vyn_receive_url(const unsigned char *bytes, size_t len);
extern void vyn_audio_interruption(int event);
extern void vyn_cover_background(int background);
extern void vyn_network_path(int status);
extern void vyn_system_text_scale(float ratio);
extern void vyn_system_reduce_motion(int enabled);

// Observe Apple's actual accessibility preference; no system setting is changed.
static id vynReduceMotionObserver;
static void VynPublishReduceMotion(void) {
    vyn_system_reduce_motion(UIAccessibilityIsReduceMotionEnabled() ? 1 : 0);
}
static void VynObserveReduceMotion(void) {
    if (!vynReduceMotionObserver) {
        vynReduceMotionObserver = [NSNotificationCenter.defaultCenter
            addObserverForName:UIAccessibilityReduceMotionStatusDidChangeNotification
                        object:nil queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *notification) {
            (void)notification;
            if (vynReduceMotionObserver) VynPublishReduceMotion();
        }];
    }
    VynPublishReduceMotion();
}
static void VynStopReduceMotion(void) {
    if (!vynReduceMotionObserver) return;
    [NSNotificationCenter.defaultCenter removeObserver:vynReduceMotionObserver];
    vynReduceMotionObserver = nil;
}

extern void vyn_screen_awake_state(uint64_t generation, int active);

// Main-queue lifecycle gate: stale queued Rust requests cannot wake a new foreground.
static uint64_t vynScreenAwakeGeneration;
static BOOL vynScreenAwakeActive;
static void VynScreenAwakeLifecycle(BOOL active) {
    vynScreenAwakeActive = active;
    ++vynScreenAwakeGeneration;
    if (!active) UIApplication.sharedApplication.idleTimerDisabled = NO;
    vyn_screen_awake_state(vynScreenAwakeGeneration, active ? 1 : 0);
}
void vyn_set_screen_awake(uint64_t generation, int on) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (generation != vynScreenAwakeGeneration) return;
        UIApplication *app = UIApplication.sharedApplication;
        app.idleTimerDisabled = on && vynScreenAwakeActive &&
            app.applicationState == UIApplicationStateActive;
    });
}


// Dynamic Type is independent of the display density and egui's saved zoom.
// Observe a body-style baseline using the current UIKit content-size trait;
// retain only the numeric ratio, without modifying any OS preference.
static id vynTextScaleObserver;
static float vynLastTextScale = 0.0f;
static void VynPublishTextScale(void) {
    UIContentSizeCategory category = UIApplication.sharedApplication.preferredContentSizeCategory;
    UITraitCollection *traits = category ?
        [UITraitCollection traitCollectionWithPreferredContentSizeCategory:category] : nil;
    CGFloat measured = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody]
        scaledValueForValue:17.0 compatibleWithTraitCollection:traits] / 17.0;
    float ratio = isfinite(measured) && measured > 0.0 ?
        fminf(4.0f, fmaxf(0.5f, (float)measured)) : 1.0f;
    if (fabsf(ratio - vynLastTextScale) >= 0.005f) {
        vynLastTextScale = ratio;
        vyn_system_text_scale(ratio);
    }
}
static void VynObserveTextScale(void) {
    if (!vynTextScaleObserver) {
        vynTextScaleObserver = [NSNotificationCenter.defaultCenter
            addObserverForName:UIContentSizeCategoryDidChangeNotification
                        object:nil queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *notification) {
            (void)notification;
            if (vynTextScaleObserver) VynPublishTextScale();
        }];
    }
    VynPublishTextScale();
}
static void VynStopTextScale(void) {
    if (!vynTextScaleObserver) return;
    [NSNotificationCenter.defaultCenter removeObserver:vynTextScaleObserver];
    vynTextScaleObserver = nil;
}

// Observe only the OS's default path, never probe a service. Main queue
// serialization and a generation guard reject notifications from cancelled monitors.
static nw_path_monitor_t vynNetworkMonitor;
static uint64_t vynNetworkGeneration;
static void VynStartNetworkMonitor(void) {
    if (vynNetworkMonitor) return;
    vyn_network_path(0); // invalidate an in-flight pre-suspend snapshot
    nw_path_monitor_t monitor = nw_path_monitor_create();
    if (!monitor) return;
    vynNetworkMonitor = monitor;
    uint64_t generation = ++vynNetworkGeneration;
    __block int last = -1;
    nw_path_monitor_set_queue(monitor, dispatch_get_main_queue());
    nw_path_monitor_set_update_handler(monitor, ^(nw_path_t path) {
        if (!vynNetworkMonitor || generation != vynNetworkGeneration) return;
        nw_path_status_t status = nw_path_get_status(path);
        // Satisfiable means a connection attempt can establish a route, not
        // necessarily disconnected. Unknown avoids false offline notifications.
        int next = status == nw_path_status_satisfied ? 2 :
                   status == nw_path_status_unsatisfied ? 1 : 0;
        if (next != last) { last = next; vyn_network_path(next); }
    });
    nw_path_monitor_start(monitor);
}
static void VynStopNetworkMonitor(void) {
    nw_path_monitor_t monitor = vynNetworkMonitor;
    vynNetworkMonitor = nil;
    ++vynNetworkGeneration;
    if (monitor) nw_path_monitor_cancel(monitor);
    vyn_network_path(0);
}

// Optional SDK framework is packaged and signed separately. Base builds have
// neither the configured client nor the framework, and never open OAuth URLs.
typedef void (*VynGoogleResult)(uint64_t, const char *, const char *, const char *, const char *, int);
typedef void (*VynGoogleStart)(int, UIViewController *, uint64_t, VynGoogleResult);
typedef BOOL (*VynGoogleURL)(NSURL *);
static VynGoogleStart googleStart;
static VynGoogleURL googleURL;
int ytm_google_available(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *client = [NSBundle.mainBundle objectForInfoDictionaryKey:@"GIDClientID"];
        if (!client) return; // expected for the dependency-free base build
        NSPredicate *validClient = [NSPredicate predicateWithFormat:@"SELF MATCHES %@", @"[0-9]+-[A-Za-z0-9_-]+[.]apps[.]googleusercontent[.]com"];
        if (![client isKindOfClass:NSString.class] || ![validClient evaluateWithObject:client]) {
            NSLog(@"Vyn Google SDK unavailable: client configuration mismatch");
            return;
        }
        NSString *path = [NSBundle.mainBundle.privateFrameworksPath stringByAppendingPathComponent:
                          @"VynGoogleIdentity.framework/VynGoogleIdentity"];
        void *sdk = path ? dlopen(path.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL) : NULL;
        if (!sdk) {
            NSLog(@"Vyn Google SDK unavailable: embedded framework load failed");
            return;
        }
        googleStart = (VynGoogleStart)dlsym(sdk, "vyn_google_start_v4");
        googleURL = (VynGoogleURL)dlsym(sdk, "vyn_google_handle_url");
        if (!googleStart || !googleURL) NSLog(@"Vyn Google SDK unavailable: wrapper ABI v4 mismatch");
    });
    return googleStart && googleURL;
}
int ytm_google_start(int op, uint64_t generation, VynGoogleResult done) {
    if (!ytm_google_available() || !done || op < 0 || op > 5) return 0;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *root = nil;
        if (op == 1 || op == 3 || op == 5) {
            root = UIApplication.sharedApplication.keyWindow.rootViewController;
            if (!root || root.presentedViewController) {
                done(generation, NULL, NULL, NULL, NULL, -1);
                return;
            }
        }
        googleStart(op, root, generation, done);
    });
    return 1;
}
static BOOL VynDeliverGoogleURL(NSURL *url) {
    NSString *client = [NSBundle.mainBundle objectForInfoDictionaryKey:@"GIDClientID"];
    if (![client isKindOfClass:NSString.class] || ![client hasSuffix:@".apps.googleusercontent.com"]) return NO;
    NSArray<NSString *> *parts = [[client componentsSeparatedByString:@"."] reverseObjectEnumerator].allObjects;
    if (![url.scheme isEqualToString:[parts componentsJoinedByString:@"."]]) return NO;
    return ytm_google_available() && googleURL(url);
}

static BOOL VynDeliverRoute(NSURL *url) {
    if (!url || ![url.scheme isEqualToString:@"vyn"]) return NO;
    NSData *data = [url.absoluteString dataUsingEncoding:NSUTF8StringEncoding];
    if (!data.length || data.length > 64) return NO;
    return vyn_receive_url(data.bytes, data.length) != 0;
}

@interface VynApplicationDelegate : UIResponder <UIApplicationDelegate>
@end

@implementation VynApplicationDelegate
- (void)applicationDidBecomeActive:(UIApplication *)application {
    (void)application;
    VynScreenAwakeLifecycle(YES);
}
- (void)applicationWillResignActive:(UIApplication *)application {
    (void)application;
    VynScreenAwakeLifecycle(NO);
}
- (void)applicationWillTerminate:(UIApplication *)application {
    (void)application;
    VynScreenAwakeLifecycle(NO);
}
// Actual app backgrounding, not focus loss (system sheets and brief interruptions).
- (void)applicationDidEnterBackground:(UIApplication *)application {
    (void)application;
    VynScreenAwakeLifecycle(NO);
    vyn_cover_background(1);
    VynStopNetworkMonitor();
    VynStopTextScale();
    VynStopReduceMotion();
}
- (void)applicationWillEnterForeground:(UIApplication *)application {
    (void)application;
    vyn_cover_background(0);
    VynStartNetworkMonitor();
    VynObserveTextScale();
    VynObserveReduceMotion();
}
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    (void)application;
    NSURL *url = options[UIApplicationLaunchOptionsURLKey];
    if (!VynDeliverGoogleURL(url)) VynDeliverRoute(url);
    VynStartNetworkMonitor();
    VynObserveTextScale();
    VynObserveReduceMotion();
    return YES;
}

- (BOOL)application:(UIApplication *)application openURL:(NSURL *)url
            options:(NSDictionary<UIApplicationOpenURLOptionsKey, id> *)options {
    (void)application; (void)options;
    return VynDeliverGoogleURL(url) || VynDeliverRoute(url);
}
@end

typedef void (*Completion)(int);
@interface YTMDocument : NSObject <UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate>
@property(nonatomic, copy) NSString *path;
@property(nonatomic) Completion done;
@property(nonatomic) NSUInteger limit;
@property(nonatomic) BOOL audio;
@end

static YTMDocument *pending;

@implementation YTMDocument
- (void)finish:(int)result {
    if (pending != self) return;
    Completion done = self.done;
    pending = nil;
    done(result);
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    [self finish:0];
}
- (void)presentationControllerDidDismiss:(UIPresentationController *)controller {
    [self finish:0];
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (!urls.count) { [self finish:-1]; return; }
    if (!self.limit) { [self finish:1]; return; }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        BOOL copied = YES;
        for (NSUInteger i = 0; i < urls.count && copied; ++i) {
            @autoreleasepool { copied = [self copyURL:urls[i] index:i]; }
        }
        dispatch_async(dispatch_get_main_queue(), ^{ [self finish:copied ? 1 : -1]; });
    });
}
- (BOOL)copyURL:(NSURL *)source index:(NSUInteger)index {
    NSString *path = self.path;
    NSFileManager *manager = NSFileManager.defaultManager;
    if (self.audio) {
        NSString *name = source.lastPathComponent;
        if (!name.length || [name containsString:@"/"] || [name isEqual:@"."] || [name isEqual:@".."]) return NO;
        path = [path stringByAppendingPathComponent:@(index).stringValue];
        if (![manager createDirectoryAtPath:path withIntermediateDirectories:NO attributes:nil error:nil]) return NO;
        path = [path stringByAppendingPathComponent:name];
    }
    BOOL scoped = [source startAccessingSecurityScopedResource];
    __block BOOL copied = NO;
    NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
    [coordinator coordinateReadingItemAtURL:source options:0 error:nil byAccessor:^(NSURL *url) {
        NSFileHandle *input = [NSFileHandle fileHandleForReadingFromURL:url error:nil];
        if (!input || ![manager createFileAtPath:path contents:nil attributes:nil]) return;
        NSFileHandle *output = [NSFileHandle fileHandleForWritingAtPath:path];
        if (!output) return;
        NSUInteger remaining = self.limit;
        while (YES) {
            @autoreleasepool {
                NSError *error = nil;
                NSData *chunk = [input readDataUpToLength:65536 error:&error];
                if (error || chunk.length > remaining) break;
                if (!chunk.length) { copied = YES; break; }
                if (![output writeData:chunk error:&error]) break;
                remaining -= chunk.length;
            }
        }
        [input closeAndReturnError:nil];
        if (![output closeAndReturnError:nil]) copied = NO;
    }];
    if (scoped) [source stopAccessingSecurityScopedResource];
    return copied;
}
@end

void ytm_document(const char *type, const char *file, Completion done) {
    NSString *kind = @(type), *path = @(file);
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *root = UIApplication.sharedApplication.keyWindow.rootViewController;
        if (!root || root.presentedViewController || pending) { done(-1); return; }
        pending = [YTMDocument new];
        pending.path = path;
        pending.done = done;
        UIDocumentPickerViewController *picker;
        if ([kind isEqualToString:@"export"]) {
            picker = [[UIDocumentPickerViewController alloc] initForExportingURLs:@[[NSURL fileURLWithPath:path]] asCopy:YES];
        } else {
            BOOL image = [kind isEqualToString:@"picture"];
            BOOL settings = [kind isEqualToString:@"settings"];
            BOOL multipleAudio = [kind isEqualToString:@"audio"];
            pending.audio = multipleAudio || [kind isEqualToString:@"audio-single"];
            pending.limit = (pending.audio ? 300 : image ? 24 : settings ? 1 : 2) * 1024 * 1024;
            NSArray *types = pending.audio ? @[UTTypeAudio] : image ? @[UTTypeImage] : settings ? @[UTTypeJSON] : @[UTTypePlainText, [UTType typeWithFilenameExtension:@"lrc"]];
            picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:types asCopy:NO];
            picker.allowsMultipleSelection = multipleAudio;
        }
        picker.delegate = pending;
        picker.presentationController.delegate = pending;
        [root presentViewController:picker animated:YES completion:nil];
    });
}

void ytm_audio_session(void) {
    // Retain the ObjC class when the static bridge is dead-stripped.
    (void)[VynApplicationDelegate class];
    AVAudioSession *session = AVAudioSession.sharedInstance;
    NSError *error = nil;
    if (![session setCategory:AVAudioSessionCategoryPlayback error:&error]) {
        NSLog(@"Vyn audio session category failed: %@", error);
    }
    [NSNotificationCenter.defaultCenter
        addObserverForName:AVAudioSessionInterruptionNotification
                    object:session queue:nil usingBlock:^(NSNotification *note) {
        NSNumber *type = note.userInfo[AVAudioSessionInterruptionTypeKey];
        if (!type) return;
        if (type.unsignedIntegerValue == AVAudioSessionInterruptionTypeBegan) {
            vyn_audio_interruption(1);
        } else if (type.unsignedIntegerValue == AVAudioSessionInterruptionTypeEnded) {
            NSUInteger options = [note.userInfo[AVAudioSessionInterruptionOptionKey] unsignedIntegerValue];
            vyn_audio_interruption((options & AVAudioSessionInterruptionOptionShouldResume) ? 2 : 3);
        }
    }];
}

// Only called by the audio thread when playback is explicitly requested again
// (or iOS permits resuming a song that was already playing).
int ytm_audio_session_reactivate(void) {
    NSError *error = nil;
    BOOL ok = [AVAudioSession.sharedInstance setActive:YES error:&error];
    if (!ok) NSLog(@"Vyn audio session reactivation failed: %@", error);
    return ok ? 1 : 0;
}

void ytm_seek_haptic(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIImpactFeedbackGenerator *feedback =
            [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        [feedback impactOccurred];
    });
}

void ytm_open_link(const char *url) {
    NSURL *link = [NSURL URLWithString:@(url)];
    if (!link) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [UIApplication.sharedApplication openURL:link options:@{} completionHandler:nil];
    });
}

// Called only after the user chooses Update; SideStore owns any installation.
void vyn_open_sidestore_update(const char *primary, const char *fallback) {
    NSURL *target = [NSURL URLWithString:@(primary)];
    NSURL *web = [NSURL URLWithString:@(fallback)];
    if (!target || !web) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [UIApplication.sharedApplication openURL:target options:@{} completionHandler:^(BOOL ok) {
            if (!ok) [UIApplication.sharedApplication openURL:web options:@{} completionHandler:nil];
        }];
    });
}

typedef void (*VynMicrophoneCompletion)(uint64_t generation, int allowed);

// A system permission sheet is shown only for the undetermined state. A
// previously denied grant cannot be re-prompted: offer Settings on this tap,
// but never change permission or leave the app without the user's choice.
static void VynMicrophoneDenied(uint64_t generation, VynMicrophoneCompletion done,
                                NSString *title, NSString *message,
                                NSString *settings, NSString *cancel) {
    UIViewController *root = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (scene.activationState == UISceneActivationStateForegroundActive
            && [scene isKindOfClass:UIWindowScene.class]) {
            root = ((UIWindowScene *)scene).keyWindow.rootViewController;
            if (root) break;
        }
    }
    if (!root || root.presentedViewController) { done(generation, 0); return; }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
        message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:cancel style:UIAlertActionStyleCancel
        handler:^(__unused UIAlertAction *action) { done(generation, 0); }]];
    [alert addAction:[UIAlertAction actionWithTitle:settings style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *action) {
            done(generation, 0); // still denied; retry requires another explicit tap
            NSURL *url = [NSURL URLWithString:UIApplicationOpenSettingsURLString];
            if (url) [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
        }]];
    [root presentViewController:alert animated:YES completion:nil];
}

void ytm_microphone(uint64_t generation, VynMicrophoneCompletion done,
                    const char *title, const char *message, const char *settings, const char *cancel) {
    if (!done) return;
    // Copy Rust-owned strings synchronously; the queued blocks outlive the FFI call.
    NSString *alertTitle = @(title), *alertMessage = @(message);
    NSString *settingsTitle = @(settings), *cancelTitle = @(cancel);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
            NSLog(@"Vyn recognize microphone stage=permission foreground=inactive");
            done(generation, 0);
            return;
        }
        switch (AVAudioApplication.sharedInstance.recordPermission) {
            case AVAudioApplicationRecordPermissionGranted:
                NSLog(@"Vyn recognize microphone stage=permission state=granted");
                done(generation, 1);
                break;
            case AVAudioApplicationRecordPermissionDenied:
                NSLog(@"Vyn recognize microphone stage=permission state=denied");
                VynMicrophoneDenied(generation, done, alertTitle, alertMessage, settingsTitle, cancelTitle);
                break;
            case AVAudioApplicationRecordPermissionUndetermined:
                NSLog(@"Vyn recognize microphone stage=permission state=undetermined");
                [AVAudioApplication requestRecordPermissionWithCompletionHandler:^(BOOL allowed) {
                    NSLog(@"Vyn recognize microphone stage=permission result=%d", allowed ? 1 : 0);
                    done(generation, allowed ? 1 : 0);
                }];
                break;
            default:
                done(generation, 0);
                break;
        }
    });
}

// UIWindow key focus and UIApplication foreground are different on iOS
// (Winit's Resumed event need not restore WindowEvent::Focused).
// Called from eframe's main-thread raw input hook, never from the callback.
int ytm_microphone_foreground(void) {
    if (![NSThread isMainThread]) return 0;
    return UIApplication.sharedApplication.applicationState == UIApplicationStateActive ? 1 : 0;
}

// One recognition session is serialized by its Rust RAII guard. Keep the
// exact prior playback configuration and restore on every exit/failure.
static NSString *vynRecordingCategory;
static NSString *vynRecordingMode;
static AVAudioSessionCategoryOptions vynRecordingOptions;
static BOOL vynRecordingConfigured;
static id vynRecordingRouteObserver;
static NSTimeInterval vynRecordingRouteChangedAt;
// A category change is asynchronous. Wait for a short quiet period before
// creating a CPAL input unit whose route observer would see our own transition.
static const NSTimeInterval VynRecordingRouteQuiet = 0.18;

static void VynRestoreRecognitionSession(AVAudioSession *session) {
    if (!vynRecordingConfigured) return;
    if (vynRecordingRouteObserver) {
        [NSNotificationCenter.defaultCenter removeObserver:vynRecordingRouteObserver];
        vynRecordingRouteObserver = nil;
    }
    NSError *error = nil;
    if (![session setCategory:vynRecordingCategory mode:vynRecordingMode
                             options:vynRecordingOptions error:&error]) {
        NSLog(@"Vyn recognize microphone stage=restore code=%ld", (long)error.code);
        // Fail closed: leave a playback-only category if exact restoration
        // failed. Never deactivate an existing/resuming playback session.
        error = nil;
        if (![session setCategory:AVAudioSessionCategoryPlayback error:&error])
            NSLog(@"Vyn recognize microphone stage=restore-fallback code=%ld", (long)error.code);
    }
    vynRecordingConfigured = NO;
    vynRecordingCategory = nil;
    vynRecordingMode = nil;
}

static int VynRecordingOnMain(int enabled) {
    AVAudioSession *session = AVAudioSession.sharedInstance;
    if (!enabled) {
        VynRestoreRecognitionSession(session);
        return 1;
    }
    if (!ytm_microphone_foreground()) return -3;
    if (AVAudioApplication.sharedInstance.recordPermission != AVAudioApplicationRecordPermissionGranted) return -2;
    if (vynRecordingConfigured) return -3;
    vynRecordingCategory = [session.category copy];
    vynRecordingMode = [session.mode copy];
    vynRecordingOptions = session.categoryOptions;
    vynRecordingConfigured = YES;
    vynRecordingRouteChangedAt = NSProcessInfo.processInfo.systemUptime;
    vynRecordingRouteObserver = [NSNotificationCenter.defaultCenter
        addObserverForName:AVAudioSessionRouteChangeNotification object:session
        queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            if (vynRecordingConfigured)
                vynRecordingRouteChangedAt = NSProcessInfo.processInfo.systemUptime;
        }];
    NSError *error = nil;
    if (![session setCategory:AVAudioSessionCategoryPlayAndRecord
                         mode:AVAudioSessionModeDefault
                      options:AVAudioSessionCategoryOptionDefaultToSpeaker error:&error]) {
        NSLog(@"Vyn recognize microphone stage=category code=%ld", (long)error.code);
        VynRestoreRecognitionSession(session);
        return -3;
    }
    // CoreAudio input config reads hardware route values; activation is
    // required before those are reliable (especially cold/changed routes).
    error = nil;
    if (![session setActive:YES error:&error]) {
        NSLog(@"Vyn recognize microphone stage=activate code=%ld", (long)error.code);
        VynRestoreRecognitionSession(session);
        return -3;
    }
    // Hardware input/route fields may still be transient just after activation.
    // The cancellable Rust readiness loop checks them after the observed quiet period.
    vynRecordingRouteChangedAt = NSProcessInfo.processInfo.systemUptime;
    return 1;
}

int ytm_recording(int enabled) {
    if ([NSThread isMainThread]) return VynRecordingOnMain(enabled);
    // Permission/foreground and route setup are serialized with UIKit's
    // lifecycle. The capture worker never starts recording in background.
    __block int result = -3;
    dispatch_sync(dispatch_get_main_queue(), ^{ result = VynRecordingOnMain(enabled); });
    return result;
}

// A bounded rebuild is valid only inside the existing foreground recording
// transaction. This does not request permission, change route or activate it.
static int VynRecordingReadyOnMain(void) {
    if (!ytm_microphone_foreground() || !vynRecordingConfigured) return -3;
    if (AVAudioApplication.sharedInstance.recordPermission != AVAudioApplicationRecordPermissionGranted) return -2;
    AVAudioSession *session=AVAudioSession.sharedInstance;
    if (![session.category isEqualToString:AVAudioSessionCategoryPlayAndRecord]) return -3;
    if (NSProcessInfo.processInfo.systemUptime - vynRecordingRouteChangedAt < VynRecordingRouteQuiet) return 0;
    if (session.currentRoute.inputs.count == 0 || session.inputNumberOfChannels == 0
        || !isfinite(session.sampleRate) || session.sampleRate <= 0) return -1;
    return 1;
}
int ytm_recording_ready(void) {
    if ([NSThread isMainThread]) return VynRecordingReadyOnMain();
    __block int result=-3;
    dispatch_sync(dispatch_get_main_queue(), ^{ result=VynRecordingReadyOnMain(); });
    return result;
}

// Names are the desktop IDs, in exactly the same order as appicon::ALL.
static NSArray<NSString *> *YTMIconNames(void) {
    return @[@"vyn", @"classic", @"official", @"smilering", @"gear", @"wave",
             @"vinyl", @"lyrics", @"duet", @"kawarp", @"fluent",
             @"retro_disc", @"retro_tape", @"retro_meter"];
}
int ytm_current_icon(void) {
    if (![NSThread isMainThread]) return -1;
    NSString *name = UIApplication.sharedApplication.alternateIconName;
    if (!name) return 0;
    NSUInteger index = [YTMIconNames() indexOfObject:name];
    return index == NSNotFound ? -1 : (int)index;
}
void ytm_set_icon(int index, Completion done) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIApplication *app = UIApplication.sharedApplication;
        NSArray<NSString *> *names = YTMIconNames();
        if (index < 0 || (NSUInteger)index >= names.count) { done(-1); return; }
        if (ytm_current_icon() == index) { done(1); return; }
        if (!app.supportsAlternateIcons) { done(-1); return; }
        [app setAlternateIconName:index ? names[(NSUInteger)index] : nil
               completionHandler:^(NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (error) NSLog(@"Launcher icon change failed: %@", error.localizedDescription);
                done(!error && ytm_current_icon() == index ? 1 : -1);
            });
        }];
    });
}
