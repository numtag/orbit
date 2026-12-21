#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN
// CEF owns AppKit's main loop. All page calls and callbacks use the UI thread.
FOUNDATION_EXPORT int OrbitRun(NSString *root, NSString *keychainService, void (^ready)(void), void (^requestQuit)(void));
FOUNDATION_EXPORT void OrbitFinish(void);
FOUNDATION_EXPORT void OrbitSetDefaults(BOOL scripts, BOOL images, BOOL sound, BOOL cookies);
FOUNDATION_EXPORT void OrbitClearCache(void (^done)(void));
FOUNDATION_EXPORT void OrbitClearCookies(void (^done)(int));

@interface OrbitPage : NSObject
@property(nonatomic) BOOL ephemeral;
@property(nonatomic) BOOL blockPopups;
@property(nonatomic) BOOL muted;
@property(nonatomic) NSInteger textSize;
@property(nonatomic) NSInteger minimumTextSize;
@property(nonatomic) BOOL blockRemoteFonts;
@property(nonatomic) BOOL blockWebGL;
@property(nonatomic) BOOL blockLocalStorage;
@property(nonatomic) BOOL tabToLinks;
@property(nonatomic) NSInteger zoomPercent;
@property(nonatomic, copy, nullable) void (^transfer)(unsigned int, NSString *, NSString *, int, BOOL);
@property(nonatomic, copy, nullable) void (^changed)(void);
@property(nonatomic, copy, nullable) void (^closed)(void);
@property(nonatomic, copy, nullable) void (^closeCancelled)(void);
@property(nonatomic, copy, nullable) void (^openTab)(NSString *, BOOL);
@property(nonatomic, copy, nullable) void (^siteSettings)(void);
@property(nonatomic, copy, nullable) void (^progress)(double);
@property(nonatomic, copy, nullable) void (^linkPreview)(NSString *);
@property(nonatomic, copy, nullable) void (^matches)(int, int);
@property(nonatomic, readonly) NSString *address;
@property(nonatomic, readonly) NSString *title;
@property(nonatomic, readonly, nullable) NSString *failure;
@property(nonatomic, readonly) BOOL loading;
@property(nonatomic, readonly) BOOL canGoBack;
@property(nonatomic, readonly) BOOL canGoForward;
@property(nonatomic, readonly) BOOL secure;

- (BOOL)attach:(NSView *)parent address:(NSString *)address NS_SWIFT_NAME(attach(_:address:));
- (void)navigate:(NSString *)address;
- (void)back;
- (void)forward;
- (void)reload;
- (void)stop;
- (void)focus;
- (void)close;
- (void)discard;
- (void)printPage;
- (void)find:(NSString *)query forward:(BOOL)forward again:(BOOL)again;
- (void)endFind;
- (BOOL)allows:(NSString *)capability;
- (void)setRule:(NSString *)capability value:(NSInteger)value;
@end
NS_ASSUME_NONNULL_END
