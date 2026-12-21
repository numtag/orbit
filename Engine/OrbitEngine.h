#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN
// CEF owns AppKit's main loop. All page calls and callbacks use the UI thread.
FOUNDATION_EXPORT int OrbitRun(NSString *root, void (^ready)(void), void (^requestQuit)(void));
FOUNDATION_EXPORT void OrbitFinish(void);

@interface OrbitPage : NSObject
@property(nonatomic) BOOL ephemeral;
@property(nonatomic, copy, nullable) void (^transfer)(unsigned int, NSString *, NSString *, int, BOOL);
@property(nonatomic, copy, nullable) void (^changed)(void);
@property(nonatomic, copy, nullable) void (^closed)(void);
@property(nonatomic, copy, nullable) void (^openTab)(NSString *);
@property(nonatomic, readonly) NSString *address;
@property(nonatomic, readonly) NSString *title;
@property(nonatomic, readonly, nullable) NSString *failure;
@property(nonatomic, readonly) BOOL loading;
@property(nonatomic, readonly) BOOL canGoBack;
@property(nonatomic, readonly) BOOL canGoForward;

- (BOOL)attach:(NSView *)parent address:(NSString *)address NS_SWIFT_NAME(attach(_:address:));
- (void)navigate:(NSString *)address;
- (void)back;
- (void)forward;
- (void)reload;
- (void)stop;
- (void)focus;
- (void)close;
- (void)discard;
@end
NS_ASSUME_NONNULL_END
