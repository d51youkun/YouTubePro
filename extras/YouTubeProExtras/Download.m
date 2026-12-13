#import "Download.h"
#import <Foundation/Foundation.h>
#import <Photos/Photos.h>
#import <AVFoundation/AVFoundation.h>

// YouTubePro 1.2.0 download module.
//
// - Pure ObjC, -fobjc-arc, iOS 14+. No CydiaSubstrate / ElleKit, no
//   private headers, no swizzling needed: the two exported entry points
//   in Download.h are called from Pro.m / Tweak.m.
// - Frameworks: UIKit / Foundation / Photos / AVFoundation only.
// - Settings + job history live in the com.dvntm.ytlite suite so the
//   user's plist defaults keep working. Only job *metadata* is persisted
//   (title, quality, status, timestamps, audio file name, photo asset id);
//   in-flight tasks do not survive an app restart and are marked failed
//   (中断) on next launch.
// - Formats come from the InnerTube player API with an ANDROID client
//   context. Only formats that carry a plain `url` are used; ciphered
//   formats (signatureCipher / cipher, which would need signature
//   deciphering) are skipped. Only MP4 (avc1) video + M4A (mp4a) audio
//   are offered, because AVAssetExportSession cannot mux WebM/VP9/AV1
//   into an .mp4 that Photos accepts. In practice that usually caps
//   downloads at 1080p even when higher WebM-only renditions exist.

static NSString *const kYTProDLSuite = @"com.dvntm.ytlite";
static NSString *const kYTProDLJobsKey = @"ytproDownloadJobsV1";
static NSString *const kYTProDLJobsChanged = @"YTProDLJobsDidChangeNotification";
static const NSUInteger kYTProDLMaxHistory = 50;

// Job statuses (persisted as strings).
static NSString *const kYTProDLStatusPreparing  = @"preparing";
static NSString *const kYTProDLStatusDownloading = @"downloading";
static NSString *const kYTProDLStatusMuxing     = @"muxing";
static NSString *const kYTProDLStatusSaving     = @"saving";
static NSString *const kYTProDLStatusCompleted  = @"completed";
static NSString *const kYTProDLStatusFailed     = @"failed";
static NSString *const kYTProDLStatusCancelled  = @"cancelled";

static NSUserDefaults *YTProDLDefaults(void) {
    return [[NSUserDefaults alloc] initWithSuiteName:kYTProDLSuite];
}

#pragma mark - Small helpers

static NSString *YTProDLStringValue(id value) {
    return ([value isKindOfClass:[NSString class]] &&
            [(NSString *)value length] > 0) ? (NSString *)value : nil;
}

static NSNumber *YTProDLNumberValue(id value) {
    if ([value isKindOfClass:[NSNumber class]]) return (NSNumber *)value;
    if ([value isKindOfClass:[NSString class]]) {
        long long n = [(NSString *)value longLongValue];
        return n != 0 ? @(n) : nil;
    }
    return nil;
}

static NSString *YTProDLByteString(long long bytes) {
    if (bytes <= 0) return @"";
    static NSByteCountFormatter *formatter = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        formatter = [[NSByteCountFormatter alloc] init];
        formatter.countStyle = NSByteCountFormatterCountStyleFile;
        formatter.allowedUnits = NSByteCountFormatterUseMB |
                                 NSByteCountFormatterUseGB |
                                 NSByteCountFormatterUseKB;
    });
    return [formatter stringFromByteCount:bytes];
}

static NSString *YTProDLSanitizedFileName(NSString *name) {
    NSString *result = name.length > 0 ? name : @"video";
    NSCharacterSet *bad = [NSCharacterSet
        characterSetWithCharactersInString:@"/\\:*?\"<>|\n\r\t"];
    result = [[result componentsSeparatedByCharactersInSet:bad]
        componentsJoinedByString:@" "];
    result = [result stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (result.length == 0) result = @"video";
    if (result.length > 80) result = [result substringToIndex:80];
    return result;
}

static UIViewController *YTProDLTopViewController(UIViewController *from) {
    @try {
        UIViewController *vc = from;
        if (!vc) {
            UIWindow *window = nil;
            for (UIScene *scene in
                 UIApplication.sharedApplication.connectedScenes) {
                if (![scene isKindOfClass:[UIWindowScene class]]) continue;
                for (UIWindow *w in [(UIWindowScene *)scene windows]) {
                    if (w.isKeyWindow) { window = w; break; }
                    if (!window && !w.hidden) window = w;
                }
                if (window.isKeyWindow) break;
            }
            vc = window.rootViewController;
        }
        while (vc.presentedViewController) vc = vc.presentedViewController;
        return vc;
    } @catch (__unused NSException *e) {
        return from;
    }
}

static void YTProDLShowAlertAttempt(NSString *title, NSString *message,
                                    UIViewController *from, NSInteger attempt) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            UIViewController *top = YTProDLTopViewController(from);
            if (!top) return;
            if ([top isKindOfClass:[UIAlertController class]]) {
                // Something (alert / action sheet) is already up; retry
                // briefly instead of stacking presentations.
                if (attempt < 3) {
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                                 (int64_t)(0.7 * NSEC_PER_SEC)),
                                   dispatch_get_main_queue(), ^{
                        YTProDLShowAlertAttempt(title, message, from,
                                                attempt + 1);
                    });
                }
                return;
            }
            UIAlertController *alert = [UIAlertController
                alertControllerWithTitle:title message:message
                          preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"OK"
                                                      style:UIAlertActionStyleDefault
                                                    handler:nil]];
            [top presentViewController:alert animated:YES completion:nil];
        } @catch (__unused NSException *e) {}
    });
}

static void YTProDLShowAlert(NSString *title, NSString *message,
                             UIViewController *from) {
    YTProDLShowAlertAttempt(title, message, from, 0);
}

#pragma mark - Job model

@class YTProDLPart;

@interface YTProDLManagerViewController : UITableViewController
@end

@interface YTProDLJob : NSObject
@property (nonatomic, copy) NSString *jobID;
@property (nonatomic, copy) NSString *videoID;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *qualityLabel; // e.g. 1080p / 音声のみ（m4a）
@property (nonatomic, copy) NSString *kind;         // @"video" | @"audio"
@property (nonatomic, copy) NSString *status;
@property (nonatomic, assign) double progress;      // 0..1, -1 = unknown
@property (nonatomic, strong) NSDate *createdAt;
@property (nonatomic, strong) NSDate *finishedAt;
@property (nonatomic, copy) NSString *errorMessage;
@property (nonatomic, copy) NSString *outputFileName;   // audio only, in Documents
@property (nonatomic, copy) NSString *photoLocalIdentifier;
// Runtime only (never persisted):
@property (nonatomic, strong) NSMutableArray<YTProDLPart *> *parts;
@property (nonatomic, strong) AVAssetExportSession *exportSession;
@property (nonatomic, strong) NSTimer *exportProgressTimer;
@property (nonatomic, assign) BOOL cancelled;
@property (nonatomic, assign) NSInteger lastNotifiedPercent;
@property (nonatomic, strong) NSDate *lastNotifiedAt;
- (BOOL)isTerminal;
- (BOOL)isCancellable;
- (NSDictionary *)dictionaryRepresentation;
- (instancetype)initWithDictionary:(NSDictionary *)dict;
@end

@implementation YTProDLJob

- (instancetype)init {
    self = [super init];
    if (self) {
        _jobID = NSUUID.UUID.UUIDString;
        _status = kYTProDLStatusPreparing;
        _progress = 0;
        _createdAt = [NSDate date];
        _parts = [NSMutableArray array];
        _lastNotifiedPercent = -1;
    }
    return self;
}

- (BOOL)isTerminal {
    return [self.status isEqualToString:kYTProDLStatusCompleted] ||
           [self.status isEqualToString:kYTProDLStatusFailed] ||
           [self.status isEqualToString:kYTProDLStatusCancelled];
}

- (BOOL)isCancellable {
    return !self.isTerminal;
}

- (NSDictionary *)dictionaryRepresentation {
    NSMutableDictionary *dict = [NSMutableDictionary dictionary];
    dict[@"jobID"] = self.jobID ?: @"";
    dict[@"videoID"] = self.videoID ?: @"";
    dict[@"title"] = self.title ?: @"";
    dict[@"qualityLabel"] = self.qualityLabel ?: @"";
    dict[@"kind"] = self.kind ?: @"video";
    dict[@"status"] = self.status ?: kYTProDLStatusFailed;
    dict[@"progress"] = @(self.progress);
    dict[@"createdAt"] = @([self.createdAt timeIntervalSince1970]);
    if (self.finishedAt)
        dict[@"finishedAt"] = @([self.finishedAt timeIntervalSince1970]);
    if (self.errorMessage) dict[@"errorMessage"] = self.errorMessage;
    if (self.outputFileName) dict[@"outputFileName"] = self.outputFileName;
    if (self.photoLocalIdentifier)
        dict[@"photoLocalIdentifier"] = self.photoLocalIdentifier;
    return dict;
}

- (instancetype)initWithDictionary:(NSDictionary *)dict {
    self = [self init];
    if (self && [dict isKindOfClass:[NSDictionary class]]) {
        _jobID = YTProDLStringValue(dict[@"jobID"]) ?: _jobID;
        _videoID = YTProDLStringValue(dict[@"videoID"]) ?: @"";
        _title = YTProDLStringValue(dict[@"title"]) ?: _videoID;
        _qualityLabel = YTProDLStringValue(dict[@"qualityLabel"]) ?: @"";
        _kind = YTProDLStringValue(dict[@"kind"]) ?: @"video";
        _status = YTProDLStringValue(dict[@"status"]) ?: kYTProDLStatusFailed;
        NSNumber *progress = YTProDLNumberValue(dict[@"progress"]);
        _progress = progress ? progress.doubleValue : 0;
        NSNumber *created = YTProDLNumberValue(dict[@"createdAt"]);
        if (created)
            _createdAt = [NSDate dateWithTimeIntervalSince1970:created.doubleValue];
        NSNumber *finished = YTProDLNumberValue(dict[@"finishedAt"]);
        if (finished)
            _finishedAt = [NSDate dateWithTimeIntervalSince1970:finished.doubleValue];
        _errorMessage = YTProDLStringValue(dict[@"errorMessage"]);
        _outputFileName = YTProDLStringValue(dict[@"outputFileName"]);
        _photoLocalIdentifier = YTProDLStringValue(dict[@"photoLocalIdentifier"]);
    }
    return self;
}

@end

#pragma mark - Download part (runtime only)

@interface YTProDLPart : NSObject
@property (nonatomic, weak) YTProDLJob *job;
@property (nonatomic, copy) NSString *role; // @"video" | @"audio" | @"muxed"
@property (nonatomic, copy) NSString *urlString;
@property (nonatomic, copy) NSString *tempPath;
@property (nonatomic, assign) long long expectedBytes;
@property (nonatomic, assign) long long downloadedBytes;
@property (nonatomic, assign) BOOL finished;
@property (nonatomic, copy) NSString *failureMessage;
@property (nonatomic, strong) NSURLSessionDownloadTask *task;
@end

@implementation YTProDLPart
@end

static NSString *YTProDLStatusText(YTProDLJob *job) {
    NSString *status = job.status ?: @"";
    if ([status isEqualToString:kYTProDLStatusPreparing]) return @"準備中…";
    if ([status isEqualToString:kYTProDLStatusDownloading]) {
        long long downloaded = 0;
        for (YTProDLPart *part in job.parts)
            downloaded += part.downloadedBytes;
        if (job.progress >= 0) {
            return [NSString stringWithFormat:@"ダウンロード中… %d%%",
                    (int)lround(job.progress * 100.0)];
        }
        NSString *size = YTProDLByteString(downloaded);
        return size.length > 0
            ? [NSString stringWithFormat:@"ダウンロード中… %@", size]
            : @"ダウンロード中…";
    }
    if ([status isEqualToString:kYTProDLStatusMuxing]) {
        return job.progress >= 0
            ? [NSString stringWithFormat:@"映像と音声を結合中… %d%%",
               (int)lround(job.progress * 100.0)]
            : @"映像と音声を結合中…";
    }
    if ([status isEqualToString:kYTProDLStatusSaving])
        return @"写真アプリに保存中…";
    if ([status isEqualToString:kYTProDLStatusCompleted]) {
        return [job.kind isEqualToString:@"audio"]
            ? @"完了（本体に保存済み）"
            : @"完了（写真アプリに保存済み）";
    }
    if ([status isEqualToString:kYTProDLStatusCancelled])
        return @"キャンセル済み";
    if ([status isEqualToString:kYTProDLStatusFailed]) {
        return job.errorMessage.length > 0
            ? [NSString stringWithFormat:@"失敗：%@", job.errorMessage]
            : @"失敗";
    }
    return status;
}

#pragma mark - Manager

// A "choice" dictionary built by the format picker:
//   kind: @"video" | @"audio", qualityLabel: NSString,
//   parts: @[ @{role, url, expectedBytes} ]  (1 part = muxed or audio,
//                                             2 parts = video + audio)
@interface YTProDLManager : NSObject <NSURLSessionDownloadDelegate>
@property (nonatomic, weak) YTProDLManagerViewController *managerViewController;
+ (instancetype)sharedManager;
- (NSArray<YTProDLJob *> *)jobsSnapshot; // newest first
- (YTProDLJob *)startJobWithVideoID:(NSString *)videoID
                              title:(NSString *)title
                             choice:(NSDictionary *)choice;
- (void)cancelJob:(YTProDLJob *)job;
- (void)deleteJob:(YTProDLJob *)job;
- (NSURL *)audioFileURLForJob:(YTProDLJob *)job;
@end

static void YTProDLShareAudioJob(YTProDLJob *job, UIViewController *from);

@implementation YTProDLManager {
    NSMutableArray<YTProDLJob *> *_jobs;              // newest first
    NSMutableDictionary<NSString *, YTProDLJob *> *_activeJobs;
    NSMutableDictionary<NSNumber *, YTProDLPart *> *_partsByTaskID;
    NSURLSession *_session;
    UIBackgroundTaskIdentifier _backgroundTaskID;
}

+ (instancetype)sharedManager {
    static YTProDLManager *manager = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ manager = [[YTProDLManager alloc] init]; });
    return manager;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _jobs = [NSMutableArray array];
        _activeJobs = [NSMutableDictionary dictionary];
        _partsByTaskID = [NSMutableDictionary dictionary];
        _backgroundTaskID = UIBackgroundTaskInvalid;
        [self loadPersistedJobs];

        // A background NSURLSessionConfiguration is deliberately NOT used:
        // it requires the host app's delegate to forward
        // handleEventsForBackgroundURLSession, which YouTube will not do
        // for this tweak, so transfers would stall. A default session plus
        // a UIApplication background-task assertion keeps downloads alive
        // for a while after the app is backgrounded ("background-safe-ish";
        // iOS may still suspend a long download, which then resumes when
        // the app returns to the foreground).
        NSURLSessionConfiguration *config =
            [NSURLSessionConfiguration defaultSessionConfiguration];
        config.timeoutIntervalForRequest = 60;
        config.timeoutIntervalForResource = 60 * 60 * 6;
        config.HTTPMaximumConnectionsPerHost = 4;
        config.allowsCellularAccess = YES;
        NSOperationQueue *queue = [[NSOperationQueue alloc] init];
        queue.maxConcurrentOperationCount = 1;
        queue.name = @"YTProDLSessionQueue";
        _session = [NSURLSession sessionWithConfiguration:config
                                                 delegate:self
                                            delegateQueue:queue];
    }
    return self;
}

#pragma mark Persistence

- (void)loadPersistedJobs {
    @try {
        NSArray *stored = [YTProDLDefaults() arrayForKey:kYTProDLJobsKey];
        BOOL changed = NO;
        for (id entry in stored) {
            if (![entry isKindOfClass:[NSDictionary class]]) continue;
            YTProDLJob *job = [[YTProDLJob alloc]
                initWithDictionary:(NSDictionary *)entry];
            if (!job.isTerminal) {
                // Tasks do not survive relaunch; surface that honestly
                // instead of showing a job stuck at e.g. 42%.
                job.status = kYTProDLStatusFailed;
                job.errorMessage = @"アプリ終了のため中断されました";
                job.finishedAt = job.finishedAt ?: [NSDate date];
                changed = YES;
            }
            [_jobs addObject:job];
        }
        if (changed) [self persistJobs];
    } @catch (__unused NSException *e) {}
}

- (void)persistJobs {
    @try {
        // Trim oldest finished history; never drop an active job.
        while (_jobs.count > kYTProDLMaxHistory) {
            YTProDLJob *oldestTerminal = nil;
            for (YTProDLJob *job in [_jobs reverseObjectEnumerator]) {
                if (job.isTerminal) { oldestTerminal = job; break; }
            }
            if (!oldestTerminal) break;
            [_jobs removeObject:oldestTerminal];
        }
        NSMutableArray *stored = [NSMutableArray arrayWithCapacity:_jobs.count];
        for (YTProDLJob *job in _jobs)
            [stored addObject:job.dictionaryRepresentation];
        NSUserDefaults *defaults = YTProDLDefaults();
        [defaults setObject:stored forKey:kYTProDLJobsKey];
        [defaults synchronize];
    } @catch (__unused NSException *e) {}
}

- (void)notifyJobsChanged {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter]
            postNotificationName:kYTProDLJobsChanged object:self];
    });
}

// Status changes persist + notify; bare progress ticks only notify
// (persisting on every chunk would hammer the defaults suite).
- (void)jobDidChange:(YTProDLJob *)job persist:(BOOL)persist {
    if (persist) [self persistJobs];
    [self notifyJobsChanged];
}

- (NSArray<YTProDLJob *> *)jobsSnapshot {
    @synchronized (self) {
        return [_jobs copy];
    }
}

#pragma mark Directories

- (NSString *)tempDirectoryForJob:(YTProDLJob *)job {
    NSString *dir = [NSTemporaryDirectory()
        stringByAppendingPathComponent:
            [@"YouTubeProDownloads" stringByAppendingPathComponent:job.jobID]];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir
                              withIntermediateDirectories:YES
                                               attributes:nil error:nil];
    return dir;
}

- (NSString *)documentsDirectory {
    NSString *docs = NSSearchPathForDirectoriesInDomains(
        NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *dir = [docs stringByAppendingPathComponent:@"YouTubeProDownloads"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir
                              withIntermediateDirectories:YES
                                               attributes:nil error:nil];
    return dir;
}

- (NSURL *)audioFileURLForJob:(YTProDLJob *)job {
    if (job.outputFileName.length == 0) return nil;
    return [NSURL fileURLWithPath:
        [[self documentsDirectory]
            stringByAppendingPathComponent:job.outputFileName]];
}

- (void)cleanupTempFilesForJob:(YTProDLJob *)job {
    @try {
        NSString *dir = [NSTemporaryDirectory()
            stringByAppendingPathComponent:
                [@"YouTubeProDownloads"
                    stringByAppendingPathComponent:job.jobID]];
        [[NSFileManager defaultManager] removeItemAtPath:dir error:nil];
    } @catch (__unused NSException *e) {}
}

#pragma mark Background assertion

- (void)updateBackgroundAssertion {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(),
                       ^{ [self updateBackgroundAssertion]; });
        return;
    }
    @try {
        if (_activeJobs.count > 0 &&
            _backgroundTaskID == UIBackgroundTaskInvalid) {
            __weak typeof(self) weakSelf = self;
            _backgroundTaskID = [UIApplication.sharedApplication
                beginBackgroundTaskWithName:@"YouTubeProDownload"
                          expirationHandler:^{
                    __strong typeof(weakSelf) strongSelf = weakSelf;
                    if (strongSelf &&
                        strongSelf->_backgroundTaskID != UIBackgroundTaskInvalid) {
                        [UIApplication.sharedApplication
                            endBackgroundTask:strongSelf->_backgroundTaskID];
                        strongSelf->_backgroundTaskID = UIBackgroundTaskInvalid;
                    }
                }];
        } else if (_activeJobs.count == 0 &&
                   _backgroundTaskID != UIBackgroundTaskInvalid) {
            [UIApplication.sharedApplication
                endBackgroundTask:_backgroundTaskID];
            _backgroundTaskID = UIBackgroundTaskInvalid;
        }
    } @catch (__unused NSException *e) {}
}

#pragma mark Start / cancel / delete

- (YTProDLJob *)startJobWithVideoID:(NSString *)videoID
                              title:(NSString *)title
                             choice:(NSDictionary *)choice {
    YTProDLJob *job = [[YTProDLJob alloc] init];
    @try {
        job.videoID = videoID ?: @"";
        job.title = title.length > 0 ? title : (videoID ?: @"動画");
        job.qualityLabel = YTProDLStringValue(choice[@"qualityLabel"]) ?: @"";
        job.kind = YTProDLStringValue(choice[@"kind"]) ?: @"video";
        job.status = kYTProDLStatusDownloading;
        job.progress = 0;

        NSArray *partSpecs = [choice[@"parts"] isKindOfClass:[NSArray class]]
            ? choice[@"parts"] : @[];
        NSString *tempDir = [self tempDirectoryForJob:job];
        for (NSDictionary *spec in partSpecs) {
            if (![spec isKindOfClass:[NSDictionary class]]) continue;
            NSString *urlString = YTProDLStringValue(spec[@"url"]);
            if (!urlString) continue;
            YTProDLPart *part = [[YTProDLPart alloc] init];
            part.job = job;
            part.role = YTProDLStringValue(spec[@"role"]) ?: @"muxed";
            part.urlString = urlString;
            part.expectedBytes =
                YTProDLNumberValue(spec[@"expectedBytes"]).longLongValue;
            NSString *ext = [part.role isEqualToString:@"audio"] &&
                            [job.kind isEqualToString:@"audio"]
                ? @"m4a" : @"mp4";
            part.tempPath = [tempDir stringByAppendingPathComponent:
                [NSString stringWithFormat:@"%@.%@", part.role, ext]];
            [job.parts addObject:part];
        }
        if (job.parts.count == 0) {
            job.status = kYTProDLStatusFailed;
            job.errorMessage = @"ダウンロードできる形式がありませんでした";
            job.finishedAt = [NSDate date];
            @synchronized (self) { [_jobs insertObject:job atIndex:0]; }
            [self jobDidChange:job persist:YES];
            return job;
        }

        @synchronized (self) {
            [_jobs insertObject:job atIndex:0];
            _activeJobs[job.jobID] = job;
        }
        [self jobDidChange:job persist:YES];
        [self updateBackgroundAssertion];

        for (YTProDLPart *part in job.parts) {
            NSURL *url = [NSURL URLWithString:part.urlString];
            if (!url) continue;
            NSMutableURLRequest *request =
                [NSMutableURLRequest requestWithURL:url];
            request.timeoutInterval = 120;
            [request setValue:
                @"com.google.android.youtube/19.09.37 "
                @"(Linux; U; Android 14) gzip"
                forHTTPHeaderField:@"User-Agent"];
            NSURLSessionDownloadTask *task =
                [_session downloadTaskWithRequest:request];
            part.task = task;
            @synchronized (self) {
                _partsByTaskID[@(task.taskIdentifier)] = part;
            }
            [task resume];
        }
    } @catch (NSException *e) {
        job.status = kYTProDLStatusFailed;
        job.errorMessage = @"ダウンロードを開始できませんでした";
        job.finishedAt = [NSDate date];
        [self jobDidChange:job persist:YES];
    }
    return job;
}

- (void)cancelJob:(YTProDLJob *)job {
    if (!job || job.isTerminal) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            if (job.isTerminal) return;
            job.cancelled = YES;
            for (YTProDLPart *part in job.parts) [part.task cancel];
            [job.exportSession cancelExport];
            [self finishJob:job
                     status:kYTProDLStatusCancelled
               errorMessage:nil];
        } @catch (__unused NSException *e) {}
    });
}

- (void)deleteJob:(YTProDLJob *)job {
    if (!job) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            BOOL wasActive = !job.isTerminal;
            if (wasActive) {
                job.cancelled = YES;
                for (YTProDLPart *part in job.parts) [part.task cancel];
                [job.exportSession cancelExport];
                [job.exportProgressTimer invalidate];
                job.exportProgressTimer = nil;
                // Keep the job in _activeJobs until its tasks report back
                // so delegate callbacks still find a live object; the
                // terminal transition there removes it. Mark it terminal
                // now so those callbacks are ignored.
                job.status = kYTProDLStatusCancelled;
                job.finishedAt = [NSDate date];
            }
            @synchronized (self) { [_jobs removeObject:job]; }
            // Audio downloads are files we own in Documents; deleting the
            // job deletes the file. Photos assets are left alone (deleting
            // them needs a system confirmation prompt and is the user's
            // call in the Photos app).
            NSURL *audioURL = [self audioFileURLForJob:job];
            if (audioURL)
                [[NSFileManager defaultManager] removeItemAtURL:audioURL
                                                          error:nil];
            [self cleanupTempFilesForJob:job];
            if (wasActive) {
                // No task callbacks may ever arrive for a job cancelled
                // before its tasks started; retire it after a grace period.
                NSString *jobID = job.jobID;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                             (int64_t)(5 * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{
                    @synchronized (self) {
                        if (_activeJobs[jobID] == job)
                            [_activeJobs removeObjectForKey:jobID];
                    }
                    [self updateBackgroundAssertion];
                });
            }
            [self persistJobs];
            [self notifyJobsChanged];
        } @catch (__unused NSException *e) {}
    });
}

#pragma mark Terminal transition

// Main queue only. Idempotent: the first terminal transition wins, later
// delegate/export/photo callbacks for the same job are ignored.
- (void)finishJob:(YTProDLJob *)job
           status:(NSString *)status
     errorMessage:(NSString *)errorMessage {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self finishJob:job status:status errorMessage:errorMessage];
        });
        return;
    }
    @try {
        if (job.isTerminal) return;
        job.status = status;
        job.errorMessage = errorMessage;
        job.finishedAt = [NSDate date];
        if ([status isEqualToString:kYTProDLStatusCompleted])
            job.progress = 1.0;
        [job.exportProgressTimer invalidate];
        job.exportProgressTimer = nil;
        job.exportSession = nil;
        @synchronized (self) { [_activeJobs removeObjectForKey:job.jobID]; }
        [self cleanupTempFilesForJob:job];
        [self updateBackgroundAssertion];
        [self jobDidChange:job persist:YES];

        if ([status isEqualToString:kYTProDLStatusCompleted] &&
            [job.kind isEqualToString:@"audio"]) {
            // Offer sharing right away, but only over our own manager UI;
            // never interrupt playback with an alert. The completed row
            // also stays tappable / swipeable for 共有.
            YTProDLManagerViewController *managerVC = self.managerViewController;
            if (managerVC && managerVC.view.window &&
                !managerVC.presentedViewController) {
                UIAlertController *alert = [UIAlertController
                    alertControllerWithTitle:@"ダウンロード完了"
                                     message:@"音声を本体に保存しました。"
                              preferredStyle:UIAlertControllerStyleAlert];
                __weak typeof(managerVC) weakManagerVC = managerVC;
                [alert addAction:[UIAlertAction
                    actionWithTitle:@"共有する"
                              style:UIAlertActionStyleDefault
                            handler:^(__unused UIAlertAction *action) {
                        YTProDLShareAudioJob(job, weakManagerVC);
                    }]];
                [alert addAction:[UIAlertAction
                    actionWithTitle:@"閉じる"
                              style:UIAlertActionStyleCancel handler:nil]];
                [managerVC presentViewController:alert
                                        animated:YES completion:nil];
            }
        }
    } @catch (__unused NSException *e) {}
}

- (void)failJob:(YTProDLJob *)job message:(NSString *)message {
    if (job.isTerminal || job.cancelled) return;
    for (YTProDLPart *part in job.parts) [part.task cancel];
    [self finishJob:job status:kYTProDLStatusFailed errorMessage:message];
}

#pragma mark After all parts downloaded

- (void)proceedAfterDownloadForJob:(YTProDLJob *)job {
    // Main queue.
    @try {
        if (job.isTerminal || job.cancelled) return;
        YTProDLPart *videoPart = nil, *audioPart = nil, *muxedPart = nil;
        for (YTProDLPart *part in job.parts) {
            if ([part.role isEqualToString:@"video"]) videoPart = part;
            else if ([part.role isEqualToString:@"audio"]) audioPart = part;
            else muxedPart = part;
        }
        NSFileManager *fm = NSFileManager.defaultManager;
        if ([job.kind isEqualToString:@"audio"]) {
            if (!audioPart ||
                ![fm fileExistsAtPath:audioPart.tempPath]) {
                [self failJob:job message:@"音声ファイルが見つかりませんでした"];
                return;
            }
            [self finishAudioJob:job part:audioPart];
            return;
        }
        if (muxedPart) {
            if (![fm fileExistsAtPath:muxedPart.tempPath]) {
                [self failJob:job message:@"動画ファイルが見つかりませんでした"];
                return;
            }
            [self saveVideoToPhotosForJob:job filePath:muxedPart.tempPath];
            return;
        }
        if (videoPart && audioPart &&
            [fm fileExistsAtPath:videoPart.tempPath] &&
            [fm fileExistsAtPath:audioPart.tempPath]) {
            NSString *outputPath = [[self tempDirectoryForJob:job]
                stringByAppendingPathComponent:@"output.mp4"];
            [self muxJob:job
               videoPath:videoPart.tempPath
               audioPath:audioPart.tempPath
              outputPath:outputPath
           usePassthrough:YES];
            return;
        }
        [self failJob:job message:@"ダウンロードしたファイルが揃いませんでした"];
    } @catch (__unused NSException *e) {
        [self failJob:job message:@"保存処理に失敗しました"];
    }
}

- (void)finishAudioJob:(YTProDLJob *)job part:(YTProDLPart *)part {
    // Photos cannot store .m4a audio, so audio-only downloads live in
    // Documents/YouTubeProDownloads (visible in the Files app) and are
    // handed out through the share sheet.
    @try {
        NSString *dir = [self documentsDirectory];
        NSString *base = [NSString stringWithFormat:@"%@-%@",
            YTProDLSanitizedFileName(job.title), job.videoID ?: @""];
        NSString *fileName = [base stringByAppendingPathExtension:@"m4a"];
        NSString *destination = [dir stringByAppendingPathComponent:fileName];
        NSFileManager *fm = NSFileManager.defaultManager;
        NSInteger suffix = 2;
        while ([fm fileExistsAtPath:destination]) {
            fileName = [[NSString stringWithFormat:@"%@ (%ld)",
                            base, (long)suffix++]
                stringByAppendingPathExtension:@"m4a"];
            destination = [dir stringByAppendingPathComponent:fileName];
        }
        NSError *error = nil;
        if (![fm moveItemAtPath:part.tempPath toPath:destination
                          error:&error]) {
            [self failJob:job message:@"本体への保存に失敗しました"];
            return;
        }
        job.outputFileName = fileName;
        [self finishJob:job status:kYTProDLStatusCompleted errorMessage:nil];
    } @catch (__unused NSException *e) {
        [self failJob:job message:@"本体への保存に失敗しました"];
    }
}

#pragma mark Save to Photos

- (void)saveVideoToPhotosForJob:(YTProDLJob *)job filePath:(NSString *)filePath {
    job.status = kYTProDLStatusSaving;
    job.progress = -1;
    [self jobDidChange:job persist:YES];
    __weak typeof(self) weakSelf = self;
    void (^performSave)(void) = ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || job.isTerminal) return;
        __block NSString *localIdentifier = nil;
        [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
            PHAssetChangeRequest *request = [PHAssetChangeRequest
                creationRequestForAssetFromVideoAtFileURL:
                    [NSURL fileURLWithPath:filePath]];
            localIdentifier =
                request.placeholderForCreatedAsset.localIdentifier;
        } completionHandler:^(BOOL success, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (job.isTerminal) {
                    // Cancelled while saving: the asset may already exist
                    // in Photos; there is no prompt-free way to undo it.
                    [strongSelf cleanupTempFilesForJob:job];
                    return;
                }
                if (success) {
                    job.photoLocalIdentifier = localIdentifier;
                    [strongSelf finishJob:job
                                   status:kYTProDLStatusCompleted
                             errorMessage:nil];
                } else {
                    [strongSelf failJob:job
                                message:@"写真アプリへの保存に失敗しました"
                                         @"（写真の許可を確認してください）"];
                }
            });
        }];
    };
    @try {
        PHAuthorizationStatus status = [PHPhotoLibrary
            authorizationStatusForAccessLevel:PHAccessLevelAddOnly];
        if (status == PHAuthorizationStatusAuthorized ||
            status == PHAuthorizationStatusLimited) {
            performSave();
        } else if (status == PHAuthorizationStatusNotDetermined) {
            [PHPhotoLibrary
                requestAuthorizationForAccessLevel:PHAccessLevelAddOnly
                                           handler:^(PHAuthorizationStatus newStatus) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (newStatus == PHAuthorizationStatusAuthorized ||
                        newStatus == PHAuthorizationStatusLimited) {
                        performSave();
                    } else {
                        [weakSelf failJob:job
                                  message:@"写真アプリへの保存が許可されていません"];
                    }
                });
            }];
        } else {
            [self failJob:job
                  message:@"写真アプリへの保存が許可されていません"
                           @"（設定で写真を許可してください）"];
        }
    } @catch (__unused NSException *e) {
        [self failJob:job message:@"写真アプリへの保存に失敗しました"];
    }
}

#pragma mark Mux video + audio (AVMutableComposition)

- (void)muxJob:(YTProDLJob *)job
     videoPath:(NSString *)videoPath
     audioPath:(NSString *)audioPath
    outputPath:(NSString *)outputPath
usePassthrough:(BOOL)usePassthrough {
    job.status = kYTProDLStatusMuxing;
    job.progress = 0;
    [self jobDidChange:job persist:YES];

    AVURLAsset *videoAsset =
        [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:videoPath]
                            options:nil];
    AVURLAsset *audioAsset =
        [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:audioPath]
                            options:nil];
    dispatch_group_t group = dispatch_group_create();
    for (AVURLAsset *asset in @[videoAsset, audioAsset]) {
        dispatch_group_enter(group);
        [asset loadValuesAsynchronouslyForKeys:@[@"tracks", @"duration"]
                             completionHandler:^{
            dispatch_group_leave(group);
        }];
    }
    __weak typeof(self) weakSelf = self;
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || job.isTerminal || job.cancelled) return;
        @try {
            // tracks/duration accessors are deprecated in newer SDKs in
            // favour of async loaders, but remain the iOS 14-compatible
            // path after loadValuesAsynchronouslyForKeys; silence only
            // that warning for this block.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            AVAssetTrack *videoTrack =
                [videoAsset tracksWithMediaType:AVMediaTypeVideo].firstObject;
            AVAssetTrack *audioTrack =
                [audioAsset tracksWithMediaType:AVMediaTypeAudio].firstObject;
            CMTime videoDuration = videoAsset.duration;
            CMTime audioDuration = audioAsset.duration;
#pragma clang diagnostic pop
            if (!videoTrack || !audioTrack ||
                !CMTIME_IS_VALID(videoDuration) ||
                CMTimeCompare(videoDuration, kCMTimeZero) <= 0) {
                [strongSelf failJob:job
                            message:@"映像と音声を結合できませんでした"];
                return;
            }
            AVMutableComposition *composition =
                [AVMutableComposition composition];
            AVMutableCompositionTrack *compositionVideo = [composition
                addMutableTrackWithMediaType:AVMediaTypeVideo
                            preferredTrackID:kCMPersistentTrackID_Invalid];
            AVMutableCompositionTrack *compositionAudio = [composition
                addMutableTrackWithMediaType:AVMediaTypeAudio
                            preferredTrackID:kCMPersistentTrackID_Invalid];
            if (!compositionVideo || !compositionAudio) {
                [strongSelf failJob:job
                            message:@"映像と音声を結合できませんでした"];
                return;
            }
            NSError *error = nil;
            CMTimeRange videoRange =
                CMTimeRangeMake(kCMTimeZero, videoDuration);
            if (![compositionVideo insertTimeRange:videoRange
                                           ofTrack:videoTrack
                                            atTime:kCMTimeZero
                                             error:&error]) {
                [strongSelf failJob:job
                            message:@"映像と音声を結合できませんでした"];
                return;
            }
            compositionVideo.preferredTransform =
                videoTrack.preferredTransform;
            CMTime audioLength = videoDuration;
            if (CMTIME_IS_VALID(audioDuration) &&
                CMTimeCompare(audioDuration, videoDuration) < 0)
                audioLength = audioDuration;
            if (![compositionAudio
                    insertTimeRange:CMTimeRangeMake(kCMTimeZero, audioLength)
                            ofTrack:audioTrack
                             atTime:kCMTimeZero
                              error:&error]) {
                [strongSelf failJob:job
                            message:@"映像と音声を結合できませんでした"];
                return;
            }

            NSString *preset = usePassthrough
                ? AVAssetExportPresetPassthrough
                : AVAssetExportPresetHighestQuality;
            AVAssetExportSession *exportSession = [[AVAssetExportSession alloc]
                initWithAsset:composition presetName:preset];
            if (!exportSession) {
                if (usePassthrough) {
                    [strongSelf muxJob:job videoPath:videoPath
                             audioPath:audioPath outputPath:outputPath
                        usePassthrough:NO];
                } else {
                    [strongSelf failJob:job
                                message:@"映像と音声を結合できませんでした"];
                }
                return;
            }
            [[NSFileManager defaultManager] removeItemAtPath:outputPath
                                                       error:nil];
            exportSession.outputURL = [NSURL fileURLWithPath:outputPath];
            exportSession.outputFileType = AVFileTypeMPEG4;
            exportSession.shouldOptimizeForNetworkUse = NO;
            if (job.title.length > 0) {
                AVMutableMetadataItem *titleItem =
                    [AVMutableMetadataItem metadataItem];
                titleItem.identifier = AVMetadataCommonIdentifierTitle;
                titleItem.value = job.title;
                titleItem.extendedLanguageTag = @"ja";
                exportSession.metadata = @[titleItem];
            }
            job.exportSession = exportSession;
            [job.exportProgressTimer invalidate];
            job.exportProgressTimer = [NSTimer
                scheduledTimerWithTimeInterval:0.5
                                        target:strongSelf
                                      selector:@selector(exportProgressTimerFired:)
                                      userInfo:job
                                       repeats:YES];
            [exportSession exportAsynchronouslyWithCompletionHandler:^{
                dispatch_async(dispatch_get_main_queue(), ^{
                    [job.exportProgressTimer invalidate];
                    job.exportProgressTimer = nil;
                    if (job.isTerminal || job.cancelled) {
                        [[NSFileManager defaultManager]
                            removeItemAtPath:outputPath error:nil];
                        return;
                    }
                    if (exportSession.status ==
                        AVAssetExportSessionStatusCompleted) {
                        job.exportSession = nil;
                        [strongSelf saveVideoToPhotosForJob:job
                                                   filePath:outputPath];
                    } else if (usePassthrough) {
                        // Passthrough can refuse some codec/profile combos;
                        // one re-encode retry (slower, but only on failure).
                        job.exportSession = nil;
                        [[NSFileManager defaultManager]
                            removeItemAtPath:outputPath error:nil];
                        [strongSelf muxJob:job videoPath:videoPath
                                 audioPath:audioPath outputPath:outputPath
                            usePassthrough:NO];
                    } else {
                        [strongSelf failJob:job
                                    message:@"映像と音声を結合できませんでした"];
                    }
                });
            }];
        } @catch (__unused NSException *e) {
            [strongSelf failJob:job
                        message:@"映像と音声を結合できませんでした"];
        }
    });
}

- (void)exportProgressTimerFired:(NSTimer *)timer {
    YTProDLJob *job = timer.userInfo;
    @try {
        if (![job isKindOfClass:[YTProDLJob class]] || job.isTerminal ||
            !job.exportSession) {
            [timer invalidate];
            return;
        }
        job.progress = job.exportSession.progress;
        [self jobDidChange:job persist:NO];
    } @catch (__unused NSException *e) {
        [timer invalidate];
    }
}

#pragma mark NSURLSessionDownloadDelegate

- (YTProDLPart *)partForTask:(NSURLSessionTask *)task {
    @synchronized (self) {
        return _partsByTaskID[@(task.taskIdentifier)];
    }
}

- (void)URLSession:(NSURLSession *)session
      downloadTask:(NSURLSessionDownloadTask *)downloadTask
      didWriteData:(int64_t)bytesWritten
 totalBytesWritten:(int64_t)totalBytesWritten
totalBytesExpectedToWrite:(int64_t)totalBytesExpectedToWrite {
    @try {
        YTProDLPart *part = [self partForTask:downloadTask];
        YTProDLJob *job = part.job;
        if (!part || !job || job.isTerminal) return;
        part.downloadedBytes = totalBytesWritten;
        if (totalBytesExpectedToWrite > 0)
            part.expectedBytes = MAX(part.expectedBytes,
                                     (long long)totalBytesExpectedToWrite);
        long long downloaded = 0, expected = 0;
        BOOL allExpectedKnown = job.parts.count > 0;
        for (YTProDLPart *p in job.parts) {
            downloaded += p.downloadedBytes;
            expected += p.expectedBytes;
            if (p.expectedBytes <= 0) allExpectedKnown = NO;
        }
        double progress = (allExpectedKnown && expected > 0)
            ? MIN(1.0, (double)downloaded / (double)expected)
            : -1;
        job.progress = progress;
        // Throttle UI notifications: percent change or once a second.
        NSInteger percent = progress >= 0
            ? (NSInteger)lround(progress * 100.0) : -1;
        NSDate *now = [NSDate date];
        BOOL due = percent != job.lastNotifiedPercent ||
            !job.lastNotifiedAt ||
            [now timeIntervalSinceDate:job.lastNotifiedAt] >= 1.0;
        if (due) {
            job.lastNotifiedPercent = percent;
            job.lastNotifiedAt = now;
            [self jobDidChange:job persist:NO];
        }
    } @catch (__unused NSException *e) {}
}

- (void)URLSession:(NSURLSession *)session
      downloadTask:(NSURLSessionDownloadTask *)downloadTask
didFinishDownloadingToURL:(NSURL *)location {
    // The file at `location` is deleted as soon as this method returns,
    // so it must be moved synchronously here.
    YTProDLPart *part = [self partForTask:downloadTask];
    YTProDLJob *job = part.job;
    if (!part || !job) return;
    @try {
        // A download task "succeeds" even for HTTP 403/404 (expired
        // googlevideo URL etc.) and delivers the error page as the file.
        NSInteger statusCode =
            [(NSHTTPURLResponse *)downloadTask.response statusCode];
        if (statusCode >= 400) {
            part.finished = NO;
            part.failureMessage = [NSString stringWithFormat:
                @"サーバーエラー（HTTP %ld）のため取得できませんでした",
                (long)statusCode];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!job.isTerminal && !job.cancelled)
                    [self failJob:job message:part.failureMessage];
            });
            return;
        }
        NSFileManager *fm = NSFileManager.defaultManager;
        [fm createDirectoryAtPath:part.tempPath.stringByDeletingLastPathComponent
      withIntermediateDirectories:YES attributes:nil error:nil];
        [fm removeItemAtPath:part.tempPath error:nil];
        NSError *error = nil;
        BOOL moved = [fm moveItemAtURL:location
                                 toURL:[NSURL fileURLWithPath:part.tempPath]
                                 error:&error];
        part.finished = moved;
        if (moved) {
            NSDictionary *attrs =
                [fm attributesOfItemAtPath:part.tempPath error:nil];
            long long size = [attrs[NSFileSize] longLongValue];
            if (size > 0) part.downloadedBytes = size;
        }
    } @catch (__unused NSException *e) {
        part.finished = NO;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            if (job.isTerminal || job.cancelled) return;
            if (!part.finished) {
                [self failJob:job message:@"ダウンロードファイルの保存に失敗しました"];
                return;
            }
            BOOL allFinished = YES;
            for (YTProDLPart *p in job.parts)
                if (!p.finished) allFinished = NO;
            if (allFinished) {
                job.progress = 1.0;
                [self jobDidChange:job persist:NO];
                [self proceedAfterDownloadForJob:job];
            } else {
                [self jobDidChange:job persist:NO];
            }
        } @catch (__unused NSException *e) {}
    });
}

- (void)URLSession:(NSURLSession *)session
              task:(NSURLSessionTask *)task
didCompleteWithError:(NSError *)error {
    YTProDLPart *part = [self partForTask:task];
    @synchronized (self) {
        [_partsByTaskID removeObjectForKey:@(task.taskIdentifier)];
    }
    YTProDLJob *job = part.job;
    if (!part || !job) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            // Retire deleted jobs once their last task reports back.
            BOOL stillListed = NO;
            @synchronized (self) { stillListed = [_jobs containsObject:job]; }
            if (!stillListed && job.isTerminal) {
                @synchronized (self) {
                    [_activeJobs removeObjectForKey:job.jobID];
                }
                [self updateBackgroundAssertion];
                return;
            }
            if (job.isTerminal || job.cancelled) return;
            if (error) {
                if (error.code == NSURLErrorCancelled) return;
                NSString *message = @"ダウンロードに失敗しました";
                if (error.code == NSURLErrorNotConnectedToInternet ||
                    error.code == NSURLErrorNetworkConnectionLost)
                    message = @"通信が切断されました";
                else if (error.code == NSURLErrorTimedOut)
                    message = @"通信がタイムアウトしました";
                [self failJob:job message:message];
                return;
            }
            // Success without didFinishDownloadingToURL should not happen
            // for download tasks; treat a missing file as a failure rather
            // than leaving the job stuck.
            if (!part.finished) {
                if ([[NSFileManager defaultManager]
                        fileExistsAtPath:part.tempPath]) {
                    part.finished = YES;
                    BOOL allFinished = YES;
                    for (YTProDLPart *p in job.parts)
                        if (!p.finished) allFinished = NO;
                    if (allFinished)
                        [self proceedAfterDownloadForJob:job];
                } else {
                    [self failJob:job
                          message:@"ダウンロードファイルが見つかりませんでした"];
                }
            }
        } @catch (__unused NSException *e) {}
    });
}

@end

#pragma mark - Share audio

static void YTProDLShareAudioJob(YTProDLJob *job, UIViewController *from) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            NSURL *fileURL =
                [[YTProDLManager sharedManager] audioFileURLForJob:job];
            if (!fileURL ||
                ![[NSFileManager defaultManager]
                    fileExistsAtPath:fileURL.path]) {
                YTProDLShowAlert(@"YouTubePro",
                                 @"音声ファイルが見つかりませんでした。", from);
                return;
            }
            UIViewController *top = YTProDLTopViewController(from);
            if (!top) return;
            UIActivityViewController *share =
                [[UIActivityViewController alloc]
                    initWithActivityItems:@[fileURL]
                    applicationActivities:nil];
            // Required on iPad, harmless on iPhone.
            share.popoverPresentationController.sourceView = top.view;
            share.popoverPresentationController.sourceRect =
                CGRectMake(CGRectGetMidX(top.view.bounds),
                           CGRectGetMidY(top.view.bounds), 1, 1);
            share.popoverPresentationController.permittedArrowDirections = 0;
            [top presentViewController:share animated:YES completion:nil];
        } @catch (__unused NSException *e) {}
    });
}

#pragma mark - InnerTube format parsing

// Normalised format dictionary keys: itag, mimeType, qualityLabel, url,
// width, height, bucketHeight, bitrate, fps, contentLength,
// hasVideo, hasAudio, isMuxed.
static NSDictionary *YTProDLNormaliseFormat(NSDictionary *format, BOOL isMuxed) {
    if (![format isKindOfClass:[NSDictionary class]]) return nil;
    // Ciphered formats (signatureCipher / cipher) have no plain url and
    // would need signature deciphering; they are skipped on purpose.
    NSString *url = YTProDLStringValue(format[@"url"]);
    NSString *mime = YTProDLStringValue(format[@"mimeType"]);
    if (!url || !mime) return nil;
    BOOL hasVideo = [mime hasPrefix:@"video/"];
    BOOL hasAudio = isMuxed || [mime hasPrefix:@"audio/"];
    if (!hasVideo && !hasAudio) return nil;

    NSInteger width = YTProDLNumberValue(format[@"width"]).integerValue;
    NSInteger height = YTProDLNumberValue(format[@"height"]).integerValue;
    NSString *qualityLabel = YTProDLStringValue(format[@"qualityLabel"]);
    // qualityLabel ("1080p60") is the marketed height and stays correct
    // for portrait video, where height > width.
    NSInteger bucket = qualityLabel.integerValue;
    if (bucket <= 0) {
        bucket = (width > 0 && height > 0) ? MIN(width, height) : height;
    }
    return @{
        @"itag": YTProDLNumberValue(format[@"itag"]) ?: @0,
        @"mimeType": mime,
        @"qualityLabel": qualityLabel ?: @"",
        @"url": url,
        @"width": @(width),
        @"height": @(height),
        @"bucketHeight": @(bucket),
        @"bitrate": YTProDLNumberValue(format[@"bitrate"]) ?: @0,
        @"fps": YTProDLNumberValue(format[@"fps"]) ?: @0,
        @"contentLength":
            YTProDLNumberValue(format[@"contentLength"]) ?: @0,
        @"hasVideo": @(hasVideo),
        @"hasAudio": @(hasAudio),
        @"isMuxed": @(isMuxed),
    };
}

static BOOL YTProDLIsMP4Video(NSDictionary *format) {
    NSString *mime = format[@"mimeType"];
    if (![mime hasPrefix:@"video/mp4"]) return NO;
    // AVFoundation/Photos need avc1 (H.264) in an .mp4; vp9/av01 renditions
    // are WebM in practice and already excluded by the mime check, this
    // guards the rare mp4-wrapped ones.
    if ([mime containsString:@"codecs="] &&
        ![mime containsString:@"avc1"])
        return NO;
    return YES;
}

static BOOL YTProDLIsM4AAudio(NSDictionary *format) {
    NSString *mime = format[@"mimeType"];
    if (![mime hasPrefix:@"audio/mp4"]) return NO;
    if ([mime containsString:@"codecs="] &&
        ![mime containsString:@"mp4a"])
        return NO;
    return YES;
}

static NSDictionary *YTProDLBestFormat(NSArray<NSDictionary *> *formats) {
    NSDictionary *best = nil;
    for (NSDictionary *format in formats) {
        if (!best) { best = format; continue; }
        long long bitrate = [format[@"bitrate"] longLongValue];
        long long bestBitrate = [best[@"bitrate"] longLongValue];
        if (bitrate > bestBitrate ||
            (bitrate == bestBitrate &&
             [format[@"fps"] integerValue] > [best[@"fps"] integerValue]))
            best = format;
    }
    return best;
}

static NSDictionary *YTProDLPartSpec(NSString *role, NSDictionary *format) {
    return @{
        @"role": role,
        @"url": format[@"url"] ?: @"",
        @"expectedBytes": format[@"contentLength"] ?: @0,
    };
}

// Build picker choices: 最高画質, then 1080p/720p/480p/360p when such a
// rendition actually exists, then 音声のみ (m4a). Duplicate heights are
// collapsed (最高画質 wins the label).
static NSArray<NSDictionary *> *YTProDLBuildChoices(NSDictionary *playerJSON) {
    NSMutableArray<NSDictionary *> *choices = [NSMutableArray array];
    @try {
        NSDictionary *streamingData =
            [playerJSON[@"streamingData"] isKindOfClass:[NSDictionary class]]
                ? playerJSON[@"streamingData"] : nil;
        if (!streamingData) return choices;

        NSMutableArray<NSDictionary *> *videoOnly = [NSMutableArray array];
        NSMutableArray<NSDictionary *> *audioOnly = [NSMutableArray array];
        NSMutableArray<NSDictionary *> *muxed = [NSMutableArray array];
        for (id entry in streamingData[@"adaptiveFormats"]) {
            NSDictionary *format = YTProDLNormaliseFormat(entry, NO);
            if (!format) continue;
            if ([format[@"hasVideo"] boolValue] &&
                ![format[@"hasAudio"] boolValue] &&
                YTProDLIsMP4Video(format))
                [videoOnly addObject:format];
            else if (![format[@"hasVideo"] boolValue] &&
                     [format[@"hasAudio"] boolValue] &&
                     YTProDLIsM4AAudio(format))
                [audioOnly addObject:format];
        }
        for (id entry in streamingData[@"formats"]) {
            NSDictionary *format = YTProDLNormaliseFormat(entry, YES);
            if (format && YTProDLIsMP4Video(format))
                [muxed addObject:format];
        }

        NSDictionary *bestAudio = YTProDLBestFormat(audioOnly);

        NSMutableSet<NSNumber *> *heights = [NSMutableSet set];
        for (NSDictionary *format in videoOnly)
            if ([format[@"bucketHeight"] integerValue] > 0)
                [heights addObject:format[@"bucketHeight"]];
        for (NSDictionary *format in muxed)
            if ([format[@"bucketHeight"] integerValue] > 0)
                [heights addObject:format[@"bucketHeight"]];
        NSInteger highest = 0;
        for (NSNumber *height in heights)
            highest = MAX(highest, height.integerValue);

        NSMutableArray<NSNumber *> *targets = [NSMutableArray array];
        if (highest > 0) [targets addObject:@(highest)];
        for (NSNumber *target in @[@1080, @720, @480, @360]) {
            if ([heights containsObject:target] &&
                target.integerValue != highest)
                [targets addObject:target];
        }

        for (NSNumber *target in targets) {
            NSInteger height = target.integerValue;
            NSMutableArray *videosAtHeight = [NSMutableArray array];
            for (NSDictionary *format in videoOnly)
                if ([format[@"bucketHeight"] integerValue] == height)
                    [videosAtHeight addObject:format];
            NSMutableArray *muxedAtHeight = [NSMutableArray array];
            for (NSDictionary *format in muxed)
                if ([format[@"bucketHeight"] integerValue] == height)
                    [muxedAtHeight addObject:format];

            NSDictionary *video = YTProDLBestFormat(videosAtHeight);
            NSArray *parts = nil;
            long long estimatedBytes = 0;
            if (video && bestAudio) {
                parts = @[YTProDLPartSpec(@"video", video),
                          YTProDLPartSpec(@"audio", bestAudio)];
                estimatedBytes =
                    [video[@"contentLength"] longLongValue] +
                    [bestAudio[@"contentLength"] longLongValue];
            } else {
                NSDictionary *muxedFormat = YTProDLBestFormat(muxedAtHeight);
                if (!muxedFormat) continue; // silent video is not offered
                parts = @[YTProDLPartSpec(@"muxed", muxedFormat)];
                estimatedBytes =
                    [muxedFormat[@"contentLength"] longLongValue];
            }
            BOOL isHighest = (height == highest);
            NSString *label = isHighest
                ? [NSString stringWithFormat:@"最高画質（%ldp）", (long)height]
                : [NSString stringWithFormat:@"%ldp", (long)height];
            [choices addObject:@{
                @"kind": @"video",
                @"qualityLabel": label,
                @"parts": parts,
                @"estimatedBytes": @(estimatedBytes),
            }];
        }

        if (choices.count == 0 && muxed.count > 0) {
            // e.g. only a low muxed rendition survived filtering.
            NSDictionary *muxedFormat = YTProDLBestFormat(muxed);
            NSInteger height = [muxedFormat[@"bucketHeight"] integerValue];
            [choices addObject:@{
                @"kind": @"video",
                @"qualityLabel": height > 0
                    ? [NSString stringWithFormat:@"最高画質（%ldp）",
                       (long)height]
                    : @"最高画質",
                @"parts": @[YTProDLPartSpec(@"muxed", muxedFormat)],
                @"estimatedBytes": muxedFormat[@"contentLength"] ?: @0,
            }];
        }

        if (bestAudio) {
            [choices addObject:@{
                @"kind": @"audio",
                @"qualityLabel": @"音声のみ（m4a）",
                @"parts": @[YTProDLPartSpec(@"audio", bestAudio)],
                @"estimatedBytes": bestAudio[@"contentLength"] ?: @0,
            }];
        }
    } @catch (__unused NSException *e) {}
    return choices;
}

#pragma mark - InnerTube player request

typedef void (^YTProDLPlayerCompletion)(NSDictionary * _Nullable json,
                                        NSString * _Nullable errorMessage);

static void YTProDLFetchPlayer(NSString *videoID,
                               YTProDLPlayerCompletion completion) {
    @try {
        // Same InnerTube API key already used by Pro.m; the ANDROID client
        // context below is what selects the format set (adaptiveFormats
        // with plain urls) returned for this request.
        NSURL *endpoint = [NSURL URLWithString:
            @"https://www.youtube.com/youtubei/v1/player"
            @"?key=AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8"];
        NSMutableURLRequest *request =
            [NSMutableURLRequest requestWithURL:endpoint];
        request.HTTPMethod = @"POST";
        request.timeoutInterval = 30;
        [request setValue:@"application/json"
            forHTTPHeaderField:@"Content-Type"];
        [request setValue:@"com.google.android.youtube/19.09.37 "
                           @"(Linux; U; Android 14) gzip"
            forHTTPHeaderField:@"User-Agent"];
        [request setValue:@"3" forHTTPHeaderField:@"X-YouTube-Client-Name"];
        [request setValue:@"19.09.37"
            forHTTPHeaderField:@"X-YouTube-Client-Version"];
        NSDictionary *payload = @{
            @"context": @{@"client": @{
                @"clientName": @"ANDROID",
                @"clientVersion": @"19.09.37",
                @"androidSdkVersion": @34,
                @"deviceMake": @"Google",
                @"deviceModel": @"Pixel 8",
                @"osName": @"Android",
                @"osVersion": @"14",
                @"hl": @"ja",
                @"gl": @"JP",
                @"utcOffsetMinutes": @540,
            }},
            @"videoId": videoID,
            @"racyCheckOk": @YES,
            @"contentCheckOk": @YES,
        };
        request.HTTPBody = [NSJSONSerialization
            dataWithJSONObject:payload options:0 error:nil];

        [[[NSURLSession sharedSession] dataTaskWithRequest:request
            completionHandler:^(NSData *data, NSURLResponse *response,
                                NSError *error) {
            NSDictionary *json = nil;
            NSString *errorMessage = nil;
            @try {
                NSInteger statusCode =
                    [(NSHTTPURLResponse *)response statusCode];
                if (error || !data) {
                    errorMessage = @"通信に失敗しました。電波状況を確認してください。";
                } else if (statusCode < 200 || statusCode >= 300) {
                    errorMessage = [NSString stringWithFormat:
                        @"動画情報を取得できませんでした（HTTP %ld）。",
                        (long)statusCode];
                } else {
                    id parsed = [NSJSONSerialization JSONObjectWithData:data
                                                                options:0
                                                                  error:nil];
                    if ([parsed isKindOfClass:[NSDictionary class]])
                        json = (NSDictionary *)parsed;
                    else
                        errorMessage = @"動画情報を取得できませんでした。";
                }
                if (json) {
                    NSDictionary *playability =
                        [json[@"playabilityStatus"]
                            isKindOfClass:[NSDictionary class]]
                            ? json[@"playabilityStatus"] : nil;
                    NSString *status =
                        YTProDLStringValue(playability[@"status"]);
                    if (status && ![status isEqualToString:@"OK"]) {
                        NSString *reason =
                            YTProDLStringValue(playability[@"reason"]);
                        errorMessage = reason
                            ? [NSString stringWithFormat:
                               @"この動画はダウンロードできません：%@", reason]
                            : @"この動画はダウンロードできません。";
                        json = nil;
                    }
                }
            } @catch (__unused NSException *e) {
                json = nil;
                errorMessage = @"動画情報を取得できませんでした。";
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(json, errorMessage);
            });
        }] resume];
    } @catch (__unused NSException *e) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion)
                completion(nil, @"動画情報を取得できませんでした。");
        });
    }
}

#pragma mark - Quality picker

static void YTProDLPresentQualityPicker(NSString *videoID, NSString *title,
                                        NSArray<NSDictionary *> *choices,
                                        UIViewController *from) {
    @try {
        UIViewController *top = YTProDLTopViewController(from);
        if (!top) return;
        NSString *message = title.length > 0
            ? [NSString stringWithFormat:
               @"%@\n動画は写真アプリ、音声のみは本体に保存されます。", title]
            : @"動画は写真アプリ、音声のみは本体に保存されます。";
        UIAlertController *sheet = [UIAlertController
            alertControllerWithTitle:@"画質を選択"
                             message:message
                      preferredStyle:UIAlertControllerStyleActionSheet];
        for (NSDictionary *choice in choices) {
            NSString *label = choice[@"qualityLabel"];
            long long estimated = [choice[@"estimatedBytes"] longLongValue];
            NSString *size = YTProDLByteString(estimated);
            NSString *actionTitle = size.length > 0
                ? [NSString stringWithFormat:@"%@（約%@）", label, size]
                : label;
            [sheet addAction:[UIAlertAction
                actionWithTitle:actionTitle
                          style:UIAlertActionStyleDefault
                        handler:^(__unused UIAlertAction *action) {
                @try {
                    [[YTProDLManager sharedManager]
                        startJobWithVideoID:videoID title:title choice:choice];
                    // Show progress / cancel right away. The action sheet
                    // is still dismissing, so present after a beat.
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                                 (int64_t)(0.4 * NSEC_PER_SEC)),
                                   dispatch_get_main_queue(), ^{
                        YTProDLPresentManager(from);
                    });
                } @catch (__unused NSException *e) {}
            }]];
        }
        [sheet addAction:[UIAlertAction actionWithTitle:@"キャンセル"
                                                  style:UIAlertActionStyleCancel
                                                handler:nil]];
        // Required on iPad, harmless on iPhone.
        sheet.popoverPresentationController.sourceView = top.view;
        sheet.popoverPresentationController.sourceRect =
            CGRectMake(CGRectGetMidX(top.view.bounds),
                       CGRectGetMidY(top.view.bounds), 1, 1);
        sheet.popoverPresentationController.permittedArrowDirections = 0;
        [top presentViewController:sheet animated:YES completion:nil];
    } @catch (__unused NSException *e) {}
}

#pragma mark - Manager UI

@interface YTProDLJobCell : UITableViewCell
@property (nonatomic, copy) void (^cancelHandler)(void);
- (void)configureWithJob:(YTProDLJob *)job;
@end

@implementation YTProDLJobCell {
    UILabel *_titleLabel;
    UILabel *_detailLabel;
    UIProgressView *_progressView;
    UIButton *_cancelButton;
    NSLayoutConstraint *_cancelWidthConstraint;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style
              reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _titleLabel = [[UILabel alloc] init];
        _titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        _titleLabel.numberOfLines = 2;
        _detailLabel = [[UILabel alloc] init];
        _detailLabel.font =
            [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
        _detailLabel.textColor = UIColor.secondaryLabelColor;
        _detailLabel.numberOfLines = 2;
        _progressView = [[UIProgressView alloc]
            initWithProgressViewStyle:UIProgressViewStyleDefault];
        _cancelButton = [UIButton buttonWithType:UIButtonTypeSystem];
        [_cancelButton setTitle:@"キャンセル" forState:UIControlStateNormal];
        _cancelButton.titleLabel.font = [UIFont systemFontOfSize:13];
        _cancelButton.layer.borderWidth = 1;
        _cancelButton.layer.borderColor = UIColor.systemRedColor.CGColor;
        _cancelButton.layer.cornerRadius = 8;
        [_cancelButton setTitleColor:UIColor.systemRedColor
                            forState:UIControlStateNormal];
        _cancelButton.accessibilityLabel = @"ダウンロードをキャンセル";
        [_cancelButton addTarget:self action:@selector(cancelTapped)
                forControlEvents:UIControlEventTouchUpInside];
        for (UIView *view in @[_titleLabel, _detailLabel, _progressView,
                               _cancelButton]) {
            view.translatesAutoresizingMaskIntoConstraints = NO;
            [self.contentView addSubview:view];
        }
        _cancelWidthConstraint =
            [_cancelButton.widthAnchor constraintEqualToConstant:84];
        [NSLayoutConstraint activateConstraints:@[
            [_titleLabel.topAnchor
                constraintEqualToAnchor:self.contentView.topAnchor
                               constant:10],
            [_titleLabel.leadingAnchor
                constraintEqualToAnchor:self.contentView.leadingAnchor
                               constant:16],
            [_titleLabel.trailingAnchor
                constraintEqualToAnchor:_cancelButton.leadingAnchor
                               constant:-12],
            [_detailLabel.topAnchor
                constraintEqualToAnchor:_titleLabel.bottomAnchor constant:4],
            [_detailLabel.leadingAnchor
                constraintEqualToAnchor:_titleLabel.leadingAnchor],
            [_detailLabel.trailingAnchor
                constraintEqualToAnchor:_titleLabel.trailingAnchor],
            [_progressView.topAnchor
                constraintEqualToAnchor:_detailLabel.bottomAnchor constant:8],
            [_progressView.leadingAnchor
                constraintEqualToAnchor:_titleLabel.leadingAnchor],
            [_progressView.trailingAnchor
                constraintEqualToAnchor:_titleLabel.trailingAnchor],
            [_progressView.bottomAnchor
                constraintEqualToAnchor:self.contentView.bottomAnchor
                               constant:-10],
            [_cancelButton.trailingAnchor
                constraintEqualToAnchor:self.contentView.trailingAnchor
                               constant:-16],
            [_cancelButton.centerYAnchor
                constraintEqualToAnchor:self.contentView.centerYAnchor],
            [_cancelButton.heightAnchor constraintEqualToConstant:32],
            _cancelWidthConstraint,
        ]];
    }
    return self;
}

- (void)cancelTapped {
    if (self.cancelHandler) self.cancelHandler();
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.cancelHandler = nil;
}

- (void)configureWithJob:(YTProDLJob *)job {
    @try {
        _titleLabel.text = job.title.length > 0 ? job.title : job.videoID;
        NSMutableArray<NSString *> *detail = [NSMutableArray array];
        if (job.qualityLabel.length > 0) [detail addObject:job.qualityLabel];
        [detail addObject:YTProDLStatusText(job)];
        static NSDateFormatter *formatter = nil;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            formatter = [[NSDateFormatter alloc] init];
            formatter.locale =
                [NSLocale localeWithLocaleIdentifier:@"ja_JP"];
            formatter.dateFormat = @"M/d HH:mm";
        });
        if (job.createdAt)
            [detail addObject:[formatter stringFromDate:job.createdAt]];
        _detailLabel.text = [detail componentsJoinedByString:@" ・ "];
        BOOL showProgress =
            [job.status isEqualToString:kYTProDLStatusDownloading] ||
            [job.status isEqualToString:kYTProDLStatusMuxing];
        _progressView.hidden = !showProgress;
        _progressView.progress = job.progress >= 0 ? (float)job.progress : 0;
        BOOL cancellable = job.isCancellable;
        _cancelButton.hidden = !cancellable;
        _cancelWidthConstraint.constant = cancellable ? 84 : 0;
        self.accessibilityLabel = [NSString stringWithFormat:@"%@、%@",
            _titleLabel.text ?: @"", _detailLabel.text ?: @""];
    } @catch (__unused NSException *e) {}
}

@end

@implementation YTProDLManagerViewController {
    NSArray<YTProDLJob *> *_jobs;
    UILabel *_emptyLabel;
}

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"ダウンロード";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:@"閉じる" style:UIBarButtonItemStyleDone
               target:self action:@selector(closeTapped)];
    self.navigationItem.rightBarButtonItem = self.editButtonItem;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 76;
    [self.tableView registerClass:[YTProDLJobCell class]
           forCellReuseIdentifier:@"YTProDLJobCell"];

    _emptyLabel = [[UILabel alloc] init];
    _emptyLabel.text = @"ダウンロードはありません\n"
                        @"動画のダウンロードを開始すると、ここに表示されます。";
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.numberOfLines = 0;
    _emptyLabel.font =
        [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _emptyLabel.textColor = UIColor.secondaryLabelColor;

    [[NSNotificationCenter defaultCenter]
        addObserver:self selector:@selector(jobsChanged:)
               name:kYTProDLJobsChanged object:nil];
    _jobs = [[YTProDLManager sharedManager] jobsSnapshot];
    [self updateEmptyState];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [YTProDLManager sharedManager].managerViewController = self;
    _jobs = [[YTProDLManager sharedManager] jobsSnapshot];
    [self.tableView reloadData];
    [self updateEmptyState];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if ([YTProDLManager sharedManager].managerViewController == self)
        [YTProDLManager sharedManager].managerViewController = nil;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)updateEmptyState {
    BOOL empty = _jobs.count == 0;
    self.tableView.backgroundView = empty ? _emptyLabel : nil;
    self.tableView.separatorStyle = empty
        ? UITableViewCellSeparatorStyleNone
        : UITableViewCellSeparatorStyleSingleLine;
}

- (void)jobsChanged:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            NSArray<YTProDLJob *> *updated =
                [[YTProDLManager sharedManager] jobsSnapshot];
            BOOL sameRows = updated.count == _jobs.count;
            if (sameRows) {
                for (NSUInteger i = 0; i < updated.count; i++) {
                    if (![updated[i].jobID isEqualToString:_jobs[i].jobID]) {
                        sameRows = NO;
                        break;
                    }
                }
            }
            _jobs = updated;
            if (sameRows && !self.tableView.isEditing) {
                // Progress tick: refresh visible cells in place so an
                // in-progress swipe or scroll position is not disturbed.
                for (NSIndexPath *indexPath in
                     self.tableView.indexPathsForVisibleRows) {
                    if (indexPath.row >= (NSInteger)_jobs.count) continue;
                    YTProDLJobCell *cell = (YTProDLJobCell *)
                        [self.tableView cellForRowAtIndexPath:indexPath];
                    if ([cell isKindOfClass:[YTProDLJobCell class]])
                        [cell configureWithJob:_jobs[indexPath.row]];
                }
            } else {
                [self.tableView reloadData];
            }
            [self updateEmptyState];
        } @catch (__unused NSException *e) {}
    });
}

#pragma mark UITableViewDataSource / Delegate

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView
 numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)_jobs.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    YTProDLJobCell *cell = [tableView
        dequeueReusableCellWithIdentifier:@"YTProDLJobCell"
                             forIndexPath:indexPath];
    if (indexPath.row < (NSInteger)_jobs.count) {
        YTProDLJob *job = _jobs[indexPath.row];
        [cell configureWithJob:job];
        cell.cancelHandler = ^{
            [[YTProDLManager sharedManager] cancelJob:job];
        };
    }
    return cell;
}

- (BOOL)tableView:(UITableView *)tableView
    canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    return YES;
}

- (void)tableView:(UITableView *)tableView
    commitEditingStyle:(UITableViewCellEditingStyle)editingStyle
     forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle == UITableViewCellEditingStyleDelete &&
        indexPath.row < (NSInteger)_jobs.count) {
        [[YTProDLManager sharedManager] deleteJob:_jobs[indexPath.row]];
    }
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView
    trailingSwipeActionsConfigurationForRowAtIndexPath:
        (NSIndexPath *)indexPath {
    if (indexPath.row >= (NSInteger)_jobs.count) return nil;
    YTProDLJob *job = _jobs[indexPath.row];
    UIContextualAction *delete = [UIContextualAction
        contextualActionWithStyle:UIContextualActionStyleDestructive
                            title:@"削除"
                          handler:^(UIContextualAction *action,
                                    UIView *sourceView,
                                    void (^completion)(BOOL)) {
        [[YTProDLManager sharedManager] deleteJob:job];
        if (completion) completion(YES);
    }];
    return [UISwipeActionsConfiguration
        configurationWithActions:@[delete]];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView
    leadingSwipeActionsConfigurationForRowAtIndexPath:
        (NSIndexPath *)indexPath {
    if (indexPath.row >= (NSInteger)_jobs.count) return nil;
    YTProDLJob *job = _jobs[indexPath.row];
    if (![job.kind isEqualToString:@"audio"] ||
        ![job.status isEqualToString:kYTProDLStatusCompleted])
        return nil;
    __weak typeof(self) weakSelf = self;
    UIContextualAction *share = [UIContextualAction
        contextualActionWithStyle:UIContextualActionStyleNormal
                            title:@"共有"
                          handler:^(UIContextualAction *action,
                                    UIView *sourceView,
                                    void (^completion)(BOOL)) {
        if (completion) completion(YES);
        YTProDLShareAudioJob(job, weakSelf);
    }];
    share.backgroundColor = UIColor.systemBlueColor;
    return [UISwipeActionsConfiguration
        configurationWithActions:@[share]];
}

- (void)tableView:(UITableView *)tableView
    didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row >= (NSInteger)_jobs.count) return;
    YTProDLJob *job = _jobs[indexPath.row];
    @try {
        if ([job.kind isEqualToString:@"audio"] &&
            [job.status isEqualToString:kYTProDLStatusCompleted]) {
            YTProDLShareAudioJob(job, self);
        } else if ([job.status isEqualToString:kYTProDLStatusFailed]) {
            YTProDLShowAlert(@"ダウンロード失敗",
                job.errorMessage.length > 0
                    ? job.errorMessage
                    : @"ダウンロードに失敗しました。",
                self);
        }
    } @catch (__unused NSException *e) {}
}

@end

#pragma mark - Exported entry points

static void YTProDLPresentManagerAttempt(UIViewController *from,
                                         NSInteger attempt) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            UIViewController *top = YTProDLTopViewController(from);
            if (!top) return;
            if ([top isKindOfClass:[YTProDLManagerViewController class]])
                return;
            if ([top isKindOfClass:[UINavigationController class]] &&
                [[(UINavigationController *)top topViewController]
                    isKindOfClass:[YTProDLManagerViewController class]])
                return;
            if ([top isKindOfClass:[UIAlertController class]]) {
                // e.g. the quality sheet is still dismissing; retry for a
                // few seconds, then give up rather than popping the
                // manager up much later over unrelated UI.
                if (attempt < 6) {
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                                 (int64_t)(0.5 * NSEC_PER_SEC)),
                                   dispatch_get_main_queue(), ^{
                        YTProDLPresentManagerAttempt(from, attempt + 1);
                    });
                }
                return;
            }
            YTProDLManagerViewController *managerVC =
                [[YTProDLManagerViewController alloc] init];
            UINavigationController *nav = [[UINavigationController alloc]
                initWithRootViewController:managerVC];
            nav.modalPresentationStyle = UIModalPresentationPageSheet;
            [top presentViewController:nav animated:YES completion:nil];
        } @catch (__unused NSException *e) {}
    });
}

void YTProDLPresentManager(UIViewController *from) {
    YTProDLPresentManagerAttempt(from, 0);
}

void YTProDLStartForVideoID(NSString *videoID, NSString *title,
                            UIViewController *from) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            NSString *trimmedID = [videoID
                stringByTrimmingCharactersInSet:
                    [NSCharacterSet whitespaceAndNewlineCharacterSet]];
            NSCharacterSet *allowed = [NSCharacterSet
                characterSetWithCharactersInString:
                    @"ABCDEFGHIJKLMNOPQRSTUVWXYZ"
                    @"abcdefghijklmnopqrstuvwxyz0123456789_-"];
            BOOL valid = trimmedID.length == 11 &&
                [trimmedID rangeOfCharacterFromSet:allowed.invertedSet]
                    .location == NSNotFound;
            if (!valid) {
                YTProDLShowAlert(@"YouTubePro",
                    @"動画を再生してからもう一度試してください。", from);
                return;
            }

            UIViewController *top = YTProDLTopViewController(from);
            __block BOOL fetchCancelled = NO;
            UIAlertController *loading = nil;
            if (top && ![top isKindOfClass:[UIAlertController class]]) {
                loading = [UIAlertController
                    alertControllerWithTitle:@"YouTubePro"
                                     message:@"画質を取得中…"
                              preferredStyle:UIAlertControllerStyleAlert];
                [loading addAction:[UIAlertAction
                    actionWithTitle:@"キャンセル"
                              style:UIAlertActionStyleCancel
                            handler:^(__unused UIAlertAction *action) {
                        fetchCancelled = YES;
                    }]];
                [top presentViewController:loading
                                  animated:YES completion:nil];
            }

            YTProDLFetchPlayer(trimmedID,
                ^(NSDictionary *json, NSString *errorMessage) {
                if (fetchCancelled) return;
                void (^continueFlow)(void) = ^{
                    if (fetchCancelled) return;
                    if (!json) {
                        YTProDLShowAlert(@"YouTubePro",
                            errorMessage.length > 0
                                ? errorMessage
                                : @"動画情報を取得できませんでした。",
                            from);
                        return;
                    }
                    NSString *resolvedTitle = title;
                    if (resolvedTitle.length == 0) {
                        NSDictionary *details =
                            [json[@"videoDetails"]
                                isKindOfClass:[NSDictionary class]]
                                ? json[@"videoDetails"] : nil;
                        resolvedTitle =
                            YTProDLStringValue(details[@"title"]);
                    }
                    NSArray<NSDictionary *> *choices =
                        YTProDLBuildChoices(json);
                    if (choices.count == 0) {
                        YTProDLShowAlert(@"YouTubePro",
                            @"ダウンロードできる形式が見つかりませんでした。",
                            from);
                        return;
                    }
                    YTProDLPresentQualityPicker(trimmedID, resolvedTitle,
                                                choices, from);
                };
                if (loading.presentingViewController) {
                    [loading dismissViewControllerAnimated:YES
                                                completion:continueFlow];
                } else {
                    continueFlow();
                }
            });
        } @catch (__unused NSException *e) {
            YTProDLShowAlert(@"YouTubePro",
                             @"ダウンロードを開始できませんでした。", from);
        }
    });
}
