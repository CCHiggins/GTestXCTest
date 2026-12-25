#import "GXSuiteTreeCache.h"
#import "GXTestNameParser.h"

#import <objc/message.h>
#import <objc/runtime.h>
#include <stdio.h>

GX_CORE_INTERNAL
@interface GXLeafEntry : NSObject
@property(nonatomic, strong, readonly) id testObject;
@property(nonatomic, strong, readonly) GXParsedTestName *parsedName;
@property(nonatomic, readonly) NSUInteger discoveryIndex;
- (instancetype)initWithTestObject:(id)testObject
                        parsedName:(GXParsedTestName *)parsedName
                    discoveryIndex:(NSUInteger)discoveryIndex;
@end

@implementation GXLeafEntry
- (instancetype)initWithTestObject:(id)testObject
                        parsedName:(GXParsedTestName *)parsedName
                    discoveryIndex:(NSUInteger)discoveryIndex {
  self = [super init];
  if (self != nil) {
    _testObject = testObject;
    _parsedName = parsedName;
    _discoveryIndex = discoveryIndex;
  }
  return self;
}
@end

GX_CORE_INTERNAL
@interface GXRootEvaluationResult : NSObject
@property(nonatomic, strong, readonly) NSMapTable<id, NSArray *> *filteredChildrenBySuite;
@property(nonatomic, copy, readonly) NSArray<GXParsedTestName *> *reportableSuppressedTests;
- (instancetype)initWithFilteredChildrenBySuite:(NSMapTable<id, NSArray *> *)map
                      reportableSuppressedTests:(NSArray<GXParsedTestName *> *)suppressedTests;
@end

@implementation GXRootEvaluationResult
- (instancetype)initWithFilteredChildrenBySuite:(NSMapTable<id, NSArray *> *)map
                      reportableSuppressedTests:(NSArray<GXParsedTestName *> *)suppressedTests {
  self = [super init];
  if (self != nil) {
    _filteredChildrenBySuite = map;
    _reportableSuppressedTests = [suppressedTests copy] ?: @[];
  }
  return self;
}
@end

GX_CORE_INTERNAL
@interface GXPrunedDisabledEntry : NSObject
@property(nonatomic, strong, readonly) GXParsedTestName *parsedName;
@property(nonatomic, copy, readonly, nullable) NSString *bundleName;
- (instancetype)initWithParsedName:(GXParsedTestName *)parsedName
                        bundleName:(nullable NSString *)bundleName;
@end

@implementation GXPrunedDisabledEntry
- (instancetype)initWithParsedName:(GXParsedTestName *)parsedName
                        bundleName:(nullable NSString *)bundleName {
  self = [super init];
  if (self != nil) {
    _parsedName = parsedName;
    _bundleName = [bundleName copy];
  }
  return self;
}
@end

@interface GXSuiteTreeCache ()
@property(nonatomic, strong, readonly) id<GXFilterPolicy> policy;
@property(nonatomic, readonly, nullable) Class explicitSuiteClass;
@property(nonatomic, strong, readonly) NSRecursiveLock *lock;
@property(nonatomic, strong, readonly) NSMapTable<id, id> *parentByChild;
@property(nonatomic, strong, readonly) NSMapTable<id, GXRootEvaluationResult *> *cacheByRootSuite;
@property(nonatomic, strong, readonly) NSMutableArray<GXPrunedDisabledEntry *> *prunedUnattachedDisabledLeaves;
@property(nonatomic, strong, readonly) NSMutableSet<NSString *> *prunedUnattachedDisabledKeys;
@end

@implementation GXSuiteTreeCache {
  NSUInteger _evaluationCount;
  NSUInteger _cacheHitCount;
  NSUInteger _cacheMissCount;
  NSUInteger _invalidationCount;
  NSUInteger _preAttachmentFilterCount;
}

- (instancetype)initWithPolicy:(id<GXFilterPolicy>)policy
                    suiteClass:(nullable Class)suiteClass {
  self = [super init];
  if (self != nil) {
    _policy = policy;
    _explicitSuiteClass = suiteClass;
    _lock = [[NSRecursiveLock alloc] init];

    NSPointerFunctionsOptions weakPointerOpts =
        NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality;
    _parentByChild = [NSMapTable mapTableWithKeyOptions:weakPointerOpts
                                           valueOptions:weakPointerOpts];
    _cacheByRootSuite = [NSMapTable mapTableWithKeyOptions:weakPointerOpts
                                              valueOptions:NSPointerFunctionsStrongMemory];
    _prunedUnattachedDisabledLeaves = [NSMutableArray array];
    _prunedUnattachedDisabledKeys = [NSMutableSet set];
  }
  return self;
}

#pragma mark - Thread-Safe Counter Getters

- (NSUInteger)evaluationCount {
  [self.lock lock];
  @try {
    return _evaluationCount;
  } @finally {
    [self.lock unlock];
  }
}

- (NSUInteger)cacheHitCount {
  [self.lock lock];
  @try {
    return _cacheHitCount;
  } @finally {
    [self.lock unlock];
  }
}

- (NSUInteger)cacheMissCount {
  [self.lock lock];
  @try {
    return _cacheMissCount;
  } @finally {
    [self.lock unlock];
  }
}

- (NSUInteger)invalidationCount {
  [self.lock lock];
  @try {
    return _invalidationCount;
  } @finally {
    [self.lock unlock];
  }
}

- (NSUInteger)preAttachmentFilterCount {
  [self.lock lock];
  @try {
    return _preAttachmentFilterCount;
  } @finally {
    [self.lock unlock];
  }
}

#pragma mark - Helpers

- (nullable Class)resolvedSuiteClass {
  return self.explicitSuiteClass ?: NSClassFromString(@"XCTestSuite");
}

- (BOOL)isSuiteObject:(id)obj {
  if (obj == nil) {
    return NO;
  }
  Class suiteClass = [self resolvedSuiteClass];
  if (suiteClass != Nil) {
    return [obj isKindOfClass:suiteClass];
  }
  return NO;
}

- (nullable NSString *)nameForTestObject:(id)obj {
  if (obj == nil) {
    return nil;
  }
  SEL nameSel = NSSelectorFromString(@"name");
  if ([obj respondsToSelector:nameSel]) {
    id val = ((id (*)(id, SEL))objc_msgSend)(obj, nameSel);
    if ([val isKindOfClass:[NSString class]]) {
      return (NSString *)val;
    }
  }
  return nil;
}

- (id)rootSuiteForSuiteLocked:(id)suite {
  if (suite == nil) {
    return nil;
  }
  NSHashTable *visited =
      [NSHashTable hashTableWithOptions:NSPointerFunctionsOpaqueMemory |
                                        NSPointerFunctionsObjectPointerPersonality];
  id current = suite;
  while (current != nil) {
    [visited addObject:current];
    id parent = [self.parentByChild objectForKey:current];
    if (parent == nil || [visited containsObject:parent]) {
      break;
    }
    current = parent;
  }
  return current;
}

- (id)rootSuiteForSuite:(id)suite {
  [self.lock lock];
  @try {
    return [self rootSuiteForSuiteLocked:suite];
  } @finally {
    [self.lock unlock];
  }
}

- (void)recordParent:(id)parentSuite forChild:(id)childTest {
  if (parentSuite == nil || childTest == nil || parentSuite == childTest) {
    return;
  }
  [self.lock lock];
  @try {
    // If childTest was previously attached to a different parent, invalidate
    // the old parent's root cache before overwriting the parent link.
    id oldParent = [self.parentByChild objectForKey:childTest];
    if (oldParent != nil && oldParent != parentSuite) {
      id oldRoot = [self rootSuiteForSuiteLocked:oldParent];
      if (oldRoot != nil && [self.cacheByRootSuite objectForKey:oldRoot] != nil) {
        [self.cacheByRootSuite removeObjectForKey:oldRoot];
        _invalidationCount++;
      }
    }

    // Invalidate any stale cache attached directly to the child before attachment.
    if ([self.cacheByRootSuite objectForKey:childTest] != nil) {
      [self.cacheByRootSuite removeObjectForKey:childTest];
      _invalidationCount++;
    }

    [self.parentByChild setObject:parentSuite forKey:childTest];

    // Walk up from parentSuite to root and invalidate its cache.
    id root = [self rootSuiteForSuiteLocked:parentSuite];
    if (root != nil && [self.cacheByRootSuite objectForKey:root] != nil) {
      [self.cacheByRootSuite removeObjectForKey:root];
      _invalidationCount++;
    }
  } @finally {
    [self.lock unlock];
  }
}

- (void)clearPrunedUnattachedDisabledLeaves {
  [self.lock lock];
  @try {
    [self.prunedUnattachedDisabledLeaves removeAllObjects];
    [self.prunedUnattachedDisabledKeys removeAllObjects];
  } @finally {
    [self.lock unlock];
  }
}

- (void)invalidateAllCaches {
  [self.lock lock];
  @try {
    if (self.cacheByRootSuite.count > 0) {
      _invalidationCount += self.cacheByRootSuite.count;
      [self.cacheByRootSuite removeAllObjects];
    }
    [self.prunedUnattachedDisabledLeaves removeAllObjects];
    [self.prunedUnattachedDisabledKeys removeAllObjects];
  } @finally {
    [self.lock unlock];
  }
}

- (void)resetStatistics {
  [self.lock lock];
  @try {
    _evaluationCount = 0;
    _cacheHitCount = 0;
    _cacheMissCount = 0;
    _invalidationCount = 0;
    _preAttachmentFilterCount = 0;
  } @finally {
    [self.lock unlock];
  }
}

- (BOOL)isStandardRootSuite:(id)rootSuite {
  NSString *name = [self nameForTestObject:rootSuite];
  if (name.length == 0) {
    return NO;
  }
  return ([name isEqualToString:@"All tests"] ||
          [name isEqualToString:@"Selected tests"] ||
          [name isEqualToString:@"Multiple Selected Tests"] ||
          [name hasSuffix:@".xctest"]);
}

- (nullable NSString *)bundleNameForLeafObject:(id)leafObject {
  if (leafObject == nil) {
    return nil;
  }
  NSBundle *bundle = [NSBundle bundleForClass:[leafObject class]];
  NSString *last = bundle.bundleURL.lastPathComponent;
  if (last.length > 0 && [last hasSuffix:@".xctest"]) {
    return last;
  }
  return nil;
}

- (void)recordPrunedDisabledLeafLocked:(GXParsedTestName *)parsed
                            leafObject:(id)leafObject {
  NSString *bundleName = [self bundleNameForLeafObject:leafObject];
  NSString *key = [NSString stringWithFormat:@"%@\x1F%@\x1F%@",
                                             bundleName ?: @"",
                                             parsed.suiteName,
                                             parsed.testName];
  if (![self.prunedUnattachedDisabledKeys containsObject:key]) {
    [self.prunedUnattachedDisabledKeys addObject:key];
    GXPrunedDisabledEntry *entry =
        [[GXPrunedDisabledEntry alloc] initWithParsedName:parsed bundleName:bundleName];
    [self.prunedUnattachedDisabledLeaves addObject:entry];
  }
}

- (BOOL)isRootEligibleForGlobalSharding:(id)rootSuite rawChildren:(NSArray *)rawChildren {
  // Multi-level suites (containing at least one child XCTestSuite) represent
  // bundle/top-level suites rather than unattached leaf-only XCTestCaseSuites.
  for (id child in rawChildren) {
    if ([self isSuiteObject:child]) {
      return YES;
    }
  }

  // Also treat standard Apple XCTest top-level / bundle suite names as eligible
  // even when empty or containing direct leaf tests.
  return [self isStandardRootSuite:rootSuite];
}

- (BOOL)leafMatchesFilterAndDisabled:(GXParsedTestName *)parsed {
  if (parsed.isDisabled && !self.policy.alsoRunDisabledTests) {
    return NO;
  }
  return [self.policy matchesTestWithSuiteName:parsed.suiteName testName:parsed.testName];
}

- (void)collectPostOrderFromSuite:(id)suite
                 rawTestsProvider:(GXRawTestsProvider)rawTestsProvider
                          visited:(NSHashTable *)visited
                 rawChildrenByKey:(NSMapTable<id, NSArray *> *)rawChildrenByKey
                   postOrderSuite:(NSMutableArray *)postOrderSuites
                      leafEntries:(NSMutableArray<GXLeafEntry *> *)leafEntries {
  if (suite == nil || [visited containsObject:suite]) {
    return;
  }
  [visited addObject:suite];

  NSArray *children = rawTestsProvider(suite) ?: @[];
  [rawChildrenByKey setObject:children forKey:suite];

  for (id child in children) {
    if ([self isSuiteObject:child]) {
      // Also backfill parent link if a suite was populated before swizzling
      // (or outside addTest:), ensuring consistent upward walks.
      if ([self.parentByChild objectForKey:child] == nil) {
        [self.parentByChild setObject:suite forKey:child];
      }
      [self collectPostOrderFromSuite:child
                     rawTestsProvider:rawTestsProvider
                              visited:visited
                     rawChildrenByKey:rawChildrenByKey
                       postOrderSuite:postOrderSuites
                          leafEntries:leafEntries];
    } else {
      GXParsedTestName *parsed = GXParseTestName(child);
      GXLeafEntry *entry = [[GXLeafEntry alloc] initWithTestObject:child
                                                        parsedName:parsed
                                                    discoveryIndex:leafEntries.count];
      [leafEntries addObject:entry];
    }
  }

  [postOrderSuites addObject:suite];
}

- (GXRootEvaluationResult *)evaluateRootSuiteLocked:(id)rootSuite
                                   rawTestsProvider:(GXRawTestsProvider)rawTestsProvider
                                    shardingEnabled:(BOOL)shardingEnabled
                                        totalShards:(int32_t)totalShards
                                         shardIndex:(int32_t)shardIndex {
  NSPointerFunctionsOptions weakPointerOpts =
      NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality;
  NSPointerFunctionsOptions opaquePointerOpts =
      NSPointerFunctionsOpaqueMemory | NSPointerFunctionsObjectPointerPersonality;

  NSHashTable *visited = [NSHashTable hashTableWithOptions:opaquePointerOpts];
  NSMapTable<id, NSArray *> *rawChildrenByKey =
      [NSMapTable mapTableWithKeyOptions:weakPointerOpts
                            valueOptions:NSPointerFunctionsStrongMemory];
  NSMutableArray *postOrderSuites = [NSMutableArray array];
  NSMutableArray<GXLeafEntry *> *leafEntries = [NSMutableArray array];

  [self collectPostOrderFromSuite:rootSuite
                 rawTestsProvider:rawTestsProvider
                          visited:visited
                 rawChildrenByKey:rawChildrenByKey
                   postOrderSuite:postOrderSuites
                      leafEntries:leafEntries];

  // Filter pass: collect all leaves matching the active --gtest_filter (both
  // runnable tests and suppressed DISABLED_ tests) so suppressed tests can be
  // reported with exact upstream GoogleTest is_reportable() & shard semantics.
  NSMutableArray<GXLeafEntry *> *filterMatchingEntries =
      [NSMutableArray arrayWithCapacity:leafEntries.count + self.prunedUnattachedDisabledLeaves.count];
  NSMutableSet<NSString *> *seenLeafKeys = [NSMutableSet setWithCapacity:leafEntries.count];

  for (GXLeafEntry *entry in leafEntries) {
    NSString *key = [NSString stringWithFormat:@"%@\x1F%@",
                                               entry.parsedName.suiteName,
                                               entry.parsedName.testName];
    [seenLeafKeys addObject:key];
    if ([self.policy matchesTestWithSuiteName:entry.parsedName.suiteName
                                     testName:entry.parsedName.testName]) {
      [filterMatchingEntries addObject:entry];
    }
  }

  // Merge any DISABLED_ leaves from all-disabled classes that Apple XCTest
  // discarded before attaching to the bundle suite (because their pre-attachment
  // -[XCTestSuite tests] returned @[]).
  //
  // Guard strictly:
  // - Only when alsoRunDisabledTests is NO (never synthesize phantom runnable entries).
  // - Only for standard XCTest root/bundle suites ("All tests", "Selected tests",
  //   "Multiple Selected Tests", "*.xctest"), never arbitrary programmatic suites.
  // - Scoped by .xctest bundle name when bundle suites are present in the tree.
  if (!self.policy.alsoRunDisabledTests && [self isStandardRootSuite:rootSuite]) {
    NSMutableSet<NSString *> *treeBundleNames = [NSMutableSet set];
    for (id suiteObj in postOrderSuites) {
      NSString *sName = [self nameForTestObject:suiteObj];
      if (sName.length > 0 && [sName hasSuffix:@".xctest"]) {
        [treeBundleNames addObject:sName];
      }
    }

    NSUInteger syntheticIdx = leafEntries.count;
    for (GXPrunedDisabledEntry *pruned in self.prunedUnattachedDisabledLeaves) {
      if (treeBundleNames.count > 0 && pruned.bundleName.length > 0 &&
          ![treeBundleNames containsObject:pruned.bundleName]) {
        continue;
      }
      GXParsedTestName *parsed = pruned.parsedName;
      NSString *key = [NSString stringWithFormat:@"%@\x1F%@", parsed.suiteName, parsed.testName];
      if ([seenLeafKeys containsObject:key]) {
        continue;
      }
      [seenLeafKeys addObject:key];
      if ([self.policy matchesTestWithSuiteName:parsed.suiteName testName:parsed.testName]) {
        GXLeafEntry *synthetic = [[GXLeafEntry alloc] initWithTestObject:[NSNull null]
                                                              parsedName:parsed
                                                          discoveryIndex:syntheticIdx++];
        [filterMatchingEntries addObject:synthetic];
      }
    }
  }

  // Upstream GoogleTest writes GTEST_SHARD_STATUS_FILE unconditionally before
  // ShouldShard() so harnesses (such as Bazel) can probe sharding support even
  // when GTEST_TOTAL_SHARDS=1 or sharding env vars are unset.
  [self.policy notifyShardProtocolAcknowledged];

  // Deterministic sort + global sharding pass.
  if (shardingEnabled) {
    [filterMatchingEntries sortUsingComparator:^NSComparisonResult(GXLeafEntry *a, GXLeafEntry *b) {
      NSComparisonResult suiteCmp =
          [a.parsedName.suiteName compare:b.parsedName.suiteName options:NSLiteralSearch];
      if (suiteCmp != NSOrderedSame) {
        return suiteCmp;
      }
      NSComparisonResult testCmp =
          [a.parsedName.testName compare:b.parsedName.testName options:NSLiteralSearch];
      if (testCmp != NSOrderedSame) {
        return testCmp;
      }
      if (a.discoveryIndex < b.discoveryIndex) {
        return NSOrderedAscending;
      }
      if (a.discoveryIndex > b.discoveryIndex) {
        return NSOrderedDescending;
      }
      return NSOrderedSame;
    }];
  }

  // Match upstream UnitTestImpl::FilterTests (gtest.cc):
  // - Runnable tests increment runnableIndex and run iff selected by shard.
  // - Suppressed DISABLED_ tests check ShouldRunOnShard with the current
  //   runnableIndex WITHOUT incrementing it, so runnable shard assignments are
  //   unaffected and each suppressed test is reported by exactly one shard.
  NSHashTable *survivingLeaves = [NSHashTable hashTableWithOptions:opaquePointerOpts];
  NSMutableArray<GXParsedTestName *> *reportableSuppressed = [NSMutableArray array];
  BOOL alsoRunDisabled = self.policy.alsoRunDisabledTests;
  int32_t runnableCount = 0;

  for (GXLeafEntry *entry in filterMatchingEntries) {
    BOOL isSuppressed = entry.parsedName.isDisabled && !alsoRunDisabled;
    BOOL inThisShard = !shardingEnabled ||
                       [self.policy shouldRunOnShardWithTotalShards:totalShards
                                                         shardIndex:shardIndex
                                                             testID:runnableCount];
    if (!isSuppressed) {
      runnableCount++;
      if (inThisShard) {
        [survivingLeaves addObject:entry.testObject];
      }
    } else if (inThisShard) {
      [reportableSuppressed addObject:entry.parsedName];
    }
  }

  // Bottom-up materialization & empty child suite pruning.
  NSMapTable<id, NSArray *> *filteredChildrenBySuite =
      [NSMapTable mapTableWithKeyOptions:weakPointerOpts
                            valueOptions:NSPointerFunctionsStrongMemory];

  for (id suite in postOrderSuites) {
    NSArray *rawChildren = [rawChildrenByKey objectForKey:suite] ?: @[];
    NSMutableArray *filtered = [NSMutableArray arrayWithCapacity:rawChildren.count];

    for (id child in rawChildren) {
      if ([self isSuiteObject:child]) {
        NSArray *childFiltered = [filteredChildrenBySuite objectForKey:child];
        if (childFiltered.count > 0) {
          [filtered addObject:child];
        }
      } else {
        if ([survivingLeaves containsObject:child]) {
          [filtered addObject:child];
        }
      }
    }

    [filteredChildrenBySuite setObject:[filtered copy] forKey:suite];
  }

  // When an unattached non-standard leaf-only class suite evaluates to 0 runnable
  // tests under non-sharded discovery, Apple XCTest discards the class suite before
  // attaching it to the bundle suite. Record its disabled leaves here in the single
  // evaluation pass (avoiding a redundant pre-pass) so the real root suite still
  // reports them with upstream GoogleTest parity.
  if (!alsoRunDisabled && survivingLeaves.count == 0 && leafEntries.count > 0 &&
      ![self isRootEligibleForGlobalSharding:rootSuite
                                 rawChildren:[rawChildrenByKey objectForKey:rootSuite] ?: @[]]) {
    for (GXLeafEntry *entry in leafEntries) {
      if (entry.parsedName.isDisabled) {
        [self recordPrunedDisabledLeafLocked:entry.parsedName leafObject:entry.testObject];
      }
    }
  }

  if (self.policy.verboseLoggingEnabled) {
    NSString *rootName = [self nameForTestObject:rootSuite] ?: @"<unnamed>";
    NSString *filterDesc = self.policy.filterDescription ?: @"*";
    fprintf(stderr,
            "[GTestXCTest] Root '%s': discovered=%lu filtered=%d selected=%lu suppressed=%lu "
            "(filter='%s', shard=%d/%d, also_run_disabled=%d)\n",
            rootName.UTF8String,
            (unsigned long)leafEntries.count,
            runnableCount,
            (unsigned long)survivingLeaves.count,
            (unsigned long)reportableSuppressed.count,
            filterDesc.UTF8String,
            shardingEnabled ? shardIndex : -1,
            shardingEnabled ? totalShards : -1,
            alsoRunDisabled ? 1 : 0);
  }

  return [[GXRootEvaluationResult alloc]
      initWithFilteredChildrenBySuite:filteredChildrenBySuite
            reportableSuppressedTests:reportableSuppressed];
}

- (NSArray *)filteredTestsForSuite:(id)suite
                  rawTestsProvider:(GXRawTestsProvider)rawTestsProvider {
  if (suite == nil || rawTestsProvider == nil) {
    return @[];
  }

  [self.lock lock];
  @try {
    id rootSuite = [self rootSuiteForSuiteLocked:suite];

    GXRootEvaluationResult *cached = [self.cacheByRootSuite objectForKey:rootSuite];
    if (cached != nil) {
      _cacheHitCount++;
      NSArray *result = [cached.filteredChildrenBySuite objectForKey:suite];
      return result ?: @[];
    }

    int32_t totalShards = -1;
    int32_t shardIndex = -1;
    BOOL shardingEnabled = [self.policy shouldShardWithTotalShards:&totalShards
                                                        shardIndex:&shardIndex];

    // Guard against Apple XCTest's bottom-up construction: XCTest calls
    // -[XCTestCaseSuite tests] BEFORE -[bundleSuite addTest:classSuite].
    // When sharding is active on an unattached leaf-only suite, apply stateless
    // filtering + DISABLED_ only and defer global sharding until attached to root.
    // If all leaves are suppressed DISABLED_, record them so the root evaluation
    // still reports them after Apple XCTest discards the empty class suite.
    if (shardingEnabled && rootSuite == suite) {
      NSArray *rawChildren = rawTestsProvider(suite) ?: @[];
      if (![self isRootEligibleForGlobalSharding:rootSuite rawChildren:rawChildren]) {
        _preAttachmentFilterCount++;
        NSMutableArray *preFiltered = [NSMutableArray arrayWithCapacity:rawChildren.count];
        NSMutableArray<GXLeafEntry *> *disabledInSuite = nil;

        for (id child in rawChildren) {
          GXParsedTestName *parsed = GXParseTestName(child);
          if ([self leafMatchesFilterAndDisabled:parsed]) {
            [preFiltered addObject:child];
          } else if (parsed.isDisabled && !self.policy.alsoRunDisabledTests) {
            if (disabledInSuite == nil) {
              disabledInSuite = [NSMutableArray array];
            }
            [disabledInSuite addObject:[[GXLeafEntry alloc] initWithTestObject:child
                                                                    parsedName:parsed
                                                                discoveryIndex:0]];
          }
        }

        if (preFiltered.count == 0 && disabledInSuite.count > 0) {
          for (GXLeafEntry *entry in disabledInSuite) {
            [self recordPrunedDisabledLeafLocked:entry.parsedName leafObject:entry.testObject];
          }
        }
        return [preFiltered copy];
      }
    }

    _cacheMissCount++;
    _evaluationCount++;

    GXRootEvaluationResult *evaluated =
        [self evaluateRootSuiteLocked:rootSuite
                     rawTestsProvider:rawTestsProvider
                      shardingEnabled:shardingEnabled
                          totalShards:totalShards
                           shardIndex:shardIndex];
    [self.cacheByRootSuite setObject:evaluated forKey:rootSuite];

    NSArray *result = [evaluated.filteredChildrenBySuite objectForKey:suite];
    return result ?: @[];
  } @finally {
    [self.lock unlock];
  }
}

- (NSArray<GXParsedTestName *> *)reportableSuppressedTestsForSuite:(id)suite {
  if (suite == nil) {
    return @[];
  }
  [self.lock lock];
  @try {
    id rootSuite = [self rootSuiteForSuiteLocked:suite];
    GXRootEvaluationResult *cached = [self.cacheByRootSuite objectForKey:rootSuite];
    return cached ? cached.reportableSuppressedTests : @[];
  } @finally {
    [self.lock unlock];
  }
}

- (NSArray<GXParsedTestName *> *)allReportableSuppressedTests {
  [self.lock lock];
  @try {
    NSMutableArray<GXParsedTestName *> *results = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (id rootKey in self.cacheByRootSuite) {
      GXRootEvaluationResult *cached = [self.cacheByRootSuite objectForKey:rootKey];
      for (GXParsedTestName *parsed in cached.reportableSuppressedTests) {
        NSString *dedupeKey =
            [NSString stringWithFormat:@"%@\x1F%@", parsed.suiteName, parsed.testName];
        if (![seen containsObject:dedupeKey]) {
          [seen addObject:dedupeKey];
          [results addObject:parsed];
        }
      }
    }
    [results sortUsingComparator:^NSComparisonResult(GXParsedTestName *a, GXParsedTestName *b) {
      NSComparisonResult suiteCmp =
          [a.suiteName compare:b.suiteName options:NSLiteralSearch];
      if (suiteCmp != NSOrderedSame) {
        return suiteCmp;
      }
      return [a.testName compare:b.testName options:NSLiteralSearch];
    }];
    return [results copy];
  } @finally {
    [self.lock unlock];
  }
}

@end
