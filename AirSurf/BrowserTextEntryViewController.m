#import "BrowserTextEntryViewController.h"

#import <CoreImage/CoreImage.h>

#import "BrowserPhoneLinkServer.h"
#import "BrowserTheme.h"

static CGFloat const kQRSide = 340.0;

@implementation BrowserTextEntryConfiguration

- (instancetype)init {
    self = [super init];
    if (self) {
        _title = @"";
        _keyboardType = UIKeyboardTypeDefault;
        _returnKeyType = UIReturnKeyDone;
        _phoneInputType = @"text";
        _actionTitles = @[@"Done"];
    }
    return self;
}

@end

@interface BrowserTextEntryViewController () <UITextFieldDelegate, BrowserPhoneLinkServerDelegate>

@property (nonatomic) BrowserTextEntryConfiguration *configuration;
@property (nonatomic, copy) void (^completion)(NSString *, NSUInteger);
@property (nonatomic) BrowserPhoneLinkServer *server;
@property (nonatomic) BOOL finished;

@property (nonatomic) UITextField *textField;
@property (nonatomic) UIImageView *codeView;
@property (nonatomic) UIView *codePlate;
@property (nonatomic) UILabel *phoneStatusLabel;

@end

@implementation BrowserTextEntryViewController

- (instancetype)initWithConfiguration:(BrowserTextEntryConfiguration *)configuration completion:(void (^)(NSString *, NSUInteger))completion {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _configuration = configuration;
        _completion = [completion copy];
        _server = [BrowserPhoneLinkServer new];
        _server.delegate = self;
        self.modalPresentationStyle = UIModalPresentationOverFullScreen;
        self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    }
    return self;
}

#pragma mark View

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;

    UIVisualEffectView *backdrop = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleDark]];
    backdrop.frame = self.view.bounds;
    backdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:backdrop];
    UIView *scrim = [[UIView alloc] initWithFrame:self.view.bounds];
    scrim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    scrim.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.35];
    [self.view addSubview:scrim];

    UIView *entryColumn = [self makeEntryColumn];
    UIView *phoneCard = [self makePhoneCard];
    UIStackView *columns = [[UIStackView alloc] initWithArrangedSubviews:@[entryColumn, phoneCard]];
    columns.axis = UILayoutConstraintAxisHorizontal;
    columns.alignment = UIStackViewAlignmentCenter;
    columns.spacing = 120.0;
    columns.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:columns];
    [NSLayoutConstraint activateConstraints:@[
        [columns.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [columns.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [entryColumn.widthAnchor constraintEqualToConstant:860.0],
        [phoneCard.widthAnchor constraintEqualToConstant:560.0],
    ]];
}

- (UIView *)makeEntryColumn {
    BrowserTextEntryConfiguration *configuration = self.configuration;

    UILabel *titleLabel = [UILabel new];
    titleLabel.font = [BrowserTheme fontForTextStyle:UIFontTextStyleTitle2 emphasized:YES];
    titleLabel.textColor = [BrowserTheme primaryTextColor];
    titleLabel.numberOfLines = 2;
    titleLabel.text = configuration.title;

    UILabel *messageLabel = [UILabel new];
    messageLabel.font = [BrowserTheme fontForTextStyle:UIFontTextStyleCallout emphasized:NO];
    messageLabel.textColor = [BrowserTheme secondaryTextColor];
    messageLabel.numberOfLines = 0;
    messageLabel.text = configuration.message;
    messageLabel.hidden = configuration.message.length == 0;

    UITextField *textField = [UITextField new];
    textField.borderStyle = UITextBorderStyleRoundedRect;
    textField.font = [BrowserTheme fontForTextStyle:UIFontTextStyleBody emphasized:NO];
    textField.keyboardType = configuration.keyboardType;
    textField.returnKeyType = configuration.returnKeyType;
    textField.secureTextEntry = configuration.secure;
    textField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    textField.autocorrectionType = UITextAutocorrectionTypeNo;
    textField.placeholder = configuration.placeholder.length > 0 ? configuration.placeholder : configuration.title;
    textField.text = configuration.text;
    textField.clearButtonMode = UITextFieldViewModeAlways;
    textField.delegate = self;
    [textField.heightAnchor constraintEqualToConstant:76.0].active = YES;
    self.textField = textField;

    NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
    [configuration.actionTitles enumerateObjectsUsingBlock:^(NSString *title, NSUInteger index, __unused BOOL *stop) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        [button setTitle:title forState:UIControlStateNormal];
        button.tag = (NSInteger)index;
        [button addTarget:self action:@selector(actionButtonTriggered:) forControlEvents:UIControlEventPrimaryActionTriggered];
        [buttons addObject:button];
    }];
    UIButton *cancelButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [cancelButton setTitle:@"Cancel" forState:UIControlStateNormal];
    [cancelButton addTarget:self action:@selector(cancel) forControlEvents:UIControlEventPrimaryActionTriggered];
    [buttons addObject:cancelButton];
    UIStackView *buttonRow = [[UIStackView alloc] initWithArrangedSubviews:buttons];
    buttonRow.axis = UILayoutConstraintAxisHorizontal;
    buttonRow.spacing = 40.0;
    UIStackView *buttonHolder = [[UIStackView alloc] initWithArrangedSubviews:@[buttonRow]];
    buttonHolder.axis = UILayoutConstraintAxisVertical;
    buttonHolder.alignment = UIStackViewAlignmentLeading;

    UIStackView *column = [[UIStackView alloc] initWithArrangedSubviews:@[titleLabel, messageLabel, textField, buttonHolder]];
    column.axis = UILayoutConstraintAxisVertical;
    column.spacing = 24.0;
    [column setCustomSpacing:44.0 afterView:messageLabel];
    [column setCustomSpacing:48.0 afterView:textField];
    return column;
}

- (UIView *)makePhoneCard {
    UIView *card = [UIView new];
    card.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    card.layer.cornerRadius = 40.0;
    card.layer.cornerCurve = kCACornerCurveContinuous;

    UIView *plate = [UIView new];
    plate.backgroundColor = UIColor.whiteColor;
    plate.layer.cornerRadius = 24.0;
    plate.layer.cornerCurve = kCACornerCurveContinuous;
    plate.translatesAutoresizingMaskIntoConstraints = NO;
    self.codePlate = plate;

    UIImageView *codeView = [UIImageView new];
    codeView.contentMode = UIViewContentModeScaleAspectFit;
    codeView.layer.magnificationFilter = kCAFilterNearest;
    codeView.translatesAutoresizingMaskIntoConstraints = NO;
    codeView.isAccessibilityElement = YES;
    codeView.accessibilityLabel = @"QR code to type on your phone";
    [plate addSubview:codeView];
    self.codeView = codeView;

    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    spinner.color = UIColor.darkGrayColor;
    spinner.translatesAutoresizingMaskIntoConstraints = NO;
    spinner.hidesWhenStopped = YES;
    spinner.tag = 1;
    [spinner startAnimating];
    [plate addSubview:spinner];

    UILabel *headline = [UILabel new];
    headline.font = [BrowserTheme fontForTextStyle:UIFontTextStyleHeadline emphasized:YES];
    headline.textColor = [BrowserTheme primaryTextColor];
    headline.textAlignment = NSTextAlignmentCenter;
    headline.text = @"Type on Your Phone";

    UILabel *detail = [UILabel new];
    detail.font = [BrowserTheme fontForTextStyle:UIFontTextStyleCaption1 emphasized:NO];
    detail.textColor = [BrowserTheme secondaryTextColor];
    detail.textAlignment = NSTextAlignmentCenter;
    detail.numberOfLines = 0;
    detail.text = @"Point your iPhone camera at the code. Your phone needs to be on the same Wi‑Fi as this Apple TV.";

    UILabel *status = [UILabel new];
    status.font = [BrowserTheme fontForTextStyle:UIFontTextStyleCaption1 emphasized:YES];
    status.textColor = [BrowserTheme secondaryTextColor];
    status.textAlignment = NSTextAlignmentCenter;
    status.numberOfLines = 0;
    status.text = @" ";
    self.phoneStatusLabel = status;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[plate, headline, detail, status]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 16.0;
    [stack setCustomSpacing:36.0 afterView:plate];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:stack];

    CGFloat plateSide = kQRSide + 48.0;
    [NSLayoutConstraint activateConstraints:@[
        [plate.widthAnchor constraintEqualToConstant:plateSide],
        [plate.heightAnchor constraintEqualToConstant:plateSide],
        [codeView.centerXAnchor constraintEqualToAnchor:plate.centerXAnchor],
        [codeView.centerYAnchor constraintEqualToAnchor:plate.centerYAnchor],
        [codeView.widthAnchor constraintEqualToConstant:kQRSide],
        [codeView.heightAnchor constraintEqualToConstant:kQRSide],
        [spinner.centerXAnchor constraintEqualToAnchor:plate.centerXAnchor],
        [spinner.centerYAnchor constraintEqualToAnchor:plate.centerYAnchor],
        [stack.topAnchor constraintEqualToAnchor:card.topAnchor constant:56.0],
        [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-48.0],
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:48.0],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-48.0],
        [detail.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
        [status.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
    ]];
    return card;
}

- (NSArray<id<UIFocusEnvironment>> *)preferredFocusEnvironments {
    return self.textField != nil ? @[self.textField] : @[];
}

#pragma mark Lifecycle

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.finished) {
        return;
    }
    self.server.state = [self phoneState];
    [self.server start];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    // The system keyboard is presented over this screen; only a real dismissal stops the server.
    if (self.isBeingDismissed || self.finished) {
        [self.server stop];
    }
}

- (NSDictionary *)phoneState {
    BrowserTextEntryConfiguration *configuration = self.configuration;
    NSString *enterKeyHint = @"done";
    switch (configuration.returnKeyType) {
        case UIReturnKeyGo: enterKeyHint = @"go"; break;
        case UIReturnKeySearch: enterKeyHint = @"search"; break;
        default: break;
    }
    return @{
        @"title": configuration.title ?: @"",
        @"message": configuration.message ?: @"",
        @"placeholder": configuration.placeholder ?: @"",
        // A password already typed on the TV is never sent to the phone.
        @"value": configuration.secure ? @"" : (self.textField.text ?: configuration.text ?: @""),
        @"secure": @(configuration.secure),
        @"multiline": @(configuration.multiline),
        @"inputType": configuration.phoneInputType ?: @"text",
        @"enterKeyHint": enterKeyHint,
        @"enterSubmits": @(configuration.returnPerformsPreferredAction),
        @"actions": configuration.actionTitles ?: @[],
    };
}

#pragma mark Actions

- (void)actionButtonTriggered:(UIButton *)button {
    [self finishWithText:self.textField.text ?: @"" actionIndex:(NSUInteger)button.tag];
}

- (void)finishWithText:(NSString *)text actionIndex:(NSUInteger)actionIndex {
    if (self.finished) {
        return;
    }
    self.finished = YES;
    [self.server stop];
    void (^completion)(NSString *, NSUInteger) = self.completion;
    self.completion = nil;
    [self.textField resignFirstResponder];
    // Dismissing from the presenter also takes down the system keyboard if it is still up
    // (the phone answered while someone was typing on the TV).
    [self.presentingViewController dismissViewControllerAnimated:YES completion:^{
        if (completion != nil) {
            completion(text, actionIndex);
        }
    }];
}

- (void)cancel {
    if (self.finished) {
        return;
    }
    self.finished = YES;
    self.completion = nil;
    [self.server stop];
    [self.presentingViewController dismissViewControllerAnimated:YES completion:nil];
}

- (void)pressesEnded:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
    for (UIPress *press in presses) {
        if (press.type == UIPressTypeMenu) {
            [self cancel];
            return;
        }
    }
    [super pressesEnded:presses withEvent:event];
}

- (void)pressesBegan:(NSSet<UIPress *> *)presses withEvent:(UIPressesEvent *)event {
    for (UIPress *press in presses) {
        if (press.type == UIPressTypeMenu) {
            return;
        }
    }
    [super pressesBegan:presses withEvent:event];
}

#pragma mark UITextFieldDelegate

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    if (!self.configuration.returnPerformsPreferredAction) {
        return YES;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [self finishWithText:textField.text ?: @"" actionIndex:0];
    });
    return YES;
}

#pragma mark BrowserPhoneLinkServerDelegate

- (void)phoneLinkServer:(BrowserPhoneLinkServer *)server didBecomeReachableAtURL:(NSURL *)URL {
    UIActivityIndicatorView *spinner = (UIActivityIndicatorView *)[self.codePlate viewWithTag:1];
    [spinner stopAnimating];
    if (URL == nil) {
        self.codeView.image = nil;
        self.codePlate.alpha = 0.25;
        self.phoneStatusLabel.text = @"Connect this Apple TV to your home network to type on your phone.";
        return;
    }
    self.codePlate.alpha = 1.0;
    self.codeView.image = [[self class] QRCodeImageForString:URL.absoluteString side:kQRSide scale:self.traitCollection.displayScale];
    self.phoneStatusLabel.text = @"Waiting for your phone…";
}

- (void)phoneLinkServerDidConnectPhone:(BrowserPhoneLinkServer *)server {
    self.phoneStatusLabel.text = @"Phone connected. Type there and press Send.";
    self.phoneStatusLabel.textColor = [BrowserTheme accentColor];
}

- (void)phoneLinkServer:(BrowserPhoneLinkServer *)server didReceiveText:(NSString *)text actionIndex:(NSUInteger)actionIndex {
    self.textField.text = text;
    [self finishWithText:text actionIndex:actionIndex];
}

#pragma mark QR code

+ (nullable UIImage *)QRCodeImageForString:(NSString *)string side:(CGFloat)side scale:(CGFloat)scale {
    CIFilter *filter = [CIFilter filterWithName:@"CIQRCodeGenerator"];
    [filter setValue:[string dataUsingEncoding:NSUTF8StringEncoding] forKey:@"inputMessage"];
    [filter setValue:@"M" forKey:@"inputCorrectionLevel"];
    CIImage *code = filter.outputImage;
    if (code == nil || CGRectIsEmpty(code.extent)) {
        return nil;
    }
    // Whole-pixel modules keep the code sharp.
    CGFloat factor = MAX(1.0, floor(side * MAX(scale, 1.0) / CGRectGetWidth(code.extent)));
    CIImage *scaled = [code imageByApplyingTransform:CGAffineTransformMakeScale(factor, factor)];
    CGImageRef image = [[CIContext contextWithOptions:nil] createCGImage:scaled fromRect:scaled.extent];
    if (image == NULL) {
        return nil;
    }
    UIImage *result = [UIImage imageWithCGImage:image scale:MAX(scale, 1.0) orientation:UIImageOrientationUp];
    CGImageRelease(image);
    return result;
}

@end
