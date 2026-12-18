//
//  WebBrowserRegistration.h
//  Reynard
//

@import Foundation;

NS_ASSUME_NONNULL_BEGIN

/// YES when this build can re-register itself as a web browser: installed through
/// TrollStore (so TrollStore's root helper exists) and allowed to spawn a root process.
BOOL webBrowserRegistrationAvailable(void);

/// YES when LaunchServices currently treats this app as a web browser, which is what
/// makes it appear under Settings > Default Browser App.
BOOL isRegisteredAsWebBrowser(void);

/// Spawns this app as root to put the `http` and `https` URL schemes back in Info.plist
/// (TrollStore strips schemes that system apps already claim) and re-registers the app.
/// Blocks until the child exits. Returns 0 on success.
int registerAsWebBrowser(void);

/// YES when this build is allowed to change the default browser itself
/// (it carries the changedefaulthandlers entitlement).
BOOL canSetDefaultWebBrowserDirectly(void);

/// Makes this app the default web browser. Call after `registerAsWebBrowser`, since iOS
/// only accepts apps it already treats as browsers. The completion runs on an arbitrary queue.
void setAsDefaultWebBrowser(void (^completion)(BOOL success));

/// Entry point for the root child. Call at the very top of main when
/// `webBrowserRegistrationArgument` is the first argument; never returns.
extern NSString *const webBrowserRegistrationArgument;
void runWebBrowserRegistrationAsRootIfRequested(int argc, char *_Nullable *_Nonnull argv);

NS_ASSUME_NONNULL_END
