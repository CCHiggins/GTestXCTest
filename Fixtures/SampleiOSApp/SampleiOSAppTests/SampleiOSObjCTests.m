#import <XCTest/XCTest.h>
#include <stdio.h>

@interface SimulatorObjCTests : XCTestCase
@end

@implementation SimulatorObjCTests

+ (void)setUp {
  [super setUp];
  fprintf(stderr, "[IOS_SETUP_SPY] SimulatorObjCTests\n");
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
