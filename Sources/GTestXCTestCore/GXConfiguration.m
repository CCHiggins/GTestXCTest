#import "GXConfiguration.h"
#import "GTestBridge.h"

#include <stdlib.h>

@implementation GXBridgeFilterPolicy

+ (instancetype)sharedPolicy {
  static GXBridgeFilterPolicy *shared = nil;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    shared = [[GXBridgeFilterPolicy alloc] init];
  });
  return shared;
}

- (void)ensureBridgeInitialized {
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    @autoreleasepool {
      NSArray<NSString *> *arguments NS_VALID_UNTIL_END_OF_SCOPE =
          [NSProcessInfo processInfo].arguments;
      NSUInteger count = arguments.count;
      const char **argv = calloc(count + 1, sizeof(const char *));
      if (argv == NULL) {
        return;
      }
      for (NSUInteger i = 0; i < count; i++) {
        argv[i] = arguments[i].UTF8String;
      }
      gx_gtest_init((int)count, argv);
      free(argv);
    }
  });
}

- (BOOL)isDefaultFilter {
  [self ensureBridgeInitialized];
  return gx_gtest_is_filter_default() ? YES : NO;
}

- (BOOL)alsoRunDisabledTests {
  [self ensureBridgeInitialized];
  return gx_gtest_also_run_disabled_tests() ? YES : NO;
}

- (BOOL)verboseLoggingEnabled {
  const char *val = getenv("GTEST_XCTEST_VERBOSE");
  return (val != NULL && val[0] != '\0' && val[0] != '0');
}

- (NSString *)filterDescription {
  [self ensureBridgeInitialized];
  char *filter = gx_gtest_copy_current_filter();
  if (filter == NULL) {
    return @"*";
  }
  NSString *result = @(filter);
  free(filter);
  return result;
}

- (BOOL)matchesTestWithSuiteName:(NSString *)suiteName testName:(NSString *)testName {
  [self ensureBridgeInitialized];
  return gx_gtest_filter_matches_test(suiteName.UTF8String, testName.UTF8String) ? YES : NO;
}

- (BOOL)shouldShardWithTotalShards:(int32_t *)outTotalShards
                        shardIndex:(int32_t *)outShardIndex {
  [self ensureBridgeInitialized];
  return gx_gtest_should_shard(outTotalShards, outShardIndex) ? YES : NO;
}

- (BOOL)shouldRunOnShardWithTotalShards:(int32_t)totalShards
                             shardIndex:(int32_t)shardIndex
                                 testID:(int32_t)testID {
  return gx_gtest_should_run_on_shard(totalShards, shardIndex, testID) ? YES : NO;
}

- (void)notifyShardProtocolAcknowledged {
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    gx_gtest_write_shard_status_file_if_needed();
  });
}

#pragma mark - GXReportPolicy

- (nullable NSString *)rawReportFormatString {
  [self ensureBridgeInitialized];
  char *fmt = gx_gtest_copy_output_format();
  if (fmt == NULL) {
    return nil;
  }
  NSString *result = @(fmt);
  free(fmt);
  return result.length > 0 ? result : nil;
}

- (GXReportFormat)reportFormat {
  NSString *fmt = self.rawReportFormatString;
  if ([fmt isEqualToString:@"xml"]) {
    return GXReportFormatXML;
  }
  if ([fmt isEqualToString:@"json"]) {
    return GXReportFormatJSON;
  }
  return GXReportFormatNone;
}

- (BOOL)reportOutputIsDirectory {
  [self ensureBridgeInitialized];
  bool isDir = false;
  char *path = gx_gtest_copy_output_target_path(&isDir);
  if (path != NULL) {
    free(path);
  }
  return isDir ? YES : NO;
}

- (nullable NSString *)reportOutputPath {
  [self ensureBridgeInitialized];
  char *path = gx_gtest_copy_output_target_path(NULL);
  if (path == NULL) {
    return nil;
  }
  NSString *resolved = @(path);
  free(path);
  return resolved.length > 0 ? resolved : nil;
}

@end
