//
//  WebBrowserRegistration.m
//  Reynard
//

#import "WebBrowserRegistration.h"
#import "Utils.h"

#include <spawn.h>
#include <sys/wait.h>
#include <unistd.h>

NSString *const webBrowserRegistrationArgument = @"--register-web-browser";

static NSString *const kTrollStoreBundleIdentifier = @"com.opa334.TrollStore";

// Private LaunchServices API, only used through the runtime.
@interface LSApplicationProxy : NSObject
+ (instancetype)applicationProxyForIdentifier:(NSString *)identifier;
@property (readonly) NSURL *bundleURL;
@end

@interface LSApplicationWorkspace : NSObject
+ (instancetype)defaultWorkspace;
// The completion receives a success flag first and the error second.
- (void)setDefaultWebBrowserToApplicationRecord:(id)record completionHandler:(void (^)(BOOL success, NSError *_Nullable error))completionHandler;
@end

@interface LSApplicationRecord : NSObject
- (instancetype)initWithBundleIdentifier:(NSString *)bundleIdentifier allowPlaceholder:(BOOL)allowPlaceholder error:(NSError **)error;
@property (readonly) BOOL isWebBrowser;
@end

static NSString *trollStoreHelperPath(void) {
    LSApplicationProxy *proxy = [NSClassFromString(@"LSApplicationProxy") applicationProxyForIdentifier:kTrollStoreBundleIdentifier];
    NSString *path = [proxy.bundleURL.path stringByAppendingPathComponent:@"trollstorehelper"];
    return [NSFileManager.defaultManager fileExistsAtPath:path] ? path : nil;
}

BOOL webBrowserRegistrationAvailable(void) {
    NSString *marker = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"../_TrollStore"];
    return access(marker.fileSystemRepresentation, F_OK) == 0
        && getEntitlementValue(@"com.apple.private.persona-mgmt")
        && getEntitlementValue(@"com.apple.private.security.no-sandbox")
        && trollStoreHelperPath() != nil;
}

BOOL isRegisteredAsWebBrowser(void) {
    NSString *identifier = NSBundle.mainBundle.bundleIdentifier;
    if (!identifier) return NO;
    LSApplicationRecord *record = [[NSClassFromString(@"LSApplicationRecord") alloc] initWithBundleIdentifier:identifier allowPlaceholder:NO error:nil];
    return record.isWebBrowser;
}

int registerAsWebBrowser(void) {
    NSString *executable = NSBundle.mainBundle.executablePath;
    if (!executable) return -1;
    return spawnRoot(executable, @[webBrowserRegistrationArgument]);
}

BOOL canSetDefaultWebBrowserDirectly(void) {
    return getEntitlementValue(@"com.apple.private.launchservices.changedefaulthandlers");
}

void setAsDefaultWebBrowser(void (^completion)(BOOL success)) {
    NSString *identifier = NSBundle.mainBundle.bundleIdentifier;
    id record = identifier ? [[NSClassFromString(@"LSApplicationRecord") alloc] initWithBundleIdentifier:identifier allowPlaceholder:NO error:nil] : nil;
    if (!record || !canSetDefaultWebBrowserDirectly()) {
        completion(NO);
        return;
    }
    [[NSClassFromString(@"LSApplicationWorkspace") defaultWorkspace] setDefaultWebBrowserToApplicationRecord:record completionHandler:^(BOOL success, NSError *error) {
        completion(success && error == nil);
    }];
}

static BOOL addWebSchemes(NSString *plistPath) {
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithContentsOfFile:plistPath];
    if (!info) return NO;

    NSMutableSet<NSString *> *schemes = [NSMutableSet set];
    for (NSDictionary *type in info[@"CFBundleURLTypes"]) {
        for (NSString *scheme in type[@"CFBundleURLSchemes"] ?: @[]) [schemes addObject:scheme.lowercaseString];
    }
    if ([schemes containsObject:@"http"] && [schemes containsObject:@"https"]) return YES;

    NSMutableArray *types = [(info[@"CFBundleURLTypes"] ?: @[]) mutableCopy];
    [types addObject:@{
        @"CFBundleURLName": @"Web site URL",
        @"CFBundleTypeRole": @"Viewer",
        @"CFBundleURLSchemes": @[@"http", @"https"],
    }];
    info[@"CFBundleURLTypes"] = types;

    NSData *data = [NSPropertyListSerialization dataWithPropertyList:info format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    return data && [data writeToFile:plistPath options:NSDataWritingAtomic error:nil];
}

// Runs as uid 0.
static int registerAsRoot(void) {
    if (getuid() != 0) return 1;

    NSString *bundlePath = NSBundle.mainBundle.bundlePath;
    if (!addWebSchemes([bundlePath stringByAppendingPathComponent:@"Info.plist"])) return 2;

    // TrollStore's own helper performs the full registration (as a User app) from the
    // Info.plist on disk, the same way it registers every app it installs.
    NSString *helper = trollStoreHelperPath();
    if (!helper) return 3;

    char *const arguments[] = {
        (char *)helper.fileSystemRepresentation,
        "modify-registration",
        (char *)bundlePath.fileSystemRepresentation,
        "User",
        NULL,
    };
    pid_t pid = 0;
    if (posix_spawn(&pid, helper.fileSystemRepresentation, NULL, NULL, arguments, NULL) != 0) return 4;

    int status = 0;
    while (waitpid(pid, &status, 0) == -1) {
        if (errno != EINTR) return 5;
    }
    return WIFEXITED(status) && WEXITSTATUS(status) == 0 ? 0 : 6;
}

void runWebBrowserRegistrationAsRootIfRequested(int argc, char *_Nullable *_Nonnull argv) {
    if (argc < 2 || strcmp(argv[1], webBrowserRegistrationArgument.UTF8String) != 0) return;
    @autoreleasepool {
        exit(registerAsRoot());
    }
}
