#ifndef GTEST_XCTEST_GX_TEST_NAME_PARSER_H_
#define GTEST_XCTEST_GX_TEST_NAME_PARSER_H_

#import <Foundation/Foundation.h>
#import "GXConfiguration.h"

NS_ASSUME_NONNULL_BEGIN

GX_CORE_INTERNAL
@interface GXParsedTestName : NSObject

/// Canonical suite name. Preserves Swift module prefix (e.g. "MyModule.MathTests")
/// and uses flat class name for Objective-C classes (e.g. "LegacyMathTests").
@property(nonatomic, readonly, copy) NSString *suiteName;

/// Canonical test method name (e.g. "testAddition").
@property(nonatomic, readonly, copy) NSString *testName;

/// Whether this test is disabled according to GoogleTest + XCTest DISABLED_ rules.
@property(nonatomic, readonly) BOOL isDisabled;

- (instancetype)initWithSuiteName:(NSString *)suiteName
                         testName:(NSString *)testName NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@end

/// Extracts canonical (suiteName, testName) from an XCTest / XCTestCase instance
/// using Objective-C runtime introspection (no compile-time XCTest.framework link).
GX_CORE_INTERNAL
GXParsedTestName *GXParseTestName(id testObject);

/// Parses a formatted XCTest name string such as "-[MyModule.MyTests testFoo]"
/// or "MyTests.testFoo" into a GXParsedTestName.
GX_CORE_INTERNAL
GXParsedTestName *GXParseTestNameString(NSString *rawName, NSString * _Nullable fallbackSuiteName);

/// Returns YES if the test is considered disabled:
/// - suiteName starts with "DISABLED_", OR
/// - the unqualified class name after the last '.' in suiteName starts with "DISABLED_", OR
/// - testName starts with "DISABLED_", OR
/// - testName starts with "testDISABLED_".
GX_CORE_INTERNAL
BOOL GXIsTestDisabled(NSString *suiteName, NSString *testName);

NS_ASSUME_NONNULL_END

#endif  // GTEST_XCTEST_GX_TEST_NAME_PARSER_H_
