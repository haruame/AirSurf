#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@class BrowserPhoneLinkServer;

@protocol BrowserPhoneLinkServerDelegate <NSObject>
/// The address to show as a QR code is known (or nil: no network to listen on).
- (void)phoneLinkServer:(BrowserPhoneLinkServer *)server didBecomeReachableAtURL:(nullable NSURL *)URL;
/// A phone opened the page.
- (void)phoneLinkServerDidConnectPhone:(BrowserPhoneLinkServer *)server;
/// The phone sent text and chose the action at `actionIndex` (an index into `state[@"actions"]`).
- (void)phoneLinkServer:(BrowserPhoneLinkServer *)server didReceiveText:(NSString *)text actionIndex:(NSUInteger)actionIndex;
@end

/// A tiny web server on the local network that lets a phone type for the TV.
///
/// It runs only while a screen showing its QR code is open. Each start picks a fresh random
/// secret that is part of the URL, so only a phone that scanned the code can use it. Delegate
/// calls arrive on the main queue.
@interface BrowserPhoneLinkServer : NSObject

@property (nonatomic, weak, nullable) id<BrowserPhoneLinkServerDelegate> delegate;
/// What the phone page shows: title, message, placeholder, value, inputType, secure, multiline,
/// and actions (an array of titles). Read when the phone opens the page.
@property (atomic, copy) NSDictionary *state;
@property (nonatomic, readonly, nullable) NSURL *URL;

- (void)start;
- (void)stop;

@end

NS_ASSUME_NONNULL_END
