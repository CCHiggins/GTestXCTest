#ifndef GTEST_XCTEST_GX_TEST_OBSERVATION_REPORTER_H_
#define GTEST_XCTEST_GX_TEST_OBSERVATION_REPORTER_H_

#import <Foundation/Foundation.h>
#import "GXConfiguration.h"
#import "GXTestNameParser.h"
#import "GXTestReportModel.h"

NS_ASSUME_NONNULL_BEGIN

typedef NSArray<GXParsedTestName *> * _Nonnull (^GXSuppressedTestsProvider)(id _Nullable rootSuite);
typedef void (^GXDidFinishRunHandler)(void);

/// Runtime-only XCTestObservation implementation (zero compile-time
/// XCTest.framework dependency) that captures test lifecycle events and writes
/// GoogleTest-compatible xUnit XML or JSON reports on test run completion.
GX_CORE_INTERNAL
@interface GXTestObservationReporter : NSObject

/// Path of the most recently published report file (nil if no report was written).
@property(nonatomic, readonly, copy, nullable) NSString *lastWrittenReportPath;

/// Most recently built immutable report snapshot (for testing & diagnostics).
@property(nonatomic, readonly, strong, nullable) GXTestReport *lastBuiltReport;

- (instancetype)initWithPolicy:(id<GXReportPolicy>)policy
            suppressedProvider:(nullable GXSuppressedTestsProvider)suppressedProvider
          didFinishRunHandler:(nullable GXDidFinishRunHandler)didFinishRunHandler
    NS_DESIGNATED_INITIALIZER;

- (instancetype)initWithPolicy:(id<GXReportPolicy>)policy
            suppressedProvider:(nullable GXSuppressedTestsProvider)suppressedProvider;

- (instancetype)init NS_UNAVAILABLE;

// XCTestObservation informal protocol callbacks (invoked dynamically by XCTestObservationCenter).
- (void)testBundleWillStart:(id)testBundle;
- (void)testBundleDidFinish:(id)testBundle;
- (void)testSuiteWillStart:(id)testSuite;
- (void)testSuite:(id)testSuite didRecordIssue:(id)issue;
- (void)testSuite:(id)testSuite didRecordExpectedFailure:(id)expectedFailure;
- (void)testSuiteDidFinish:(id)testSuite;
- (void)testCaseWillStart:(id)testCase;
- (void)testCase:(id)testCase didRecordIssue:(id)issue;
- (void)testCase:(id)testCase didRecordExpectedFailure:(id)expectedFailure;
- (void)testCaseDidFinish:(id)testCase;

@end

NS_ASSUME_NONNULL_END

#endif  // GTEST_XCTEST_GX_TEST_OBSERVATION_REPORTER_H_
