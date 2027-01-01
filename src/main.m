#import <UIKit/UIKit.h>
#include <notify.h>

// SpringBoard normally intercepts icon taps. Direct launches use the same request.
int main(void) {
    @autoreleasepool {
        return notify_post("com.local.airbanner7.toggle") == NOTIFY_STATUS_OK ? 0 : 1;
    }
}
