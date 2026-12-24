#import <XCTest/XCTest.h>
#include <stdio.h>

@interface SampleLegacyTests : XCTestCase
@end

@implementation SampleLegacyTests

+ (void)setUp {
  [super setUp];
  fprintf(stderr, "[SETUP_SPY] SampleLegacyTests\n");
}

- (void)testAlpha {
  XCTAssertTrue(YES);
}

- (void)testBetaSlow {
  XCTAssertTrue(YES);
}

- (void)testDISABLED_Gamma {
  XCTAssertTrue(YES);
}

@end

@interface DISABLED_SampleLegacyTests : XCTestCase
@end

@implementation DISABLED_SampleLegacyTests

+ (void)setUp {
  [super setUp];
  fprintf(stderr, "[SETUP_SPY] DISABLED_SampleLegacyTests\n");
}

- (void)testLegacyDisabled {
  XCTAssertTrue(YES);
}

@end
