#ifndef GTEST_XCTEST_GX_SUITE_TREE_CACHE_H_
#define GTEST_XCTEST_GX_SUITE_TREE_CACHE_H_

#import <Foundation/Foundation.h>
#import "GXConfiguration.h"
#import "GXTestNameParser.h"

NS_ASSUME_NONNULL_BEGIN

typedef NSArray * _Nullable (^GXRawTestsProvider)(id suite);

/// Manages weak parent tracking, root suite traversal, and single-pass
/// filtering / DISABLED_ exclusion / deterministic sharding / empty-suite
/// pruning for XCTestSuite hierarchies.
///
/// All operations are thread-safe and re-entrancy safe (the cache always reads
/// unfiltered children via the supplied rawTestsProvider rather than invoking
/// -[XCTestSuite tests]).
GX_CORE_INTERNAL
@interface GXSuiteTreeCache : NSObject

/// Diagnostic counters (primarily for unit testing & verification).
@property(nonatomic, readonly) NSUInteger evaluationCount;
@property(nonatomic, readonly) NSUInteger cacheHitCount;
@property(nonatomic, readonly) NSUInteger cacheMissCount;
@property(nonatomic, readonly) NSUInteger invalidationCount;
@property(nonatomic, readonly) NSUInteger preAttachmentFilterCount;

/// Creates a cache engine with the given filter policy and suite class
/// (pass Nil to default to NSClassFromString(@"XCTestSuite")).
- (instancetype)initWithPolicy:(id<GXFilterPolicy>)policy
                    suiteClass:(nullable Class)suiteClass NS_DESIGNATED_INITIALIZER;

- (instancetype)init NS_UNAVAILABLE;

/// Records a weak parent -> child relationship when -[XCTestSuite addTest:] is
/// called, and invalidates cached results for both the newly attached child and
/// the parent's root suite.
- (void)recordParent:(id)parentSuite forChild:(id)childTest;

/// Walks weak parent links upward from suite to find its current root suite.
- (id)rootSuiteForSuite:(id)suite;

/// Returns the filtered (and, when eligible, globally sharded) child tests for
/// the given suite, computing and caching the entire root tree in a single pass.
- (NSArray *)filteredTestsForSuite:(id)suite
                  rawTestsProvider:(GXRawTestsProvider)rawTestsProvider;

/// Returns the suppressed DISABLED_ tests that matched the active filter and
/// shard for the cached root suite of `suite` (empty if none or uncached).
- (NSArray<GXParsedTestName *> *)reportableSuppressedTestsForSuite:(id)suite;

/// Returns all suppressed DISABLED_ tests across currently cached root suites
/// (deduplicated and sorted deterministically by suiteName, testName).
- (NSArray<GXParsedTestName *> *)allReportableSuppressedTests;

/// Clears recorded unattached all-disabled leaves (called on bundle finish so
/// completed bundles do not leak suppressed tests into subsequent runs).
- (void)clearPrunedUnattachedDisabledLeaves;

/// Clears all cached evaluation results (retaining recorded parent links).
- (void)invalidateAllCaches;

/// Resets diagnostic counters to zero.
- (void)resetStatistics;

@end

NS_ASSUME_NONNULL_END

#endif  // GTEST_XCTEST_GX_SUITE_TREE_CACHE_H_
