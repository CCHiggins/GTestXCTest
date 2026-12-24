#import "GTestXCTest.h"
#import "GXSuiteSwizzler.h"

__attribute__((visibility("hidden")))
@interface GXAutoLoad : NSObject
@end

@implementation GXAutoLoad

+ (void)load {
  GXInstallXCTestSuiteFilter();
}

@end
