#import <XCTest/XCTest.h>
#import "GTestXCTestCore.h"
#import "GTestBridge.h"

#include <stdlib.h>

#pragma mark - Synthetic Test Doubles

/// Lightweight leaf test object mimicking XCTestCase's -name format so unit
/// tests can exercise both Objective-C ("-[ObjCTests testFoo]") and Swift
/// module-qualified ("-[TestModule.SwiftTests testBar]") names cleanly.
@interface GXFakeLeafTest : NSObject
@property(nonatomic, copy, readonly) NSString *name;
- (instancetype)initWithSuiteName:(NSString *)suiteName testName:(NSString *)testName;
@end

@implementation GXFakeLeafTest
- (instancetype)initWithSuiteName:(NSString *)suiteName testName:(NSString *)testName {
  self = [super init];
  if (self != nil) {
    _name = [NSString stringWithFormat:@"-[%@ %@]", suiteName, testName];
  }
  return self;
}
- (NSString *)description {
  return self.name;
}
@end

/// Synthetic object with ONLY -invocation (no -name) to exercise the selector
/// fallback path and Swift throws/async suffix stripping.
@interface GXInvocationOnlyTestDouble : NSObject
@property(nonatomic, strong, readonly) NSInvocation *invocation;
- (instancetype)initWithSelector:(SEL)selector;
- (BOOL)testFetchAndReturnError:(NSError **)error;
- (void)testAsyncFetchWithCompletionHandler:(void (^)(void))handler;
@end

@implementation GXInvocationOnlyTestDouble
- (instancetype)initWithSelector:(SEL)selector {
  self = [super init];
  if (self != nil) {
    NSMethodSignature *sig = [self methodSignatureForSelector:selector];
    _invocation = [NSInvocation invocationWithMethodSignature:sig];
    _invocation.selector = selector;
  }
  return self;
}
- (BOOL)testFetchAndReturnError:(NSError **)error { return YES; }
- (void)testAsyncFetchWithCompletionHandler:(void (^)(void))handler {}
@end

/// Synthetic object implementing BOTH -name and -invocation where -name is
/// customized (mimicking Quick/Nimble or normalized Swift async/throws tests).
@interface GXCustomNameAndInvocationDouble : GXInvocationOnlyTestDouble
@property(nonatomic, copy, readonly) NSString *name;
- (instancetype)initWithName:(NSString *)name selector:(SEL)selector;
@end

@implementation GXCustomNameAndInvocationDouble
- (instancetype)initWithName:(NSString *)name selector:(SEL)selector {
  self = [super initWithSelector:selector];
  if (self != nil) {
    _name = [name copy];
  }
  return self;
}
@end

/// Lightweight synthetic suite mimicking XCTestSuite (-name, -tests, -addTest:)
/// so unit tests stay 100% isolated from real XCTestSuite globals.
@interface GXFakeSuite : NSObject
@property(nonatomic, copy, readonly) NSString *name;
@property(nonatomic, strong, readonly) NSMutableArray *mutableTests;
- (instancetype)initWithName:(NSString *)name;
- (void)addTest:(id)test;
- (NSArray *)tests;
@end

@implementation GXFakeSuite
- (instancetype)initWithName:(NSString *)name {
  self = [super init];
  if (self != nil) {
    _name = [name copy];
    _mutableTests = [NSMutableArray array];
  }
  return self;
}
- (void)addTest:(id)test {
  [self.mutableTests addObject:test];
}
- (NSArray *)tests {
  return [self.mutableTests copy];
}
- (NSString *)description {
  return self.name;
}
@end

/// Isolated filter/shard policy for unit testing GXSuiteTreeCache.
@interface GXConfigurableTestPolicy : NSObject <GXFilterPolicy>
@property(nonatomic, copy) NSString *filterPattern;
@property(nonatomic) BOOL useGTestBridgeForFilter;
@property(nonatomic) BOOL alsoRunDisabledTests;
@property(nonatomic) BOOL verboseLoggingEnabled;
@property(nonatomic) int32_t totalShards;
@property(nonatomic) int32_t shardIndex;
@property(nonatomic, readonly) NSUInteger shardAcknowledgeCount;
@property(nonatomic, copy, nullable) BOOL (^customMatcher)(NSString *suiteName, NSString *testName);
@end

@implementation GXConfigurableTestPolicy {
  NSUInteger _shardAcknowledgeCount;
}

- (instancetype)init {
  self = [super init];
  if (self != nil) {
    _filterPattern = @"*";
    _useGTestBridgeForFilter = NO;
    _alsoRunDisabledTests = NO;
    _verboseLoggingEnabled = NO;
    _totalShards = -1;
    _shardIndex = -1;
  }
  return self;
}

- (BOOL)isDefaultFilter {
  return [self.filterPattern isEqualToString:@"*"] && self.customMatcher == nil;
}

- (NSString *)filterDescription {
  return self.filterPattern;
}

- (BOOL)matchesTestWithSuiteName:(NSString *)suiteName testName:(NSString *)testName {
  if (self.customMatcher != nil) {
    return self.customMatcher(suiteName, testName);
  }
  if (self.useGTestBridgeForFilter) {
    return gx_gtest_filter_matches_test(suiteName.UTF8String, testName.UTF8String) ? YES : NO;
  }
  return YES;
}

- (BOOL)shouldShardWithTotalShards:(int32_t *)outTotalShards
                        shardIndex:(int32_t *)outShardIndex {
  if (self.totalShards > 1 && self.shardIndex >= 0 && self.shardIndex < self.totalShards) {
    if (outTotalShards != NULL) *outTotalShards = self.totalShards;
    if (outShardIndex != NULL) *outShardIndex = self.shardIndex;
    return YES;
  }
  if (outTotalShards != NULL) *outTotalShards = -1;
  if (outShardIndex != NULL) *outShardIndex = -1;
  return NO;
}

- (BOOL)shouldRunOnShardWithTotalShards:(int32_t)totalShards
                             shardIndex:(int32_t)shardIndex
                                 testID:(int32_t)testID {
  return gx_gtest_should_run_on_shard(totalShards, shardIndex, testID) ? YES : NO;
}

- (void)notifyShardProtocolAcknowledged {
  _shardAcknowledgeCount++;
}

- (NSUInteger)shardAcknowledgeCount {
  return _shardAcknowledgeCount;
}

@end

#pragma mark - Test Suite

@interface GTestXCTestTests : XCTestCase
@end

@implementation GTestXCTestTests

- (void)clearGTestEnvironment {
  unsetenv("GTEST_FILTER");
  unsetenv("GTEST_ALSO_RUN_DISABLED_TESTS");
  unsetenv("GTEST_OUTPUT");
  unsetenv("XML_OUTPUT_FILE");
  unsetenv("GTEST_TOTAL_SHARDS");
  unsetenv("GTEST_SHARD_INDEX");
  unsetenv("GTEST_SHARD_STATUS_FILE");
  unsetenv("GTEST_XCTEST_VERBOSE");
}

- (void)setUp {
  [super setUp];
  [self clearGTestEnvironment];
  const char *argv[] = {"xctest", NULL};
  gx_gtest_reinit_for_testing(1, argv);
}

- (void)tearDown {
  [self clearGTestEnvironment];
  const char *argv[] = {"xctest", NULL};
  gx_gtest_reinit_for_testing(1, argv);
  [GXSharedSuiteTreeCache() invalidateAllCaches];
  [super tearDown];
}

- (GXRawTestsProvider)fakeSuiteProvider {
  return ^NSArray *(id suite) {
    return ((GXFakeSuite *)suite).tests;
  };
}

- (void)addTest:(id)child toSuite:(GXFakeSuite *)parent cache:(GXSuiteTreeCache *)cache {
  [parent addTest:child];
  [cache recordParent:parent forChild:child];
}

- (NSArray<NSString *> *)collectLeafNamesFromSuite:(GXFakeSuite *)suite
                                             cache:(GXSuiteTreeCache *)cache {
  NSMutableArray<NSString *> *names = [NSMutableArray array];
  NSArray *children = [cache filteredTestsForSuite:suite
                                  rawTestsProvider:[self fakeSuiteProvider]];
  for (id child in children) {
    if ([child isKindOfClass:[GXFakeSuite class]]) {
      [names addObjectsFromArray:[self collectLeafNamesFromSuite:child cache:cache]];
    } else {
      GXParsedTestName *parsed = GXParseTestName(child);
      [names addObject:[NSString stringWithFormat:@"%@.%@", parsed.suiteName, parsed.testName]];
    }
  }
  return names;
}

#pragma mark - GXTestNameParser Tests

- (void)testParseRealXCTestCasePrefersName {
  GXParsedTestName *parsed = GXParseTestName(self);
  XCTAssertEqualObjects(parsed.suiteName, @"GTestXCTestTests");
  XCTAssertEqualObjects(parsed.testName, @"testParseRealXCTestCasePrefersName");
  XCTAssertFalse(parsed.isDisabled);
}

- (void)testParsePrefersNameOverBridgedSelector {
  GXCustomNameAndInvocationDouble *custom =
      [[GXCustomNameAndInvocationDouble alloc]
          initWithName:@"-[MyModule.NetworkTests testFetch]"
              selector:@selector(testFetchAndReturnError:)];
  GXParsedTestName *parsed = GXParseTestName(custom);
  XCTAssertEqualObjects(parsed.suiteName, @"MyModule.NetworkTests");
  XCTAssertEqualObjects(parsed.testName, @"testFetch");
}

- (void)testParseInvocationFallbackStripsSwiftThrowsAndAsyncSuffixes {
  GXInvocationOnlyTestDouble *throwsDouble =
      [[GXInvocationOnlyTestDouble alloc] initWithSelector:@selector(testFetchAndReturnError:)];
  GXParsedTestName *parsedThrows = GXParseTestName(throwsDouble);
  XCTAssertEqualObjects(parsedThrows.suiteName, @"GXInvocationOnlyTestDouble");
  XCTAssertEqualObjects(parsedThrows.testName, @"testFetch");

  GXInvocationOnlyTestDouble *asyncDouble =
      [[GXInvocationOnlyTestDouble alloc]
          initWithSelector:@selector(testAsyncFetchWithCompletionHandler:)];
  GXParsedTestName *parsedAsync = GXParseTestName(asyncDouble);
  XCTAssertEqualObjects(parsedAsync.suiteName, @"GXInvocationOnlyTestDouble");
  XCTAssertEqualObjects(parsedAsync.testName, @"testAsyncFetch");
}

- (void)testParseNameStringPreservesSwiftModulePrefix {
  GXParsedTestName *swiftTest = GXParseTestNameString(@"-[MyModule.MathTests testAdd]", nil);
  XCTAssertEqualObjects(swiftTest.suiteName, @"MyModule.MathTests");
  XCTAssertEqualObjects(swiftTest.testName, @"testAdd");
  XCTAssertFalse(swiftTest.isDisabled);

  GXParsedTestName *objcTest = GXParseTestNameString(@"-[LegacyTests testSub]", nil);
  XCTAssertEqualObjects(objcTest.suiteName, @"LegacyTests");
  XCTAssertEqualObjects(objcTest.testName, @"testSub");
  XCTAssertFalse(objcTest.isDisabled);

  GXParsedTestName *dotTest = GXParseTestNameString(@"MyModule.MathTests.testMul", nil);
  XCTAssertEqualObjects(dotTest.suiteName, @"MyModule.MathTests");
  XCTAssertEqualObjects(dotTest.testName, @"testMul");
}

- (void)testDisabledDetectionRules {
  // ObjC disabled class
  XCTAssertTrue(GXIsTestDisabled(@"DISABLED_NetworkTests", @"testPing"));
  // Swift module-qualified disabled class
  XCTAssertTrue(GXIsTestDisabled(@"MyModule.DISABLED_NetworkTests", @"testPing"));
  // Standard XCTest disabled method (must start with 'test' for XCTest discovery)
  XCTAssertTrue(GXIsTestDisabled(@"MyModule.NetworkTests", @"testDISABLED_Ping"));
  // Raw GoogleTest disabled method (dynamic invocation)
  XCTAssertTrue(GXIsTestDisabled(@"NetworkTests", @"DISABLED_testPing"));

  // Non-disabled cases (including a Swift module named DISABLED_Legacy with an active class)
  XCTAssertFalse(GXIsTestDisabled(@"DISABLED_Legacy.ActiveTests", @"testPing"));
  XCTAssertFalse(GXIsTestDisabled(@"MyModule.NetworkTests", @"testPing"));
  XCTAssertFalse(GXIsTestDisabled(@"MyModule.NetworkTests", @"testPingDISABLED_Later"));
  XCTAssertFalse(GXIsTestDisabled(@"MyModule.NotDISABLED_Tests", @"testPing"));
}

#pragma mark - Single-Pass Caching & Root Traversal Tests

- (void)testSinglePassEvaluationAcrossRepeatedRootAndChildQueries {
  GXConfigurableTestPolicy *policy = [[GXConfigurableTestPolicy alloc] init];
  GXSuiteTreeCache *cache = [[GXSuiteTreeCache alloc] initWithPolicy:policy
                                                          suiteClass:[GXFakeSuite class]];

  GXFakeSuite *root = [[GXFakeSuite alloc] initWithName:@"All tests"];
  GXFakeSuite *bundle = [[GXFakeSuite alloc] initWithName:@"AppTests.xctest"];
  GXFakeSuite *classA = [[GXFakeSuite alloc] initWithName:@"ClassA"];
  GXFakeSuite *classB = [[GXFakeSuite alloc] initWithName:@"ClassB"];

  [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.ClassA" testName:@"test1"]
        toSuite:classA cache:cache];
  [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.ClassA" testName:@"test2"]
        toSuite:classA cache:cache];
  [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.ClassB" testName:@"test3"]
        toSuite:classB cache:cache];
  [self addTest:classA toSuite:bundle cache:cache];
  [self addTest:classB toSuite:bundle cache:cache];
  [self addTest:bundle toSuite:root cache:cache];

  // Query root, bundle, and classes multiple times.
  for (int i = 0; i < 3; i++) {
    XCTAssertEqual([cache filteredTestsForSuite:root rawTestsProvider:[self fakeSuiteProvider]].count, 1U);
    XCTAssertEqual([cache filteredTestsForSuite:bundle rawTestsProvider:[self fakeSuiteProvider]].count, 2U);
    XCTAssertEqual([cache filteredTestsForSuite:classA rawTestsProvider:[self fakeSuiteProvider]].count, 2U);
    XCTAssertEqual([cache filteredTestsForSuite:classB rawTestsProvider:[self fakeSuiteProvider]].count, 1U);
  }

  XCTAssertEqual(cache.evaluationCount, 1U);
  XCTAssertEqual(cache.cacheMissCount, 1U);
  XCTAssertEqual(cache.cacheHitCount, 11U);
  // Sharding protocol is acknowledged unconditionally even when sharding is off.
  XCTAssertEqual(policy.shardAcknowledgeCount, 1U);
}

- (void)testChildFirstQueryWalksUpToRootAndCachesWholeTree {
  GXConfigurableTestPolicy *policy = [[GXConfigurableTestPolicy alloc] init];
  GXSuiteTreeCache *cache = [[GXSuiteTreeCache alloc] initWithPolicy:policy
                                                          suiteClass:[GXFakeSuite class]];

  GXFakeSuite *root = [[GXFakeSuite alloc] initWithName:@"All tests"];
  GXFakeSuite *bundle = [[GXFakeSuite alloc] initWithName:@"AppTests.xctest"];
  GXFakeSuite *classA = [[GXFakeSuite alloc] initWithName:@"ClassA"];
  GXFakeSuite *classB = [[GXFakeSuite alloc] initWithName:@"ClassB"];

  [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.ClassA" testName:@"test1"]
        toSuite:classA cache:cache];
  [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.ClassB" testName:@"test2"]
        toSuite:classB cache:cache];
  [self addTest:classA toSuite:bundle cache:cache];
  [self addTest:classB toSuite:bundle cache:cache];
  [self addTest:bundle toSuite:root cache:cache];

  // Query leaf class suite FIRST; it should walk up to root and cache the full tree.
  XCTAssertEqual([cache filteredTestsForSuite:classB rawTestsProvider:[self fakeSuiteProvider]].count, 1U);
  XCTAssertEqual(cache.evaluationCount, 1U);

  // Subsequent queries on root, bundle, and sibling classA must all be cache hits.
  XCTAssertEqual([cache filteredTestsForSuite:root rawTestsProvider:[self fakeSuiteProvider]].count, 1U);
  XCTAssertEqual([cache filteredTestsForSuite:bundle rawTestsProvider:[self fakeSuiteProvider]].count, 2U);
  XCTAssertEqual([cache filteredTestsForSuite:classA rawTestsProvider:[self fakeSuiteProvider]].count, 1U);

  XCTAssertEqual(cache.evaluationCount, 1U);
  XCTAssertEqual(cache.cacheHitCount, 3U);
}

- (void)testAddTestInvalidatesRootAndChildCaches {
  GXConfigurableTestPolicy *policy = [[GXConfigurableTestPolicy alloc] init];
  GXSuiteTreeCache *cache = [[GXSuiteTreeCache alloc] initWithPolicy:policy
                                                          suiteClass:[GXFakeSuite class]];

  GXFakeSuite *root = [[GXFakeSuite alloc] initWithName:@"All tests"];
  GXFakeSuite *bundle = [[GXFakeSuite alloc] initWithName:@"AppTests.xctest"];
  GXFakeSuite *classA = [[GXFakeSuite alloc] initWithName:@"ClassA"];

  [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.ClassA" testName:@"test1"]
        toSuite:classA cache:cache];
  [self addTest:classA toSuite:bundle cache:cache];
  [self addTest:bundle toSuite:root cache:cache];

  XCTAssertEqual([cache filteredTestsForSuite:classA rawTestsProvider:[self fakeSuiteProvider]].count, 1U);
  XCTAssertEqual(cache.evaluationCount, 1U);
  XCTAssertEqual(cache.invalidationCount, 0U);

  // Mutating a nested child suite invalidates the root cache.
  [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.ClassA" testName:@"test2"]
        toSuite:classA cache:cache];
  XCTAssertEqual(cache.invalidationCount, 1U);

  XCTAssertEqual([cache filteredTestsForSuite:classA rawTestsProvider:[self fakeSuiteProvider]].count, 2U);
  XCTAssertEqual(cache.evaluationCount, 2U);
}

- (void)testReparentingInvalidatesOldRootCache {
  GXConfigurableTestPolicy *policy = [[GXConfigurableTestPolicy alloc] init];
  GXSuiteTreeCache *cache = [[GXSuiteTreeCache alloc] initWithPolicy:policy
                                                          suiteClass:[GXFakeSuite class]];

  GXFakeSuite *root1 = [[GXFakeSuite alloc] initWithName:@"All tests"];
  GXFakeSuite *root2 = [[GXFakeSuite alloc] initWithName:@"Selected tests"];
  GXFakeSuite *child = [[GXFakeSuite alloc] initWithName:@"ClassA"];
  [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.ClassA" testName:@"test1"]
        toSuite:child cache:cache];
  [self addTest:child toSuite:root1 cache:cache];

  // Populate cache on root1.
  XCTAssertEqual([cache filteredTestsForSuite:root1 rawTestsProvider:[self fakeSuiteProvider]].count, 1U);
  XCTAssertEqual(cache.evaluationCount, 1U);

  // Move child from root1 to root2; root1's stale cache must be invalidated.
  [root1.mutableTests removeObject:child];
  [self addTest:child toSuite:root2 cache:cache];
  XCTAssertEqual(cache.invalidationCount, 1U);

  XCTAssertEqual([cache filteredTestsForSuite:root1 rawTestsProvider:[self fakeSuiteProvider]].count, 0U);
  XCTAssertEqual([cache filteredTestsForSuite:root2 rawTestsProvider:[self fakeSuiteProvider]].count, 1U);
  XCTAssertEqual(cache.evaluationCount, 3U);
}

- (void)testWeakParentPointersDoNotRetainOrDangle {
  GXConfigurableTestPolicy *policy = [[GXConfigurableTestPolicy alloc] init];
  GXSuiteTreeCache *cache = [[GXSuiteTreeCache alloc] initWithPolicy:policy
                                                          suiteClass:[GXFakeSuite class]];

  GXFakeSuite *child = [[GXFakeSuite alloc] initWithName:@"ChildSuite"];
  [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.Child" testName:@"testOne"]
        toSuite:child cache:cache];

  __weak GXFakeSuite *weakParent = nil;
  @autoreleasepool {
    GXFakeSuite *parent = [[GXFakeSuite alloc] initWithName:@"All tests"];
    weakParent = parent;
    [self addTest:child toSuite:parent cache:cache];
    XCTAssertEqual([cache rootSuiteForSuite:child], parent);
  }

  // Parent must be deallocated (no retain cycle).
  XCTAssertNil(weakParent);

  // Walking up from child must safely return child itself with no dangling access.
  XCTAssertEqual([cache rootSuiteForSuite:child], child);
  NSArray *tests = [cache filteredTestsForSuite:child rawTestsProvider:[self fakeSuiteProvider]];
  XCTAssertEqual(tests.count, 1U);
}

#pragma mark - Bottom-Up Construction Sharding Guard

- (void)testUnattachedLeafSuiteDoesNotShardPrematurelyDuringConstruction {
  GXConfigurableTestPolicy *policy = [[GXConfigurableTestPolicy alloc] init];
  policy.totalShards = 2;
  policy.shardIndex = 1;  // test_id 0 would be dropped if sharded early!

  GXSuiteTreeCache *cache = [[GXSuiteTreeCache alloc] initWithPolicy:policy
                                                          suiteClass:[GXFakeSuite class]];

  // Step 1: Apple XCTest builds classSuite and queries .tests BEFORE adding it to bundleSuite.
  GXFakeSuite *classA = [[GXFakeSuite alloc] initWithName:@"SingleTestClass"];
  [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.SingleTestClass" testName:@"testOnly"]
        toSuite:classA cache:cache];

  NSArray *preAttach = [cache filteredTestsForSuite:classA rawTestsProvider:[self fakeSuiteProvider]];
  XCTAssertEqual(preAttach.count, 1U,
                 @"Unattached leaf class suite must not be emptied by sharding before bundle attachment");
  XCTAssertEqual(cache.preAttachmentFilterCount, 1U);
  XCTAssertEqual(cache.evaluationCount, 0U);
  XCTAssertEqual(policy.shardAcknowledgeCount, 0U);

  // Step 2: Bundle & root suites attach classA (and classB).
  GXFakeSuite *classB = [[GXFakeSuite alloc] initWithName:@"SecondTestClass"];
  [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.SecondTestClass" testName:@"testOnly"]
        toSuite:classB cache:cache];

  GXFakeSuite *bundle = [[GXFakeSuite alloc] initWithName:@"AppTests.xctest"];
  GXFakeSuite *root = [[GXFakeSuite alloc] initWithName:@"All tests"];
  [self addTest:classA toSuite:bundle cache:cache];
  [self addTest:classB toSuite:bundle cache:cache];
  [self addTest:bundle toSuite:root cache:cache];

  // Step 3: Now global sharding runs across root:
  // Sorted order: Mod.SecondTestClass.testOnly (id=0, shard 0), Mod.SingleTestClass.testOnly (id=1, shard 1)
  NSArray<NSString *> *selected = [self collectLeafNamesFromSuite:root cache:cache];
  XCTAssertEqualObjects(selected, @[@"Mod.SingleTestClass.testOnly"]);
  XCTAssertEqual(cache.evaluationCount, 1U);
  XCTAssertEqual(policy.shardAcknowledgeCount, 1U);
}

#pragma mark - Empty-Suite Pruning & DISABLED_ Semantics

- (void)testEmptySuitePruningAndDisabledTestsExcludedByDefault {
  GXConfigurableTestPolicy *policy = [[GXConfigurableTestPolicy alloc] init];
  policy.customMatcher = ^BOOL(NSString *suiteName, NSString *testName) {
    return ![testName containsString:@"FilteredOut"];
  };

  GXSuiteTreeCache *cache = [[GXSuiteTreeCache alloc] initWithPolicy:policy
                                                          suiteClass:[GXFakeSuite class]];

  GXFakeSuite *root = [[GXFakeSuite alloc] initWithName:@"All tests"];
  GXFakeSuite *bundle = [[GXFakeSuite alloc] initWithName:@"AppTests.xctest"];
  GXFakeSuite *activeClass = [[GXFakeSuite alloc] initWithName:@"ActiveTests"];
  GXFakeSuite *filteredClass = [[GXFakeSuite alloc] initWithName:@"FilteredTests"];
  GXFakeSuite *disabledClass = [[GXFakeSuite alloc] initWithName:@"DISABLED_Suite"];

  [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.ActiveTests" testName:@"testKeep"]
        toSuite:activeClass cache:cache];
  [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.ActiveTests" testName:@"testDISABLED_Skip"]
        toSuite:activeClass cache:cache];
  [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.FilteredTests" testName:@"testFilteredOut"]
        toSuite:filteredClass cache:cache];
  [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.DISABLED_Suite" testName:@"testAny"]
        toSuite:disabledClass cache:cache];

  [self addTest:activeClass toSuite:bundle cache:cache];
  [self addTest:filteredClass toSuite:bundle cache:cache];
  [self addTest:disabledClass toSuite:bundle cache:cache];
  [self addTest:bundle toSuite:root cache:cache];

  // Bundle suite must prune both filteredClass and disabledClass.
  NSArray *bundleChildren = [cache filteredTestsForSuite:bundle rawTestsProvider:[self fakeSuiteProvider]];
  XCTAssertEqualObjects(bundleChildren, @[activeClass]);

  NSArray<NSString *> *leafNames = [self collectLeafNamesFromSuite:root cache:cache];
  XCTAssertEqualObjects(leafNames, @[@"Mod.ActiveTests.testKeep"]);
}

- (void)testDisabledTestsDoNotConsumeShardSlots {
  NSMutableArray<NSArray<NSString *> *> *perShardResults = [NSMutableArray array];

  for (int32_t shardIndex = 0; shardIndex < 2; shardIndex++) {
    GXConfigurableTestPolicy *policy = [[GXConfigurableTestPolicy alloc] init];
    policy.totalShards = 2;
    policy.shardIndex = shardIndex;
    policy.alsoRunDisabledTests = NO;

    GXSuiteTreeCache *cache = [[GXSuiteTreeCache alloc] initWithPolicy:policy
                                                            suiteClass:[GXFakeSuite class]];
    GXFakeSuite *root = [[GXFakeSuite alloc] initWithName:@"All tests"];
    GXFakeSuite *bundle = [[GXFakeSuite alloc] initWithName:@"AppTests.xctest"];
    GXFakeSuite *cls = [[GXFakeSuite alloc] initWithName:@"Tests"];

    [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.Tests" testName:@"testA"] toSuite:cls cache:cache];
    [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.Tests" testName:@"testDISABLED_B"] toSuite:cls cache:cache];
    [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.Tests" testName:@"testC"] toSuite:cls cache:cache];
    [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.DISABLED_Suite" testName:@"testD"] toSuite:cls cache:cache];
    [self addTest:cls toSuite:bundle cache:cache];
    [self addTest:bundle toSuite:root cache:cache];

    [perShardResults addObject:[self collectLeafNamesFromSuite:root cache:cache]];
  }

  XCTAssertEqualObjects(perShardResults[0], @[@"Mod.Tests.testA"]);
  XCTAssertEqualObjects(perShardResults[1], @[@"Mod.Tests.testC"]);

  // With alsoRunDisabledTests = YES, all 4 tests are distributed (2 per shard).
  NSMutableSet<NSString *> *allWithDisabled = [NSMutableSet set];
  for (int32_t shardIndex = 0; shardIndex < 2; shardIndex++) {
    GXConfigurableTestPolicy *policy = [[GXConfigurableTestPolicy alloc] init];
    policy.totalShards = 2;
    policy.shardIndex = shardIndex;
    policy.alsoRunDisabledTests = YES;

    GXSuiteTreeCache *cache = [[GXSuiteTreeCache alloc] initWithPolicy:policy
                                                            suiteClass:[GXFakeSuite class]];
    GXFakeSuite *root = [[GXFakeSuite alloc] initWithName:@"All tests"];
    GXFakeSuite *bundle = [[GXFakeSuite alloc] initWithName:@"AppTests.xctest"];
    GXFakeSuite *cls = [[GXFakeSuite alloc] initWithName:@"Tests"];

    [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.Tests" testName:@"testA"] toSuite:cls cache:cache];
    [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.Tests" testName:@"testDISABLED_B"] toSuite:cls cache:cache];
    [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.Tests" testName:@"testC"] toSuite:cls cache:cache];
    [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.DISABLED_Suite" testName:@"testD"] toSuite:cls cache:cache];
    [self addTest:cls toSuite:bundle cache:cache];
    [self addTest:bundle toSuite:root cache:cache];

    NSArray<NSString *> *shardTests = [self collectLeafNamesFromSuite:root cache:cache];
    XCTAssertEqual(shardTests.count, 2U);
    [allWithDisabled addObjectsFromArray:shardTests];
  }
  XCTAssertEqual(allWithDisabled.count, 4U);
}

#pragma mark - Deterministic Sharding & Combined GTest Filter

- (void)testDeterministicShardOrderingIndependentOfInsertionOrder {
  NSArray<NSArray<NSString *> *> *specsForward = @[
    @[@"ModA.Alpha", @"test1"],
    @[@"ModA.Alpha", @"test2"],
    @[@"ModA.Beta", @"test1"],
    @[@"ModB.Gamma", @"test1"],
    @[@"ModB.Gamma", @"test2"],
    @[@"LegacyObjC", @"testZ"],
    @[@"LegacyObjC", @"testA"],
  ];
  NSArray<NSArray<NSString *> *> *specsReversed = [[specsForward reverseObjectEnumerator] allObjects];

  NSMutableSet<NSString *> *unionAllShards = [NSMutableSet set];
  NSUInteger totalSelectedAcrossShards = 0;

  for (int32_t shardIndex = 0; shardIndex < 3; shardIndex++) {
    GXConfigurableTestPolicy *policy = [[GXConfigurableTestPolicy alloc] init];
    policy.totalShards = 3;
    policy.shardIndex = shardIndex;

    GXSuiteTreeCache *cache1 = [[GXSuiteTreeCache alloc] initWithPolicy:policy suiteClass:[GXFakeSuite class]];
    GXFakeSuite *root1 = [[GXFakeSuite alloc] initWithName:@"All tests"];
    GXFakeSuite *bundle1 = [[GXFakeSuite alloc] initWithName:@"Bundle.xctest"];
    for (NSArray<NSString *> *pair in specsForward) {
      [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:pair[0] testName:pair[1]]
            toSuite:bundle1 cache:cache1];
    }
    [self addTest:bundle1 toSuite:root1 cache:cache1];

    GXSuiteTreeCache *cache2 = [[GXSuiteTreeCache alloc] initWithPolicy:policy suiteClass:[GXFakeSuite class]];
    GXFakeSuite *root2 = [[GXFakeSuite alloc] initWithName:@"All tests"];
    GXFakeSuite *bundle2 = [[GXFakeSuite alloc] initWithName:@"Bundle.xctest"];
    for (NSArray<NSString *> *pair in specsReversed) {
      [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:pair[0] testName:pair[1]]
            toSuite:bundle2 cache:cache2];
    }
    [self addTest:bundle2 toSuite:root2 cache:cache2];

    NSSet<NSString *> *set1 = [NSSet setWithArray:[self collectLeafNamesFromSuite:root1 cache:cache1]];
    NSSet<NSString *> *set2 = [NSSet setWithArray:[self collectLeafNamesFromSuite:root2 cache:cache2]];
    XCTAssertEqualObjects(set1, set2,
                          @"Shard %d must select identical tests regardless of discovery order", shardIndex);

    totalSelectedAcrossShards += set1.count;
    [unionAllShards unionSet:set1];
  }

  XCTAssertEqual(totalSelectedAcrossShards, specsForward.count);
  XCTAssertEqual(unionAllShards.count, specsForward.count);
}

- (void)testCombinedGTestBridgeFilterAndSharding {
  setenv("GTEST_FILTER", "TestModule.*:-*Slow*", 1);
  const char *argv[] = {"xctest", NULL};
  gx_gtest_reinit_for_testing(1, argv);

  NSMutableSet<NSString *> *unionShards = [NSMutableSet set];
  NSUInteger totalCount = 0;

  for (int32_t shardIndex = 0; shardIndex < 2; shardIndex++) {
    GXConfigurableTestPolicy *policy = [[GXConfigurableTestPolicy alloc] init];
    policy.useGTestBridgeForFilter = YES;
    policy.totalShards = 2;
    policy.shardIndex = shardIndex;

    GXSuiteTreeCache *cache = [[GXSuiteTreeCache alloc] initWithPolicy:policy suiteClass:[GXFakeSuite class]];
    GXFakeSuite *root = [[GXFakeSuite alloc] initWithName:@"All tests"];
    GXFakeSuite *bundle = [[GXFakeSuite alloc] initWithName:@"Bundle.xctest"];
    GXFakeSuite *cls = [[GXFakeSuite alloc] initWithName:@"MathTests"];

    [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"TestModule.MathTests" testName:@"testFast1"] toSuite:cls cache:cache];
    [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"TestModule.MathTests" testName:@"testFast2"] toSuite:cls cache:cache];
    [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"TestModule.MathTests" testName:@"testSlow1"] toSuite:cls cache:cache];
    [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"OtherModule.MathTests" testName:@"testFast3"] toSuite:cls cache:cache];
    [self addTest:cls toSuite:bundle cache:cache];
    [self addTest:bundle toSuite:root cache:cache];

    NSArray<NSString *> *selected = [self collectLeafNamesFromSuite:root cache:cache];
    XCTAssertEqual(selected.count, 1U, @"2 matching tests across 2 shards must yield 1 test per shard");
    totalCount += selected.count;
    [unionShards addObjectsFromArray:selected];
  }

  XCTAssertEqual(totalCount, 2U);
  NSSet *expected = [NSSet setWithArray:@[
    @"TestModule.MathTests.testFast1",
    @"TestModule.MathTests.testFast2",
  ]];
  XCTAssertEqualObjects(unionShards, expected);
}

- (void)testEmptyShardWhenTotalShardsExceedsTestCount {
  GXConfigurableTestPolicy *policy = [[GXConfigurableTestPolicy alloc] init];
  policy.totalShards = 10;
  policy.shardIndex = 9;

  GXSuiteTreeCache *cache = [[GXSuiteTreeCache alloc] initWithPolicy:policy suiteClass:[GXFakeSuite class]];
  GXFakeSuite *root = [[GXFakeSuite alloc] initWithName:@"All tests"];
  GXFakeSuite *bundle = [[GXFakeSuite alloc] initWithName:@"Bundle.xctest"];
  GXFakeSuite *cls = [[GXFakeSuite alloc] initWithName:@"MathTests"];

  [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.MathTests" testName:@"test1"] toSuite:cls cache:cache];
  [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.MathTests" testName:@"test2"] toSuite:cls cache:cache];
  [self addTest:cls toSuite:bundle cache:cache];
  [self addTest:bundle toSuite:root cache:cache];

  XCTAssertEqual([cache filteredTestsForSuite:root rawTestsProvider:[self fakeSuiteProvider]].count, 0U);
  XCTAssertEqual([cache filteredTestsForSuite:bundle rawTestsProvider:[self fakeSuiteProvider]].count, 0U);
  XCTAssertEqual([cache filteredTestsForSuite:cls rawTestsProvider:[self fakeSuiteProvider]].count, 0U);
  XCTAssertEqual(policy.shardAcknowledgeCount, 1U);
  XCTAssertEqual(cache.evaluationCount, 1U);
}

#pragma mark - Thread Safety & Live Swizzler Smoke Test

- (void)testConcurrentQueriesEvaluateOnceWithoutRaces {
  GXConfigurableTestPolicy *policy = [[GXConfigurableTestPolicy alloc] init];
  policy.totalShards = 2;
  policy.shardIndex = 0;

  GXSuiteTreeCache *cache = [[GXSuiteTreeCache alloc] initWithPolicy:policy suiteClass:[GXFakeSuite class]];
  GXFakeSuite *root = [[GXFakeSuite alloc] initWithName:@"All tests"];
  GXFakeSuite *bundle = [[GXFakeSuite alloc] initWithName:@"Bundle.xctest"];
  GXFakeSuite *cls = [[GXFakeSuite alloc] initWithName:@"ConcurrentTests"];

  for (int i = 0; i < 10; i++) {
    NSString *name = [NSString stringWithFormat:@"testItem%02d", i];
    [self addTest:[[GXFakeLeafTest alloc] initWithSuiteName:@"Mod.ConcurrentTests" testName:name]
          toSuite:cls cache:cache];
  }
  [self addTest:cls toSuite:bundle cache:cache];
  [self addTest:bundle toSuite:root cache:cache];

  GXRawTestsProvider provider = [self fakeSuiteProvider];
  dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);
  dispatch_group_t group = dispatch_group_create();
  const NSUInteger iterations = 32;
  NSUInteger counts[32] = {0};
  NSUInteger *countsPtr = counts;

  for (NSUInteger idx = 0; idx < iterations; idx++) {
    GXFakeSuite *target = (idx % 3 == 0) ? root : ((idx % 3 == 1) ? bundle : cls);
    dispatch_group_async(group, queue, ^{
      NSArray *res = [cache filteredTestsForSuite:target rawTestsProvider:provider];
      countsPtr[idx] = res.count;
      // Exercise thread-safe counter getters concurrently with queries.
      (void)cache.evaluationCount;
      (void)cache.cacheHitCount;
    });
  }
  dispatch_group_wait(group, DISPATCH_TIME_FOREVER);

  for (NSUInteger idx = 0; idx < iterations; idx++) {
    NSUInteger expected = (idx % 3 == 2) ? 5U : 1U;
    XCTAssertEqual(counts[idx], expected);
  }

  XCTAssertEqual(cache.evaluationCount, 1U);
  XCTAssertEqual(cache.cacheHitCount, 31U);
}

- (void)testSwizzlerInstallIsIdempotentAndFiltersLiveXCTestSuite {
  GXInstallXCTestSuiteFilter();
  GXInstallXCTestSuiteFilter();

  XCTAssertTrue(GXIsXCTestSuiteFilterInstalled());
  GXSuiteTreeCache *shared = GXSharedSuiteTreeCache();
  XCTAssertNotNil(shared);
  XCTAssertNotNil(GXSharedTestObservationReporter());

  setenv("GTEST_FILTER", "GTestXCTestTests.testSwizzler*", 1);
  const char *argv[] = {"xctest", NULL};
  gx_gtest_reinit_for_testing(1, argv);
  [shared invalidateAllCaches];

  XCTestSuite *root = [XCTestSuite testSuiteWithName:@"All tests"];
  XCTestSuite *bundle = [XCTestSuite testSuiteWithName:@"Synthetic.xctest"];
  XCTestSuite *cls = [XCTestSuite testSuiteWithName:@"GTestXCTestTests"];

  XCTestCase *matching =
      [GTestXCTestTests testCaseWithSelector:@selector(testSwizzlerInstallIsIdempotentAndFiltersLiveXCTestSuite)];
  XCTestCase *nonMatching =
      [GTestXCTestTests testCaseWithSelector:@selector(testDisabledDetectionRules)];
  [cls addTest:matching];
  [cls addTest:nonMatching];
  [bundle addTest:cls];
  [root addTest:bundle];

  XCTAssertEqual(root.tests.count, 1U);
  XCTAssertEqual(bundle.tests.count, 1U);
  XCTAssertEqual(cls.tests.count, 1U);
  XCTAssertEqualObjects(cls.tests.firstObject, matching);
}

@end
