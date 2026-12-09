#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// What a text entry screen asks for.
@interface BrowserTextEntryConfiguration : NSObject

@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy, nullable) NSString *message;
@property (nonatomic, copy, nullable) NSString *placeholder;
@property (nonatomic, copy, nullable) NSString *text;
@property (nonatomic) UIKeyboardType keyboardType;
@property (nonatomic) UIReturnKeyType returnKeyType;
@property (nonatomic, getter=isSecure) BOOL secure;
@property (nonatomic, getter=isMultiline) BOOL multiline;
/// HTML input type for the phone page: text, url, search, email, tel, number.
@property (nonatomic, copy) NSString *phoneInputType;
/// Button titles; the first is the preferred action. Cancel is added automatically.
@property (nonatomic, copy) NSArray<NSString *> *actionTitles;
/// Return on the keyboard (TV or phone) performs the first action. Only for the address bar
/// and search fields: on a login form it would submit before the password is in.
@property (nonatomic) BOOL returnPerformsPreferredAction;

@end

/// Full-screen text entry with a QR code beside it: scan it and type on the phone instead of
/// with the Siri Remote. Used for the address bar and for text fields on pages.
@interface BrowserTextEntryViewController : UIViewController

/// `completion` runs after the screen is dismissed with an action, never on Cancel.
- (instancetype)initWithConfiguration:(BrowserTextEntryConfiguration *)configuration
                           completion:(void (^)(NSString *text, NSUInteger actionIndex))completion NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithNibName:(nullable NSString *)nibNameOrNil bundle:(nullable NSBundle *)nibBundleOrNil NS_UNAVAILABLE;
- (instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;
- (instancetype)init NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
