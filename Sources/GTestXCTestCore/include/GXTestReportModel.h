#ifndef GTEST_XCTEST_GX_TEST_REPORT_MODEL_H_
#define GTEST_XCTEST_GX_TEST_REPORT_MODEL_H_

#import <Foundation/Foundation.h>
#import "GXConfiguration.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, GXTestCaseStatus) {
  GXTestCaseStatusRun = 0,
  GXTestCaseStatusNotRun = 1,
};

typedef NS_ENUM(NSInteger, GXTestCaseResult) {
  GXTestCaseResultCompleted = 0,
  GXTestCaseResultSkipped = 1,
  GXTestCaseResultSuppressed = 2,
};

/// Formats an NSDate as an RFC3339 / ISO-8601 UTC timestamp ("YYYY-MM-DDThh:mm:ssZ").
GX_CORE_INTERNAL
NSString *GXFormatRFC3339UTCDate(NSDate *date);

/// Formats a duration in seconds for xUnit XML (e.g. "0", "0.042", "1.250").
GX_CORE_INTERNAL
NSString *GXFormatXMLDuration(NSTimeInterval seconds);

/// Formats a duration in seconds for GoogleTest JSON (e.g. "0s", "0.042s", "1.250s").
GX_CORE_INTERNAL
NSString *GXFormatJSONDuration(NSTimeInterval seconds);

/// Maps a raw XCTIssueType integer value (from XCTest/XCTIssue.h) to a descriptive string.
GX_CORE_INTERNAL
NSString *GXStringForXCTIssueType(NSInteger issueType);

/// Immutable record of a single recorded failure issue.
GX_CORE_INTERNAL
@interface GXTestIssueRecord : NSObject

@property(nonatomic, readonly, copy) NSString *summary;
@property(nonatomic, readonly, copy) NSString *detail;
@property(nonatomic, readonly, copy) NSString *type;
@property(nonatomic, readonly, copy, nullable) NSString *filePath;
@property(nonatomic, readonly) NSUInteger lineNumber;

/// Formats filePath and lineNumber in compiler-independent GoogleTest format
/// ("/path/to/file.swift:42", "/path/to/file.swift", or "unknown file").
@property(nonatomic, readonly, copy) NSString *formattedLocation;

- (instancetype)initWithSummary:(NSString *)summary
                         detail:(nullable NSString *)detail
                           type:(NSString *)type
                       filePath:(nullable NSString *)filePath
                     lineNumber:(NSUInteger)lineNumber NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@end

/// Immutable record of a single reportable test case (executed, skipped, or suppressed).
GX_CORE_INTERNAL
@interface GXTestCaseRecord : NSObject

@property(nonatomic, readonly, copy) NSString *suiteName;
@property(nonatomic, readonly, copy) NSString *testName;
@property(nonatomic, readonly) GXTestCaseStatus status;
@property(nonatomic, readonly) GXTestCaseResult result;
@property(nonatomic, readonly) BOOL isDisabled;
@property(nonatomic, readonly) NSTimeInterval duration;
@property(nonatomic, readonly, strong) NSDate *startDate;
@property(nonatomic, readonly, copy) NSArray<GXTestIssueRecord *> *failures;
@property(nonatomic, readonly, copy, nullable) NSString *skipMessage;

@property(nonatomic, readonly) BOOL failed;
@property(nonatomic, readonly) BOOL skipped;

- (instancetype)initWithSuiteName:(NSString *)suiteName
                         testName:(NSString *)testName
                           status:(GXTestCaseStatus)status
                           result:(GXTestCaseResult)result
                       isDisabled:(BOOL)isDisabled
                         duration:(NSTimeInterval)duration
                        startDate:(NSDate *)startDate
                         failures:(NSArray<GXTestIssueRecord *> *)failures
                      skipMessage:(nullable NSString *)skipMessage NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@end

/// Immutable record of a single test suite (typically one XCTestCase subclass).
GX_CORE_INTERNAL
@interface GXTestSuiteRecord : NSObject

@property(nonatomic, readonly, copy) NSString *name;
@property(nonatomic, readonly, copy) NSArray<GXTestCaseRecord *> *testCases;
@property(nonatomic, readonly, strong) NSDate *startDate;
@property(nonatomic, readonly) NSTimeInterval duration;

@property(nonatomic, readonly) NSUInteger totalTestCount;
@property(nonatomic, readonly) NSUInteger failureCount;
@property(nonatomic, readonly) NSUInteger disabledCount;
@property(nonatomic, readonly) NSUInteger skippedCount;
@property(nonatomic, readonly) NSUInteger errorCount;

- (instancetype)initWithName:(NSString *)name
                   testCases:(NSArray<GXTestCaseRecord *> *)testCases
                   startDate:(NSDate *)startDate
                    duration:(NSTimeInterval)duration NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@end

/// Immutable root report across all test suites in a run.
GX_CORE_INTERNAL
@interface GXTestReport : NSObject

@property(nonatomic, readonly, copy) NSString *name;
@property(nonatomic, readonly, copy) NSArray<GXTestSuiteRecord *> *testSuites;
@property(nonatomic, readonly, strong) NSDate *startDate;
@property(nonatomic, readonly) NSTimeInterval duration;

@property(nonatomic, readonly) NSUInteger totalTestCount;
@property(nonatomic, readonly) NSUInteger failureCount;
@property(nonatomic, readonly) NSUInteger disabledCount;
@property(nonatomic, readonly) NSUInteger skippedCount;
@property(nonatomic, readonly) NSUInteger errorCount;

- (instancetype)initWithName:(NSString *)name
                  testSuites:(NSArray<GXTestSuiteRecord *> *)testSuites
                   startDate:(NSDate *)startDate
                    duration:(NSTimeInterval)duration NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@end

/// Thread-safe accumulator that collects test lifecycle events and produces an
/// immutable GXTestReport snapshot.
GX_CORE_INTERNAL
@interface GXTestReportBuilder : NSObject

/// Marks the start of a test run. Safe to call multiple times; preserves the
/// earliest start timestamp until reset.
- (void)beginRunWithStartDate:(nullable NSDate *)startDate;

/// Records the start of a test case execution, keyed by pointer identity of key.
- (void)beginTestCaseForKey:(id)key
                  suiteName:(NSString *)suiteName
                   testName:(NSString *)testName
                 isDisabled:(BOOL)isDisabled
                  startDate:(nullable NSDate *)startDate;

/// Records a failure issue against an in-flight test case (creating a fallback
/// entry using suiteName/testName if beginTestCaseForKey: was not called).
- (void)recordIssue:(GXTestIssueRecord *)issue
     forTestCaseKey:(id)key
          suiteName:(NSString *)suiteName
           testName:(NSString *)testName
         isDisabled:(BOOL)isDisabled;

/// Finalizes an in-flight test case and appends it to its suite.
- (void)finishTestCaseForKey:(id)key
                   suiteName:(NSString *)suiteName
                    testName:(NSString *)testName
                  isDisabled:(BOOL)isDisabled
                    duration:(NSTimeInterval)duration
                     skipped:(BOOL)skipped
                 skipMessage:(nullable NSString *)skipMessage;

/// Records a suite-level issue (e.g. class +setUp / +tearDown failure).
- (void)recordSuiteIssue:(GXTestIssueRecord *)issue forSuiteName:(NSString *)suiteName;

/// Records suite wall-clock duration and start date when reported by XCTest.
- (void)recordSuiteDuration:(NSTimeInterval)duration
                  startDate:(nullable NSDate *)startDate
               forSuiteName:(NSString *)suiteName;

/// Adds a suppressed DISABLED_ test that matched the active filter and shard
/// (ignored if that exact (suiteName, testName) already executed).
- (void)addSuppressedDisabledTestWithSuiteName:(NSString *)suiteName
                                      testName:(NSString *)testName;

/// Produces an immutable GXTestReport snapshot from the accumulated state.
- (GXTestReport *)buildReportWithEndDate:(nullable NSDate *)endDate;

/// Clears all accumulated state for reuse across multiple test runs.
- (void)reset;

@end

NS_ASSUME_NONNULL_END

#endif  // GTEST_XCTEST_GX_TEST_REPORT_MODEL_H_
