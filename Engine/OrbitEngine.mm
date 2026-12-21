#import "OrbitEngine.h"
#include <crt_externs.h>
#include "include/cef_app.h"
#include "include/cef_application_mac.h"
#include "include/cef_client.h"
#include "include/wrapper/cef_library_loader.h"

@interface OrbitApplication : NSApplication <CefAppProtocol>
@property(nonatomic, getter=isHandlingSendEvent) BOOL handlingSendEvent;
@property(nonatomic, copy) void (^requestQuit)(void);
@end

@implementation OrbitApplication
- (void)sendEvent:(NSEvent *)event {
  CefScopedSendingEvent scope;
  [super sendEvent:event];
}
- (void)terminate:(id)sender {
  // NSApplication's default exit would skip CefShutdown.
  if (self.requestQuit) self.requestQuit();
}
@end

class Runtime final : public CefApp, public CefBrowserProcessHandler {
 public:
  explicit Runtime(dispatch_block_t ready) : ready_(ready) {}
  CefRefPtr<CefBrowserProcessHandler> GetBrowserProcessHandler() override { return this; }
  void OnContextInitialized() override {
    dispatch_async(dispatch_get_main_queue(), ready_);
  }
 private:
  dispatch_block_t ready_;
  IMPLEMENT_REFCOUNTING(Runtime);
};

int OrbitRun(NSString *root, dispatch_block_t ready, dispatch_block_t requestQuit) {
  CefScopedLibraryLoader loader;
  if (!loader.LoadInMain()) return 1;
  @autoreleasepool {
    OrbitApplication *app = (OrbitApplication *)[OrbitApplication sharedApplication];
    if (![app isKindOfClass:OrbitApplication.class]) return 1;
    app.requestQuit = requestQuit;
    CefSettings settings;
    settings.command_line_args_disabled = true;
    // Keep CEF from opening ~/Library/Logs/Orbit_debug.log, even during tests.
    settings.log_severity = LOGSEVERITY_DISABLE;
    CefString(&settings.log_file) = [root stringByAppendingPathComponent:@"debug.log"].UTF8String;
    CefString(&settings.root_cache_path) = root.UTF8String;
    CefString(&settings.cache_path) = [root stringByAppendingPathComponent:@"Default"].UTF8String;
    CefMainArgs args(*_NSGetArgc(), *_NSGetArgv());
    if (!CefInitialize(args, settings, new Runtime(ready), nullptr)) return CefGetExitCode();
    CefRunMessageLoop();
    app.requestQuit = nil;
    CefShutdown();
  }
  return 0;
}

void OrbitFinish(void) {
  dispatch_async(dispatch_get_main_queue(), ^{ CefQuitMessageLoop(); });
}

@interface OrbitPage ()
@property(nonatomic, copy) NSString *address;
@property(nonatomic, copy) NSString *title;
@property(nonatomic, copy, nullable) NSString *failure;
@property(nonatomic) BOOL loading;
@property(nonatomic) BOOL canGoBack;
@property(nonatomic) BOOL canGoForward;
- (void)finishedClosing;
@end

static NSString *Text(const CefString& text) {
  return [NSString stringWithUTF8String:text.ToString().c_str()] ?: @"";
}

class PageClient final : public CefClient, public CefDisplayHandler,
                         public CefLoadHandler, public CefLifeSpanHandler,
                         public CefRequestHandler, public CefFocusHandler, public CefDownloadHandler {
 public:
  explicit PageClient(OrbitPage *page, NSView *parent) : page_(page), parent_(parent) {}
  CefRefPtr<CefDisplayHandler> GetDisplayHandler() override { return this; }
  CefRefPtr<CefLoadHandler> GetLoadHandler() override { return this; }
  CefRefPtr<CefLifeSpanHandler> GetLifeSpanHandler() override { return this; }
  CefRefPtr<CefRequestHandler> GetRequestHandler() override { return this; }
  CefRefPtr<CefFocusHandler> GetFocusHandler() override { return this; }

  CefRefPtr<CefDownloadHandler> GetDownloadHandler() override { return this; }
  bool OnBeforeDownload(CefRefPtr<CefBrowser>, CefRefPtr<CefDownloadItem>,
                        const CefString& suggested, CefRefPtr<CefBeforeDownloadCallback> callback) override {
    // Suggest the user's Downloads folder and still require Save As confirmation.
    NSURL *folder = [NSFileManager.defaultManager URLsForDirectory:NSDownloadsDirectory
                                                        inDomains:NSUserDomainMask].firstObject;
    NSString *name = Text(suggested).lastPathComponent;
    if (!folder || !name.length || [name isEqualToString:@"/"] ||
        [name isEqualToString:@"."] || [name isEqualToString:@".."]) return false;
    NSString *path = [folder URLByAppendingPathComponent:name isDirectory:NO].path;
    callback->Continue(CefString(path.UTF8String), true);
    return true;
  }
  void OnDownloadUpdated(CefRefPtr<CefBrowser>, CefRefPtr<CefDownloadItem> item,
                         CefRefPtr<CefDownloadItemCallback>) override {
    auto update = page_.transfer;
    if (!update || !item->IsValid()) return;
    int progress = item->IsComplete() ? 100 :
        (item->IsCanceled() || item->IsInterrupted() ? -2 : item->GetPercentComplete());
    update(item->GetId(), Text(item->GetSuggestedFileName()), Text(item->GetFullPath()),
           progress, item->IsComplete());
  }

  bool OnSetFocus(CefRefPtr<CefBrowser>, FocusSource source) override {
    return [parent_ isHiddenOrHasHiddenAncestor] || source == FOCUS_SOURCE_NAVIGATION;
  }
  void OnAddressChange(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame> frame,
                       const CefString& url) override {
    if (!frame->IsMain()) return;
    page_.address = Text(url);
    notify();
  }
  void OnTitleChange(CefRefPtr<CefBrowser>, const CefString& title) override {
    page_.title = Text(title);
    notify();
  }
  void OnLoadingStateChange(CefRefPtr<CefBrowser>, bool loading,
                            bool back, bool forward) override {
    if (loading) page_.failure = nil;
    page_.loading = loading;
    page_.canGoBack = back;
    page_.canGoForward = forward;
    notify();
  }
  void OnLoadError(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame> frame,
                   ErrorCode error, const CefString& message, const CefString& url) override {
    if (!frame->IsMain() || error == ERR_ABORTED) return;
    page_.address = Text(url);
    page_.failure = Text(message);
    notify();
  }

  bool OnBeforePopup(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>, int,
                     const CefString& url, const CefString&, WindowOpenDisposition,
                     bool gesture, const CefPopupFeatures&, CefWindowInfo&,
                     CefRefPtr<CefClient>&, CefBrowserSettings&,
                     CefRefPtr<CefDictionaryValue>&, bool*) override {
    return redirect(url, gesture);
  }
  bool OnOpenURLFromTab(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>,
                        const CefString& url, WindowOpenDisposition, bool gesture) override {
    return redirect(url, gesture);
  }

  bool DoClose(CefRefPtr<CefBrowser> browser) override {
    // CEF's default performClose: would close every tab sharing this NSWindow.
    // Releasing just this host view triggers WindowDestroyed on macOS.
    NSView *view = CAST_CEF_WINDOW_HANDLE_TO_NSVIEW(browser->GetHost()->GetWindowHandle());
    dispatch_async(dispatch_get_main_queue(), ^{ [view removeFromSuperview]; });
    return true;
  }
  void OnBeforeClose(CefRefPtr<CefBrowser>) override {
    [page_ finishedClosing];
    page_ = nil;
  }

 private:
  void notify() {
    dispatch_block_t block = page_.changed;
    if (block) block();
  }
  bool redirect(const CefString& url, bool gesture) {
    NSString *target = Text(url);
    auto open = page_.openTab;
    if (gesture && open && target.length)
      dispatch_async(dispatch_get_main_queue(), ^{ open(target); });
    return true;
  }
  __weak OrbitPage *page_;
  __weak NSView *parent_;
  IMPLEMENT_REFCOUNTING(PageClient);
};

@implementation OrbitPage {
  CefRefPtr<CefBrowser> _browser;
}
- (BOOL)attach:(NSView *)parent address:(NSString *)address {
  self.address = address;
  self.title = @"";
  CefWindowInfo info;
  info.SetAsChild(CAST_NSVIEW_TO_CEF_WINDOW_HANDLE(parent),
                  CefRect(0, 0, (int)parent.bounds.size.width, (int)parent.bounds.size.height));
  info.runtime_style = CEF_RUNTIME_STYLE_ALLOY;
  CefRefPtr<CefRequestContext> context;
  if (self.ephemeral) {
    context = CefRequestContext::CreateContext(CefRequestContextSettings(), nullptr);
    if (!context || !context->GetCachePath().empty()) return false;
  }
  _browser = CefBrowserHost::CreateBrowserSync(info, new PageClient(self, parent),
      CefString(address.UTF8String), CefBrowserSettings(), nullptr, context);
  return _browser != nullptr;
}
- (void)navigate:(NSString *)address {
  if (_browser) _browser->GetMainFrame()->LoadURL(CefString(address.UTF8String));
}
- (void)back { if (_browser) _browser->GoBack(); }
- (void)forward { if (_browser) _browser->GoForward(); }
- (void)reload { if (_browser) _browser->Reload(); }
- (void)stop { if (_browser) _browser->StopLoad(); }
- (void)focus { if (_browser) _browser->GetHost()->SetFocus(true); }
- (void)close { if (_browser) _browser->GetHost()->CloseBrowser(false); }
- (void)discard { if (_browser) _browser->GetHost()->CloseBrowser(true); }
- (void)finishedClosing {
  _browser = nullptr;
  self.changed = nil;
  self.openTab = nil;
  if (self.closed) dispatch_async(dispatch_get_main_queue(), self.closed);
  self.closed = nil;
}
@end
