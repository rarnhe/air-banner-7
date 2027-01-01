#import <Foundation/Foundation.h>
#include <dispatch/dispatch.h>
#include <notify.h>

static NSString *const statePath = @"/var/mobile/Library/AirBanner7/state";

int main(void) {
    int token = NOTIFY_TOKEN_INVALID;
    uint32_t status = notify_register_dispatch("com.local.airbanner7.toggle", &token,
        dispatch_get_main_queue(), ^(int unused) {
        @autoreleasepool {
            NSString *old = [NSString stringWithContentsOfFile:statePath
                encoding:NSUTF8StringEncoding error:NULL];
            NSString *next = old.integerValue == 0 ? @"1" : @"0";
            NSError *error = nil;
            if ([next writeToFile:statePath atomically:YES encoding:NSUTF8StringEncoding error:&error]) {
                notify_post("com.local.airbanner7.state");
            } else {
                NSLog(@"AirBanner7 state write failed: %@", error);
            }
        }
    });
    if (status != NOTIFY_STATUS_OK) return 1;
    dispatch_main();
}
