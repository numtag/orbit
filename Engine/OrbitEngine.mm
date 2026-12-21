#import "OrbitEngine.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <cmath>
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
  void OnBeforeCommandLineProcessing(const CefString& process,
                                    CefRefPtr<CefCommandLine> command) override {
    command->AppendSwitch("disable-notifications");
    if (process.empty()) {
      auto disabled = command->GetSwitchValue("disable-features").ToString();
      if (!disabled.empty()) disabled += ",";
      command->AppendSwitchWithValue("disable-features", disabled + "SystemNotifications");
    }
  }
  void OnContextInitialized() override {
    dispatch_async(dispatch_get_main_queue(), ready_);
  }
 private:
  dispatch_block_t ready_;
  IMPLEMENT_REFCOUNTING(Runtime);
};

int OrbitRun(NSString *root, NSString *keychainService, dispatch_block_t ready, dispatch_block_t requestQuit) {
  CefScopedLibraryLoader loader;
  if (!loader.LoadInMain()) return 1;
  @autoreleasepool {
    OrbitApplication *app = (OrbitApplication *)[OrbitApplication sharedApplication];
    if (![app isKindOfClass:OrbitApplication.class]) return 1;
    app.requestQuit = requestQuit;
    CefSettings settings;
    settings.command_line_args_disabled = true;
    CefString(&settings.keychain_service_name) = keychainService.UTF8String;
    CefString(&settings.keychain_account_name) = "Orbit";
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


namespace {
using Setting = cef_content_setting_types_t;
static Setting ContentType(NSString *key) {
  if ([key isEqualToString:@"scripts"]) return CEF_CONTENT_SETTING_TYPE_JAVASCRIPT;
  if ([key isEqualToString:@"images"]) return CEF_CONTENT_SETTING_TYPE_IMAGES;
  if ([key isEqualToString:@"sound"]) return CEF_CONTENT_SETTING_TYPE_SOUND;
  return CEF_CONTENT_SETTING_TYPE_COOKIES;
}

class CacheCompletion final : public CefCompletionCallback {
 public:
  explicit CacheCompletion(dispatch_block_t done) : done_(done) {}
  void OnComplete() override { dispatch_async(dispatch_get_main_queue(), done_); }
 private:
  dispatch_block_t done_;
  IMPLEMENT_REFCOUNTING(CacheCompletion);
};
class CookieCompletion final : public CefDeleteCookiesCallback {
 public:
  explicit CookieCompletion(void (^done)(int)) : done_(done) {}
  void OnComplete(int count) override {
    auto completion = done_;
    dispatch_async(dispatch_get_main_queue(), ^{ completion(count); });
  }
 private:
  void (^done_)(int);
  IMPLEMENT_REFCOUNTING(CookieCompletion);
};
}  // namespace

void OrbitSetDefaults(BOOL scripts, BOOL images, BOOL sound, BOOL cookies) {
  auto context = CefRequestContext::GetGlobalContext();
  auto set = [&](Setting type, BOOL allowed) {
    context->SetContentSetting({}, {}, type, allowed ? CEF_CONTENT_SETTING_VALUE_ALLOW
                                                    : CEF_CONTENT_SETTING_VALUE_BLOCK);
  };
  set(CEF_CONTENT_SETTING_TYPE_NOTIFICATIONS, false);
  set(CEF_CONTENT_SETTING_TYPE_JAVASCRIPT, scripts);
  set(CEF_CONTENT_SETTING_TYPE_IMAGES, images);
  set(CEF_CONTENT_SETTING_TYPE_SOUND, sound);
  set(CEF_CONTENT_SETTING_TYPE_COOKIES, cookies);
}

void OrbitClearCache(dispatch_block_t done) {
  CefRequestContext::GetGlobalContext()->ClearHttpCache(new CacheCompletion(done));
}

void OrbitClearCookies(void (^done)(int)) {
  auto manager = CefRequestContext::GetGlobalContext()->GetCookieManager(nullptr);
  if (!manager || !manager->DeleteCookies({}, {}, new CookieCompletion(done))) done(-1);
}

// Only the chosen command ID crosses back into CEF. Never retain CEF's menu model.
@interface OrbitMenuTarget : NSObject
@property(nonatomic) NSInteger choice;
@end
@implementation OrbitMenuTarget
- (void)choose:(NSMenuItem *)sender { self.choice = sender.tag; }
@end

static void AddMenuCommand(NSMenu *menu, OrbitMenuTarget *target, NSString *title, int tag, BOOL enabled) {
  NSMenuItem *entry = [menu addItemWithTitle:title action:@selector(choose:) keyEquivalent:@""];
  entry.target = target;
  entry.enabled = enabled;
  entry.tag = tag;
}

static NSMenu *NativeMenu(CefRefPtr<CefMenuModel> model, OrbitMenuTarget *target) {
  NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
  menu.autoenablesItems = NO;
  for (size_t i = 0; i < model->GetCount(); ++i) {
    if (!model->IsVisibleAt(i)) continue;
    auto type = model->GetTypeAt(i);
    if (type == MENUITEMTYPE_SEPARATOR) {
      [menu addItem:NSMenuItem.separatorItem];
      continue;
    }
    NSString *label = [Text(model->GetLabelAt(i)) stringByReplacingOccurrencesOfString:@"&" withString:@""];
    AddMenuCommand(menu, target, label, model->GetCommandIdAt(i), model->IsEnabledAt(i));
    if (type == MENUITEMTYPE_SUBMENU) menu.itemArray.lastObject.submenu = NativeMenu(model->GetSubMenuAt(i), target);
    if (type == MENUITEMTYPE_CHECK || type == MENUITEMTYPE_RADIO)
      menu.itemArray.lastObject.state = model->IsCheckedAt(i) ? NSControlStateValueOn : NSControlStateValueOff;
  }
  return menu;
}

class PageClient final : public CefClient, public CefDisplayHandler,
                         public CefLoadHandler, public CefLifeSpanHandler,
                         public CefRequestHandler, public CefFocusHandler, public CefDownloadHandler,
                         public CefFindHandler, public CefContextMenuHandler,
                         public CefJSDialogHandler, public CefDialogHandler {
 public:
  explicit PageClient(OrbitPage *page, NSView *parent) : page_(page), parent_(parent) {}
  CefRefPtr<CefDisplayHandler> GetDisplayHandler() override { return this; }
  CefRefPtr<CefLoadHandler> GetLoadHandler() override { return this; }
  CefRefPtr<CefLifeSpanHandler> GetLifeSpanHandler() override { return this; }
  CefRefPtr<CefRequestHandler> GetRequestHandler() override { return this; }
  CefRefPtr<CefFocusHandler> GetFocusHandler() override { return this; }

  CefRefPtr<CefFindHandler> GetFindHandler() override { return this; }
  CefRefPtr<CefContextMenuHandler> GetContextMenuHandler() override { return this; }
  CefRefPtr<CefJSDialogHandler> GetJSDialogHandler() override { return this; }
  CefRefPtr<CefDialogHandler> GetDialogHandler() override { return this; }

  void OnStatusMessage(CefRefPtr<CefBrowser>, const CefString& value) override {
    auto preview = page_.linkPreview;
    if (preview && ![parent_ isHiddenOrHasHiddenAncestor]) preview(Text(value));
  }

  void OnLoadingProgressChange(CefRefPtr<CefBrowser>, double fraction) override {
    auto progress = page_.progress;
    if (progress) progress(fraction);
  }

  void OnFindResult(CefRefPtr<CefBrowser>, int identifier, int count, const CefRect&,
                    int active, bool finalUpdate) override {
    // Match count and active selection can arrive in separate updates.
    if (identifier != findID_) {
      findID_ = identifier;
      findCount_ = 0;
      findActive_ = 0;
    }
    if (count >= 0) findCount_ = count;
    if (active >= 0) findActive_ = active;
    auto matches = page_.matches;
    if (matches && finalUpdate) matches(findActive_, findCount_);
  }

  bool RunContextMenu(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>,
                      CefRefPtr<CefContextMenuParams> params, CefRefPtr<CefMenuModel> model,
                      CefRefPtr<CefRunContextMenuCallback> callback) override {
    NSView *view = parent_;
    if (!view.window || [view isHiddenOrHasHiddenAncestor]) { callback->Cancel(); return true; }
    OrbitMenuTarget *target = [OrbitMenuTarget new];
    target.choice = -1;
    NSMenu *menu = NativeMenu(model, target);
    NSString *link = Text(params->GetLinkUrl());
    if (menu.numberOfItems) [menu addItem:NSMenuItem.separatorItem];
    if (link.length) {
      AddMenuCommand(menu, target, @"Open Link in New Tab", -2, YES);
      AddMenuCommand(menu, target, @"Copy Link", -3, YES);
    }
    AddMenuCommand(menu, target, @"Site Settings…", -4, YES);
    NSPoint point = NSMakePoint(params->GetXCoord(), params->GetYCoord());
    if (!view.flipped) point.y = view.bounds.size.height - point.y;
    auto open = page_.openTab;
    auto settings = page_.siteSettings;
    dispatch_async(dispatch_get_main_queue(), ^{
      if (view.window && ![view isHiddenOrHasHiddenAncestor])
        [menu popUpMenuPositioningItem:nil atLocation:point inView:view];
      if (target.choice >= 0) {
        callback->Continue((int)target.choice, EVENTFLAG_NONE);
        return;
      }
      callback->Cancel();
      if (target.choice == -2 && open) open(link, true);
      if (target.choice == -3) {
        [NSPasteboard.generalPasteboard clearContents];
        [NSPasteboard.generalPasteboard setString:link forType:NSPasteboardTypeString];
      }
      if (target.choice == -4 && settings) settings();
    });
    return true;
  }

  bool OnJSDialog(CefRefPtr<CefBrowser>, const CefString& origin, JSDialogType type,
                  const CefString& message, const CefString& initial,
                  CefRefPtr<CefJSDialogCallback> callback, bool& suppress) override {
    NSWindow *window = parent_.window;
    if (!window || [parent_ isHiddenOrHasHiddenAncestor] || window.attachedSheet || dialog_) {
      suppress = true;
      return false;
    }
    NSAlert *alert = [NSAlert new];
    alert.messageText = [NSURL URLWithString:Text(origin)].host ?: @"Website";
    alert.informativeText = Text(message);
    [alert addButtonWithTitle:@"OK"];
    if (type != JSDIALOGTYPE_ALERT) [alert addButtonWithTitle:@"Cancel"];
    NSTextField *text = nil;
    if (type == JSDIALOGTYPE_PROMPT) {
      text = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 300, 24)];
      text.stringValue = Text(initial);
      alert.accessoryView = text;
      alert.window.initialFirstResponder = text;
    }
    dialog_ = alert.window;
    [alert beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
      callback->Continue(response == NSAlertFirstButtonReturn, CefString((text.stringValue ?: @"").UTF8String));
    }];
    return true;
  }

  bool OnBeforeUnloadDialog(CefRefPtr<CefBrowser>, const CefString&, bool reload,
                            CefRefPtr<CefJSDialogCallback> callback) override {
    NSWindow *window = parent_.window;
    if (!window) { callback->Continue(true, {}); return true; }
    NSAlert *alert = [NSAlert new];
    alert.messageText = reload ? @"Reload this page?" : @"Leave this page?";
    NSString *host = [NSURL URLWithString:page_.address].host ?: @"This website";
    alert.informativeText = [host stringByAppendingString:@" may have unsaved changes."];
    [alert addButtonWithTitle:@"Cancel"];
    [alert addButtonWithTitle:reload ? @"Reload" : @"Leave"];
    auto cancelled = page_.closeCancelled;
    dialog_ = alert.window;
    [alert beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
      bool leave = response == NSAlertSecondButtonReturn;
      if (!leave && cancelled) cancelled();
      callback->Continue(leave, {});
    }];
    return true;
  }
  void OnResetDialogState(CefRefPtr<CefBrowser>) override {
    NSWindow *dialog = dialog_;
    if (dialog.sheetParent) [dialog.sheetParent endSheet:dialog returnCode:NSModalResponseCancel];
    dialog_ = nil;
  }

  bool OnFileDialog(CefRefPtr<CefBrowser>, FileDialogMode mode, const CefString&,
                    const CefString& path, const std::vector<CefString>& filters,
                    const std::vector<CefString>&, const std::vector<CefString>&,
                    CefRefPtr<CefFileDialogCallback> callback) override {
    NSWindow *window = parent_.window;
    if (!window || [parent_ isHiddenOrHasHiddenAncestor]) { callback->Cancel(); return true; }
    if (mode == FILE_DIALOG_SAVE) {
      NSSavePanel *panel = NSSavePanel.savePanel;
      panel.directoryURL = [NSFileManager.defaultManager URLsForDirectory:NSDownloadsDirectory
                                                                inDomains:NSUserDomainMask].firstObject;
      panel.nameFieldStringValue = Text(path).lastPathComponent;
      panel.extensionHidden = NO;
      [panel beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
        if (response == NSModalResponseOK && panel.URL.isFileURL)
          callback->Continue({CefString(panel.URL.path.UTF8String)});
        else callback->Cancel();
      }];
    } else {
      NSOpenPanel *panel = NSOpenPanel.openPanel;
      panel.canChooseDirectories = mode == FILE_DIALOG_OPEN_FOLDER;
      panel.canChooseFiles = !panel.canChooseDirectories;
      panel.allowsMultipleSelection = mode == FILE_DIALOG_OPEN_MULTIPLE;
      NSMutableArray<UTType *> *types = [NSMutableArray array];
      for (const auto& filter : filters) {
        NSString *value = Text(filter);
        UTType *type = [value hasPrefix:@"."] ? [UTType typeWithFilenameExtension:[value substringFromIndex:1]]
                                             : [UTType typeWithMIMEType:value];
        if ([value isEqualToString:@"image/*"]) type = UTTypeImage;
        if ([value isEqualToString:@"audio/*"]) type = UTTypeAudio;
        if ([value isEqualToString:@"video/*"]) type = UTTypeMovie;
        if (type) [types addObject:type];
      }
      if (types.count && panel.canChooseFiles) panel.allowedContentTypes = types;
      [panel beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
        if (response != NSModalResponseOK) { callback->Cancel(); return; }
        std::vector<CefString> paths;
        for (NSURL *url in panel.URLs) if (url.isFileURL) paths.emplace_back(url.path.UTF8String);
        if (paths.empty()) callback->Cancel();
        else callback->Continue(paths);
      }];
    }
    return true;
  }

  CefRefPtr<CefDownloadHandler> GetDownloadHandler() override { return this; }
  bool OnBeforeDownload(CefRefPtr<CefBrowser>, CefRefPtr<CefDownloadItem>,
                        const CefString& suggested, CefRefPtr<CefBeforeDownloadCallback> callback) override {
    // Use an explicit AppKit sheet even if CEF changes its default dialog.
    NSView *view = parent_;
    NSWindow *window = view.window;
    if (!window || window.attachedSheet || view.isHiddenOrHasHiddenAncestor) return false;
    NSURL *folder = [NSFileManager.defaultManager URLsForDirectory:NSDownloadsDirectory
                                                        inDomains:NSUserDomainMask].firstObject;
    NSString *name = Text(suggested).lastPathComponent;
    if (!folder || !name.length || [name isEqualToString:@"/"] ||
        [name isEqualToString:@"."] || [name isEqualToString:@".."]) return false;
    NSSavePanel *panel = NSSavePanel.savePanel;
    panel.directoryURL = folder;
    panel.nameFieldStringValue = name;
    panel.extensionHidden = NO;
    panel.canCreateDirectories = YES;
    [panel beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
      // Releasing an unexecuted callback cancels an Alloy download.
      if (response == NSModalResponseOK && panel.URL.isFileURL && view.window == window)
        callback->Continue(CefString(panel.URL.path.UTF8String), false);
    }];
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
                     const CefString& url, const CefString&, WindowOpenDisposition disposition,
                     bool gesture, const CefPopupFeatures&, CefWindowInfo&,
                     CefRefPtr<CefClient>&, CefBrowserSettings&,
                     CefRefPtr<CefDictionaryValue>&, bool*) override {
    return redirect(url, gesture, disposition);
  }
  bool OnOpenURLFromTab(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>,
                        const CefString& url, WindowOpenDisposition disposition, bool gesture) override {
    return redirect(url, gesture, disposition);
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
  bool redirect(const CefString& url, bool gesture, WindowOpenDisposition disposition) {
    NSString *target = Text(url);
    auto open = page_.openTab;
    bool background = disposition == CEF_WOD_NEW_BACKGROUND_TAB;
    if (gesture && open && target.length && !(page_.blockPopups && disposition == CEF_WOD_NEW_POPUP))
      dispatch_async(dispatch_get_main_queue(), ^{ open(target, background); });
    return true;
  }
  int findID_ = -1;
  int findCount_ = 0;
  int findActive_ = 0;
  __weak OrbitPage *page_;
  __weak NSView *parent_;
  __weak NSWindow *dialog_;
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
  CefBrowserSettings settings;
  if (self.textSize >= 8 && self.textSize <= 32) settings.default_font_size = (int)self.textSize;
  if (self.minimumTextSize >= 6 && self.minimumTextSize <= 24)
    settings.minimum_font_size = (int)self.minimumTextSize;
  if (self.blockRemoteFonts) settings.remote_fonts = STATE_DISABLED;
  if (self.blockLocalStorage) settings.local_storage = STATE_DISABLED;
  if (self.blockWebGL) settings.webgl = STATE_DISABLED;
  settings.tab_to_links = self.tabToLinks ? STATE_ENABLED : STATE_DISABLED;
  _browser = CefBrowserHost::CreateBrowserSync(info, new PageClient(self, parent),
      CefString(address.UTF8String), settings, nullptr, context);
  return _browser != nullptr;
}
- (void)navigate:(NSString *)address {
  if (_browser) _browser->GetMainFrame()->LoadURL(CefString(address.UTF8String));
}
- (void)printPage { if (_browser) _browser->GetHost()->Print(); }
- (void)find:(NSString *)query forward:(BOOL)forward again:(BOOL)again {
  if (_browser) _browser->GetHost()->Find(CefString(query.UTF8String), forward, false, again);
}
- (void)endFind { if (_browser) _browser->GetHost()->StopFinding(true); }
- (BOOL)muted { return _browser && _browser->GetHost()->IsAudioMuted(); }
- (void)setMuted:(BOOL)value { if (_browser) _browser->GetHost()->SetAudioMuted(value); }
- (NSInteger)zoomPercent {
  return _browser ? lround(100 * pow(1.2, _browser->GetHost()->GetZoomLevel())) : 100;
}
- (void)setZoomPercent:(NSInteger)percent {
  if (_browser && percent >= 25 && percent <= 500)
    _browser->GetHost()->SetZoomLevel(log(percent / 100.0) / log(1.2));
}
- (BOOL)secure {
  if (!_browser) return NO;
  auto entry = _browser->GetHost()->GetVisibleNavigationEntry();
  if (!entry || !entry->IsValid() || ![Text(entry->GetURL()) isEqualToString:self.address]) return NO;
  auto ssl = entry->GetSSLStatus();
  // CEF reserves the low 16 bits of cert status for certificate errors.
  return ssl && ssl->IsSecureConnection() && (ssl->GetCertStatus() & 0xffff) == 0 &&
         ssl->GetContentStatus() == SSL_CONTENT_NORMAL_CONTENT;
}
- (BOOL)allows:(NSString *)key {
  if (!_browser) return NO;
  auto url = _browser->GetMainFrame()->GetURL();
  auto context = _browser->GetHost()->GetRequestContext();
  return context->GetContentSetting(url, url, ContentType(key)) != CEF_CONTENT_SETTING_VALUE_BLOCK;
}
- (void)setRule:(NSString *)key value:(NSInteger)value {
  if (!_browser) return;
  auto url = _browser->GetMainFrame()->GetURL();
  if (![Text(url) isEqualToString:self.address]) return;
  auto setting = value == 0 ? CEF_CONTENT_SETTING_VALUE_DEFAULT :
                 value > 0 ? CEF_CONTENT_SETTING_VALUE_ALLOW : CEF_CONTENT_SETTING_VALUE_BLOCK;
  _browser->GetHost()->GetRequestContext()->SetContentSetting(url, url, ContentType(key), setting);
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
