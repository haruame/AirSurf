#import "BrowserPhoneLinkServer.h"

#import <Network/Network.h>
#import <Security/Security.h>
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>

static NSUInteger const kMaximumRequestLength = 64 * 1024;

@interface BrowserPhoneLinkServer ()

@property (nonatomic) dispatch_queue_t queue;
@property (nonatomic, nullable) nw_listener_t listener;
@property (nonatomic) NSMutableArray<nw_connection_t> *connections;
/// Only touched on `queue`.
@property (nonatomic, copy, nullable) NSString *token;
@property (nonatomic, copy, nullable) NSString *pageTemplate;
@property (nonatomic, readwrite, nullable) NSURL *URL;

@end

@implementation BrowserPhoneLinkServer

- (instancetype)init {
    self = [super init];
    if (self) {
        _queue = dispatch_queue_create("AirSurf.PhoneLink", DISPATCH_QUEUE_SERIAL);
        _connections = [NSMutableArray array];
        _state = @{};
        NSString *path = [[NSBundle mainBundle] pathForResource:@"PhoneLink" ofType:@"html"];
        _pageTemplate = path != nil ? [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil] : nil;
    }
    return self;
}

- (void)dealloc {
    if (_listener != nil) {
        nw_listener_cancel(_listener);
    }
}

#pragma mark Lifecycle

- (void)start {
    if (self.listener != nil) {
        return;
    }
    NSString *address = [[self class] localIPv4Address];
    if (address == nil || self.pageTemplate == nil) {
        NSLog(@"[PhoneLink] Not starting: %@", address == nil ? @"no network address" : @"page missing");
        [self notifyReachableURL:nil];
        return;
    }
    NSString *token = [[self class] randomToken];
    nw_parameters_t parameters = nw_parameters_create_secure_tcp(NW_PARAMETERS_DISABLE_PROTOCOL, NW_PARAMETERS_DEFAULT_CONFIGURATION);
    nw_listener_t listener = nw_listener_create(parameters);
    if (listener == nil) {
        [self notifyReachableURL:nil];
        return;
    }
    self.listener = listener;
    dispatch_async(self.queue, ^{
        self.token = token;
    });
    nw_listener_set_queue(listener, self.queue);

    __weak typeof(self) weakSelf = self;
    nw_listener_set_state_changed_handler(listener, ^(nw_listener_state_t state, nw_error_t error) {
        typeof(self) strongSelf = weakSelf;
        if (strongSelf == nil || strongSelf.listener != listener) {
            return;
        }
        if (state == nw_listener_state_ready) {
            NSString *URLString = [NSString stringWithFormat:@"http://%@:%u/%@", address, nw_listener_get_port(listener), token];
            NSLog(@"[PhoneLink] Listening at %@", URLString);
            [strongSelf notifyReachableURL:[NSURL URLWithString:URLString]];
        } else if (state == nw_listener_state_failed) {
            NSLog(@"[PhoneLink] Listener failed: %@", error);
            [strongSelf notifyReachableURL:nil];
        }
    });
    nw_listener_set_new_connection_handler(listener, ^(nw_connection_t connection) {
        [weakSelf acceptConnection:connection];
    });
    nw_listener_start(listener);
}

- (void)stop {
    nw_listener_t listener = self.listener;
    self.listener = nil;
    self.URL = nil;
    if (listener != nil) {
        nw_listener_cancel(listener);
    }
    dispatch_async(self.queue, ^{
        self.token = nil;
        for (nw_connection_t connection in self.connections) {
            nw_connection_cancel(connection);
        }
        [self.connections removeAllObjects];
    });
}

- (void)notifyReachableURL:(nullable NSURL *)URL {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.URL = URL;
        [self.delegate phoneLinkServer:self didBecomeReachableAtURL:URL];
    });
}

#pragma mark Connections (on `queue`)

- (void)acceptConnection:(nw_connection_t)connection {
    if (self.token == nil || self.connections.count > 16) {
        nw_connection_cancel(connection);
        return;
    }
    [self.connections addObject:connection];
    nw_connection_set_queue(connection, self.queue);
    __weak typeof(self) weakSelf = self;
    nw_connection_set_state_changed_handler(connection, ^(nw_connection_state_t state, __unused nw_error_t error) {
        if (state == nw_connection_state_cancelled || state == nw_connection_state_failed) {
            [weakSelf.connections removeObject:connection];
        }
    });
    nw_connection_start(connection);
    [self receiveOnConnection:connection buffer:[NSMutableData data]];
}

- (void)receiveOnConnection:(nw_connection_t)connection buffer:(NSMutableData *)buffer {
    __weak typeof(self) weakSelf = self;
    nw_connection_receive(connection, 1, (uint32_t)kMaximumRequestLength, ^(dispatch_data_t content, __unused nw_content_context_t context, bool isComplete, nw_error_t error) {
        typeof(self) strongSelf = weakSelf;
        if (strongSelf == nil) {
            nw_connection_cancel(connection);
            return;
        }
        if (content != nil) {
            dispatch_data_apply(content, ^bool(__unused dispatch_data_t region, __unused size_t offset, const void *bytes, size_t size) {
                [buffer appendBytes:bytes length:size];
                return true;
            });
        }
        if (error != nil || buffer.length > kMaximumRequestLength) {
            nw_connection_cancel(connection);
            return;
        }
        if ([strongSelf handleRequestIfComplete:buffer connection:connection]) {
            return;
        }
        if (isComplete) {
            nw_connection_cancel(connection);
            return;
        }
        [strongSelf receiveOnConnection:connection buffer:buffer];
    });
}

/// Returns NO while more of the request is still to come.
- (BOOL)handleRequestIfComplete:(NSData *)buffer connection:(nw_connection_t)connection {
    NSData *separator = [@"\r\n\r\n" dataUsingEncoding:NSASCIIStringEncoding];
    NSRange headerEnd = [buffer rangeOfData:separator options:0 range:NSMakeRange(0, buffer.length)];
    if (headerEnd.location == NSNotFound) {
        return NO;
    }
    NSString *head = [[NSString alloc] initWithData:[buffer subdataWithRange:NSMakeRange(0, headerEnd.location)] encoding:NSUTF8StringEncoding];
    NSArray<NSString *> *lines = [head componentsSeparatedByString:@"\r\n"];
    NSArray<NSString *> *requestLine = [lines.firstObject componentsSeparatedByString:@" "];
    if (requestLine.count < 2) {
        [self respond:connection status:400 type:@"text/plain" body:[@"Bad request" dataUsingEncoding:NSUTF8StringEncoding]];
        return YES;
    }
    NSUInteger contentLength = 0;
    for (NSString *line in lines) {
        if ([line.lowercaseString hasPrefix:@"content-length:"]) {
            contentLength = (NSUInteger)MAX(0, [[line substringFromIndex:15] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].integerValue);
        }
    }
    NSUInteger bodyStart = NSMaxRange(headerEnd);
    if (buffer.length < bodyStart + contentLength) {
        return NO;
    }
    NSData *body = [buffer subdataWithRange:NSMakeRange(bodyStart, contentLength)];
    [self routeMethod:requestLine[0] path:requestLine[1] body:body connection:connection];
    return YES;
}

- (void)routeMethod:(NSString *)method path:(NSString *)path body:(NSData *)body connection:(nw_connection_t)connection {
    NSString *token = self.token;
    NSString *base = token != nil ? [@"/" stringByAppendingString:token] : nil;
    if (base == nil) {
        [self respond:connection status:410 type:@"text/plain" body:[@"Gone" dataUsingEncoding:NSUTF8StringEncoding]];
        return;
    }
    if ([method isEqualToString:@"GET"] && ([path isEqualToString:base] || [path isEqualToString:[base stringByAppendingString:@"/"]])) {
        NSData *page = [[self renderPage] dataUsingEncoding:NSUTF8StringEncoding];
        [self respond:connection status:200 type:@"text/html; charset=utf-8" body:page];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.delegate phoneLinkServerDidConnectPhone:self];
        });
        return;
    }
    if ([method isEqualToString:@"POST"] && [path isEqualToString:[base stringByAppendingString:@"/send"]]) {
        NSDictionary *message = [NSJSONSerialization JSONObjectWithData:body options:0 error:nil];
        NSArray *actions = [self.state[@"actions"] isKindOfClass:[NSArray class]] ? self.state[@"actions"] : @[];
        NSString *text = [message isKindOfClass:[NSDictionary class]] && [message[@"text"] isKindOfClass:[NSString class]] ? message[@"text"] : nil;
        NSInteger actionIndex = [message isKindOfClass:[NSDictionary class]] && [message[@"action"] isKindOfClass:[NSNumber class]] ? [message[@"action"] integerValue] : -1;
        if (text == nil || actionIndex < 0 || actionIndex >= (NSInteger)actions.count) {
            [self respond:connection status:400 type:@"application/json" body:[@"{\"ok\":false}" dataUsingEncoding:NSUTF8StringEncoding]];
            return;
        }
        [self respond:connection status:200 type:@"application/json" body:[@"{\"ok\":true}" dataUsingEncoding:NSUTF8StringEncoding]];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.delegate phoneLinkServer:self didReceiveText:text actionIndex:(NSUInteger)actionIndex];
        });
        return;
    }
    [self respond:connection status:404 type:@"text/plain" body:[@"Not found" dataUsingEncoding:NSUTF8StringEncoding]];
}

- (NSString *)renderPage {
    NSData *JSON = [NSJSONSerialization dataWithJSONObject:self.state ?: @{} options:0 error:nil];
    NSString *state = JSON != nil ? [[NSString alloc] initWithData:JSON encoding:NSUTF8StringEncoding] : @"{}";
    // Keep page-supplied labels from closing the script element.
    state = [state stringByReplacingOccurrencesOfString:@"<" withString:@"\\u003c"];
    return [self.pageTemplate stringByReplacingOccurrencesOfString:@"/*STATE*/null" withString:state];
}

- (void)respond:(nw_connection_t)connection status:(NSInteger)status type:(NSString *)type body:(NSData *)body {
    NSDictionary<NSNumber *, NSString *> *reasons = @{ @200: @"OK", @400: @"Bad Request", @404: @"Not Found", @410: @"Gone" };
    NSString *head = [NSString stringWithFormat:
                      @"HTTP/1.1 %ld %@\r\nContent-Type: %@\r\nContent-Length: %lu\r\nCache-Control: no-store\r\n"
                      @"Referrer-Policy: no-referrer\r\nX-Content-Type-Options: nosniff\r\nConnection: close\r\n\r\n",
                      (long)status, reasons[@(status)] ?: @"Error", type, (unsigned long)body.length];
    NSMutableData *response = [[head dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
    [response appendData:body];
    NSData *bytes = [response copy];
    dispatch_data_t data = dispatch_data_create(bytes.bytes, bytes.length, self.queue, ^{
        (void)bytes;
    });
    nw_connection_send(connection, data, NW_CONNECTION_FINAL_MESSAGE_CONTEXT, true, ^(__unused nw_error_t error) {
        nw_connection_cancel(connection);
    });
}

#pragma mark Helpers

+ (NSString *)randomToken {
    uint8_t bytes[16];
    if (SecRandomCopyBytes(kSecRandomDefault, sizeof(bytes), bytes) != errSecSuccess) {
        arc4random_buf(bytes, sizeof(bytes));
    }
    NSString *token = [[NSData dataWithBytes:bytes length:sizeof(bytes)] base64EncodedStringWithOptions:0];
    token = [token stringByReplacingOccurrencesOfString:@"+" withString:@"-"];
    token = [token stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
    return [token stringByReplacingOccurrencesOfString:@"=" withString:@""];
}

/// The Apple TV's address on the home network: the first IPv4 address on a running Ethernet
/// or Wi-Fi interface, skipping loopback and self-assigned (169.254) addresses.
+ (nullable NSString *)localIPv4Address {
    struct ifaddrs *interfaces = NULL;
    if (getifaddrs(&interfaces) != 0) {
        return nil;
    }
    NSString *found = nil;
    for (struct ifaddrs *entry = interfaces; entry != NULL && found == nil; entry = entry->ifa_next) {
        if (entry->ifa_addr == NULL || entry->ifa_addr->sa_family != AF_INET) {
            continue;
        }
        if ((entry->ifa_flags & IFF_UP) == 0 || (entry->ifa_flags & IFF_RUNNING) == 0 || (entry->ifa_flags & IFF_LOOPBACK) != 0) {
            continue;
        }
        if (strncmp(entry->ifa_name, "en", 2) != 0) {
            continue;
        }
        char buffer[INET_ADDRSTRLEN] = {0};
        const struct sockaddr_in *address = (const struct sockaddr_in *)entry->ifa_addr;
        if (inet_ntop(AF_INET, &address->sin_addr, buffer, sizeof(buffer)) == NULL) {
            continue;
        }
        NSString *candidate = [NSString stringWithUTF8String:buffer];
        if (![candidate hasPrefix:@"169.254."]) {
            found = candidate;
        }
    }
    freeifaddrs(interfaces);
    return found;
}

@end
