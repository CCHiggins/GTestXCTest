#import <XCTest/XCTest.h>
#import "GTestBridge.h"

#include <stdlib.h>

@interface GTestBridgeTests : XCTestCase
@end

@implementation GTestBridgeTests

- (void)clearGTestEnvironment {
  unsetenv("GTEST_FILTER");
  unsetenv("GTEST_ALSO_RUN_DISABLED_TESTS");
  unsetenv("GTEST_TOTAL_SHARDS");
  unsetenv("GTEST_SHARD_INDEX");
  unsetenv("GTEST_SHARD_STATUS_FILE");
}

- (NSString *)currentFilterString {
  char *copy = gx_gtest_copy_current_filter();
  if (copy == NULL) {
    return @"";
  }
  NSString *result = @(copy);
  free(copy);
  return result;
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
  [super tearDown];
}

#pragma mark - Filter Matching

- (void)testDefaultFilterMatchesAllTests {
  XCTAssertTrue(gx_gtest_is_filter_default());
  XCTAssertEqualObjects([self currentFilterString], @"*");
  XCTAssertTrue(gx_gtest_filter_matches_test("TestModule.MathTests", "testAdd"));
  XCTAssertTrue(gx_gtest_filter_matches_test("LegacyObjCTests", "testSub"));
}

- (void)testSwiftModulePrefixFilters {
  setenv("GTEST_FILTER", "TestModule.*", 1);
  const char *argv[] = {"xctest", NULL};
  gx_gtest_reinit_for_testing(1, argv);

  XCTAssertFalse(gx_gtest_is_filter_default());
  XCTAssertTrue(gx_gtest_filter_matches_test("TestModule.MathTests", "testAdd"));
  XCTAssertTrue(gx_gtest_filter_matches_test("TestModule.StringTests", "testTrim"));
  XCTAssertFalse(gx_gtest_filter_matches_test("OtherModule.MathTests", "testAdd"));
  XCTAssertFalse(gx_gtest_filter_matches_test("LegacyObjCTests", "testAdd"));
}

- (void)testExactClassAndMethodAndWildcards {
  setenv("GTEST_FILTER",
         "TestModule.MathTests.testAdd:LegacyObjCTests.test?:*.WildcardTests.*",
         1);
  const char *argv[] = {"xctest", NULL};
  gx_gtest_reinit_for_testing(1, argv);

  XCTAssertTrue(gx_gtest_filter_matches_test("TestModule.MathTests", "testAdd"));
  XCTAssertFalse(gx_gtest_filter_matches_test("TestModule.MathTests", "testSub"));
  XCTAssertTrue(gx_gtest_filter_matches_test("LegacyObjCTests", "testA"));
  XCTAssertFalse(gx_gtest_filter_matches_test("LegacyObjCTests", "testAB"));
  XCTAssertTrue(gx_gtest_filter_matches_test("AnyMod.WildcardTests", "testAnything"));
}

- (void)testPositiveAndNegativeFilterExclusion {
  setenv("GTEST_FILTER", "TestModule.*:-*Slow*:TestModule.FlakyTests.*", 1);
  const char *argv[] = {"xctest", NULL};
  gx_gtest_reinit_for_testing(1, argv);

  XCTAssertTrue(gx_gtest_filter_matches_test("TestModule.MathTests", "testFastAdd"));
  XCTAssertFalse(gx_gtest_filter_matches_test("TestModule.MathTests", "testSlowAdd"));
  XCTAssertFalse(gx_gtest_filter_matches_test("TestModule.FlakyTests", "testFast"));
  XCTAssertFalse(gx_gtest_filter_matches_test("OtherModule.MathTests", "testFast"));
}

- (void)testNegativeOnlyFilterMatchesEverythingExceptExcluded {
  setenv("GTEST_FILTER", "-*Slow*", 1);
  const char *argv[] = {"xctest", NULL};
  gx_gtest_reinit_for_testing(1, argv);

  XCTAssertTrue(gx_gtest_filter_matches_test("TestModule.MathTests", "testFast"));
  XCTAssertFalse(gx_gtest_filter_matches_test("TestModule.MathTests", "testSlow"));
  XCTAssertTrue(gx_gtest_filter_matches_test("LegacyObjCTests", "testNormal"));
}

- (void)testCommandLineFilterOverridesEnvironmentVariable {
  setenv("GTEST_FILTER", "EnvModule.*", 1);
  const char *argv[] = {
    "xctest",
    "--unrelated-flag",
    "--help",
    "--gtest_filter=CliModule.*",
    NULL,
  };
  gx_gtest_reinit_for_testing(4, argv);

  XCTAssertEqualObjects([self currentFilterString], @"CliModule.*");
  XCTAssertTrue(gx_gtest_filter_matches_test("CliModule.FooTests", "testBar"));
  XCTAssertFalse(gx_gtest_filter_matches_test("EnvModule.FooTests", "testBar"));
}

- (void)testInitIsIdempotentAfterInitialization {
  const char *argv1[] = {"xctest", "--gtest_filter=FirstModule.*", NULL};
  gx_gtest_reinit_for_testing(2, argv1);

  const char *argv2[] = {"xctest", "--gtest_filter=SecondModule.*", NULL};
  gx_gtest_init(2, argv2);

  XCTAssertEqualObjects([self currentFilterString], @"FirstModule.*");
}

- (void)testNullInputsReturnFalseSafely {
  XCTAssertFalse(gx_gtest_filter_matches_test(NULL, "testFoo"));
  XCTAssertFalse(gx_gtest_filter_matches_test("MyTests", NULL));
  XCTAssertFalse(gx_gtest_filter_matches_test(NULL, NULL));
}

- (void)testConcurrentFilterQueriesAndCopiesAreThreadSafe {
  const char *argv[] = {"xctest", "--gtest_filter=TestModule.*:-*Slow*", NULL};
  gx_gtest_reinit_for_testing(2, argv);

  dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);
  dispatch_group_t group = dispatch_group_create();
  bool fastMatches[16] = {false};
  bool slowMatches[16] = {true};
  bool *fastPtr = fastMatches;
  bool *slowPtr = slowMatches;

  for (NSUInteger i = 0; i < 16; i++) {
    dispatch_group_async(group, queue, ^{
      fastPtr[i] = gx_gtest_filter_matches_test("TestModule.MathTests", "testFast");
      slowPtr[i] = gx_gtest_filter_matches_test("TestModule.MathTests", "testSlow");
      char *copy = gx_gtest_copy_current_filter();
      if (copy != NULL) {
        free(copy);
      }
    });
  }
  dispatch_group_wait(group, DISPATCH_TIME_FOREVER);

  for (NSUInteger i = 0; i < 16; i++) {
    XCTAssertTrue(fastMatches[i]);
    XCTAssertFalse(slowMatches[i]);
  }
}

#pragma mark - Disabled Tests Flag

- (void)testAlsoRunDisabledTestsDefaultIsFalse {
  XCTAssertFalse(gx_gtest_also_run_disabled_tests());
}

- (void)testAlsoRunDisabledTestsFromEnvironment {
  setenv("GTEST_ALSO_RUN_DISABLED_TESTS", "1", 1);
  const char *argv[] = {"xctest", NULL};
  gx_gtest_reinit_for_testing(1, argv);

  XCTAssertTrue(gx_gtest_also_run_disabled_tests());
}

- (void)testAlsoRunDisabledTestsFromCommandLineOverridesEnvironment {
  setenv("GTEST_ALSO_RUN_DISABLED_TESTS", "0", 1);
  const char *argv[] = {"xctest", "--gtest_also_run_disabled_tests", NULL};
  gx_gtest_reinit_for_testing(2, argv);

  XCTAssertTrue(gx_gtest_also_run_disabled_tests());
}

#pragma mark - Sharding

- (void)testShardingDisabledByDefault {
  int32_t total = 99;
  int32_t index = 99;
  XCTAssertFalse(gx_gtest_should_shard(&total, &index));
  XCTAssertEqual(total, -1);
  XCTAssertEqual(index, -1);
}

- (void)testShardingSingleShardReturnsFalse {
  setenv("GTEST_TOTAL_SHARDS", "1", 1);
  setenv("GTEST_SHARD_INDEX", "0", 1);
  const char *argv[] = {"xctest", NULL};
  gx_gtest_reinit_for_testing(1, argv);

  int32_t total = 0;
  int32_t index = 0;
  XCTAssertFalse(gx_gtest_should_shard(&total, &index));
}

- (void)testShardingFromEnvironment {
  setenv("GTEST_TOTAL_SHARDS", "4", 1);
  setenv("GTEST_SHARD_INDEX", "2", 1);
  const char *argv[] = {"xctest", NULL};
  gx_gtest_reinit_for_testing(1, argv);

  int32_t total = 0;
  int32_t index = 0;
  XCTAssertTrue(gx_gtest_should_shard(&total, &index));
  XCTAssertEqual(total, 4);
  XCTAssertEqual(index, 2);
}

- (void)testShardingCommandLineOverridesEnvironment {
  setenv("GTEST_TOTAL_SHARDS", "2", 1);
  setenv("GTEST_SHARD_INDEX", "0", 1);
  const char *argv[] = {
    "xctest",
    "--gtest_total_shards=5",
    "--gtest_shard_index=3",
    NULL,
  };
  gx_gtest_reinit_for_testing(3, argv);

  int32_t total = 0;
  int32_t index = 0;
  XCTAssertTrue(gx_gtest_should_shard(&total, &index));
  XCTAssertEqual(total, 5);
  XCTAssertEqual(index, 3);
}

- (void)testShardingPartitionsDisjointlyAndCompletely {
  NSArray<NSNumber *> *shardCounts = @[@1, @2, @3, @5, @10];
  NSArray<NSNumber *> *testCounts = @[@0, @1, @2, @7, @25];

  for (NSNumber *totalObj in shardCounts) {
    int32_t totalShards = totalObj.intValue;
    for (NSNumber *countObj in testCounts) {
      int32_t testCount = countObj.intValue;
      NSMutableDictionary<NSNumber *, NSNumber *> *seenCount = [NSMutableDictionary dictionary];

      for (int32_t shardIndex = 0; shardIndex < totalShards; shardIndex++) {
        for (int32_t testId = 0; testId < testCount; testId++) {
          if (gx_gtest_should_run_on_shard(totalShards, shardIndex, testId)) {
            NSNumber *key = @(testId);
            seenCount[key] = @(seenCount[key].integerValue + 1);
          }
        }
      }

      XCTAssertEqual((int32_t)seenCount.count, testCount,
                     @"Every test ID should appear in at least one shard (totalShards=%d, testCount=%d)",
                     totalShards, testCount);
      for (NSNumber *key in seenCount) {
        XCTAssertEqualObjects(seenCount[key], @1,
                              @"Test ID %@ must appear in exactly one shard", key);
      }
    }
  }
}

- (void)testWriteShardStatusFileCreatesFile {
  NSString *tempDir = NSTemporaryDirectory();
  NSString *statusPath = [tempDir stringByAppendingPathComponent:
      [NSString stringWithFormat:@"gx_shard_status_%@.tmp", [NSUUID UUID].UUIDString]];

  NSFileManager *fm = [NSFileManager defaultManager];
  [fm removeItemAtPath:statusPath error:nil];
  XCTAssertFalse([fm fileExistsAtPath:statusPath]);

  setenv("GTEST_SHARD_STATUS_FILE", statusPath.fileSystemRepresentation, 1);
  gx_gtest_write_shard_status_file_if_needed();

  XCTAssertTrue([fm fileExistsAtPath:statusPath]);
  [fm removeItemAtPath:statusPath error:nil];
}

@end
