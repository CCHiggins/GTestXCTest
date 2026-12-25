#ifndef GTEST_XCTEST_GX_CONFIGURATION_H_
#define GTEST_XCTEST_GX_CONFIGURATION_H_

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Default visibility across internal SPM targets so Xcode's per-target
// prelinking (ld -r) links GTestXCTest and GTestXCTestTests cleanly.
#define GX_CORE_INTERNAL

typedef NS_ENUM(NSInteger, GXReportFormat) {
  GXReportFormatNone = 0,
  GXReportFormatXML = 1,
  GXReportFormatJSON = 2,
};

/// Protocol describing the filter, disabled-test, and sharding policy evaluated
/// by GXSuiteTreeCache. Production uses GXBridgeFilterPolicy (backed by
/// GTestBridge); unit tests can supply an isolated policy without touching
/// global GoogleTest flags or process environment variables.
@protocol GXFilterPolicy <NSObject>

@property(nonatomic, readonly) BOOL isDefaultFilter;
@property(nonatomic, readonly) BOOL alsoRunDisabledTests;
@property(nonatomic, readonly) BOOL verboseLoggingEnabled;
@property(nonatomic, readonly, copy) NSString *filterDescription;

/// Evaluates whether the given canonical (suiteName, testName) matches the
/// active GoogleTest filter.
- (BOOL)matchesTestWithSuiteName:(NSString *)suiteName testName:(NSString *)testName;

/// Queries whether sharding is enabled. If YES, writes outTotalShards (> 1)
/// and outShardIndex (0 <= index < total).
- (BOOL)shouldShardWithTotalShards:(int32_t *)outTotalShards
                        shardIndex:(int32_t *)outShardIndex;

/// Evaluates whether testId belongs to the given shard.
- (BOOL)shouldRunOnShardWithTotalShards:(int32_t)totalShards
                             shardIndex:(int32_t)shardIndex
                                 testID:(int32_t)testID;

/// Called when a sharded root evaluation completes (e.g. to write
/// GTEST_SHARD_STATUS_FILE once per process).
- (void)notifyShardProtocolAcknowledged;

@end

/// Protocol describing report output configuration evaluated lazily by
/// GXTestObservationReporter.
@protocol GXReportPolicy <NSObject>

@property(nonatomic, readonly) GXReportFormat reportFormat;
@property(nonatomic, readonly, copy, nullable) NSString *reportOutputPath;
@property(nonatomic, readonly) BOOL reportOutputIsDirectory;
@property(nonatomic, readonly, copy, nullable) NSString *rawReportFormatString;
@property(nonatomic, readonly) BOOL verboseLoggingEnabled;

- (BOOL)shouldShardWithTotalShards:(int32_t *)outTotalShards
                        shardIndex:(int32_t *)outShardIndex;

@end

/// Production GXFilterPolicy and GXReportPolicy backed directly by GTestBridge
/// (upstream GoogleTest).
GX_CORE_INTERNAL
@interface GXBridgeFilterPolicy : NSObject <GXFilterPolicy, GXReportPolicy>

+ (instancetype)sharedPolicy;

/// Initializes GTestBridge from NSProcessInfo.processInfo.arguments once.
- (void)ensureBridgeInitialized;

@end

NS_ASSUME_NONNULL_END

#endif  // GTEST_XCTEST_GX_CONFIGURATION_H_
