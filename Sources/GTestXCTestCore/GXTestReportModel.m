#import "GXTestReportModel.h"

#include <math.h>
#include <stdio.h>
#include <time.h>

NSString *GXFormatRFC3339UTCDate(NSDate *date) {
  NSTimeInterval interval = date ? [date timeIntervalSince1970] : 0.0;
  time_t seconds = (time_t)floor(interval);
  struct tm utcTime;
  if (gmtime_r(&seconds, &utcTime) == NULL) {
    return @"1970-01-01T00:00:00Z";
  }
  char buffer[32];
  snprintf(buffer,
           sizeof(buffer),
           "%04d-%02d-%02dT%02d:%02d:%02dZ",
           utcTime.tm_year + 1900,
           utcTime.tm_mon + 1,
           utcTime.tm_mday,
           utcTime.tm_hour,
           utcTime.tm_min,
           utcTime.tm_sec);
  return @(buffer);
}

static NSString *GXFormatMilliseconds(NSTimeInterval seconds, BOOL appendSuffix) {
  double clamped = (isfinite(seconds) && seconds > 0.0) ? seconds : 0.0;
  // Cap at 1e12 seconds (~31,700 years) so llround(clamped * 1000.0) can never overflow int64.
  if (clamped > 1e12) {
    clamped = 1e12;
  }
  long long millis = llround(clamped * 1000.0);
  if (millis <= 0) {
    return appendSuffix ? @"0s" : @"0";
  }
  long long whole = millis / 1000;
  long long frac = millis % 1000;
  return appendSuffix
             ? [NSString stringWithFormat:@"%lld.%03llds", whole, frac]
             : [NSString stringWithFormat:@"%lld.%03lld", whole, frac];
}

NSString *GXFormatXMLDuration(NSTimeInterval seconds) {
  return GXFormatMilliseconds(seconds, NO);
}

NSString *GXFormatJSONDuration(NSTimeInterval seconds) {
  return GXFormatMilliseconds(seconds, YES);
}

NSString *GXStringForXCTIssueType(NSInteger issueType) {
  switch (issueType) {
    case 0:
      return @"assertionFailure";
    case 1:
      return @"thrownError";
    case 2:
      return @"uncaughtException";
    case 3:
      return @"performanceRegression";
    case 4:
      return @"system";
    case 5:
      return @"unmatchedExpectedFailure";
    default:
      return @"unknown";
  }
}

#pragma mark - GXTestIssueRecord

@implementation GXTestIssueRecord

- (instancetype)initWithSummary:(NSString *)summary
                         detail:(nullable NSString *)detail
                           type:(NSString *)type
                       filePath:(nullable NSString *)filePath
                     lineNumber:(NSUInteger)lineNumber {
  self = [super init];
  if (self != nil) {
    _summary = [summary copy] ?: @"";
    _detail = (detail.length > 0) ? [detail copy] : _summary;
    _type = (type.length > 0) ? [type copy] : @"unknown";
    _filePath = (filePath.length > 0) ? [filePath copy] : nil;
    _lineNumber = lineNumber;
  }
  return self;
}

- (NSString *)formattedLocation {
  if (self.filePath.length == 0) {
    return @"unknown file";
  }
  if (self.lineNumber > 0) {
    return [NSString stringWithFormat:@"%@:%lu",
                                      self.filePath,
                                      (unsigned long)self.lineNumber];
  }
  return self.filePath;
}

@end

#pragma mark - GXTestCaseRecord

@implementation GXTestCaseRecord

- (instancetype)initWithSuiteName:(NSString *)suiteName
                         testName:(NSString *)testName
                           status:(GXTestCaseStatus)status
                           result:(GXTestCaseResult)result
                       isDisabled:(BOOL)isDisabled
                         duration:(NSTimeInterval)duration
                        startDate:(NSDate *)startDate
                         failures:(NSArray<GXTestIssueRecord *> *)failures
                      skipMessage:(nullable NSString *)skipMessage {
  self = [super init];
  if (self != nil) {
    _suiteName = [suiteName copy] ?: @"";
    _testName = [testName copy] ?: @"";
    _status = status;
    _result = result;
    _isDisabled = isDisabled;
    _duration = (isfinite(duration) && duration > 0.0) ? duration : 0.0;
    _startDate = startDate ?: [NSDate date];
    _failures = [failures copy] ?: @[];
    _skipMessage = [skipMessage copy];
  }
  return self;
}

- (BOOL)failed {
  return self.failures.count > 0;
}

- (BOOL)skipped {
  return self.result == GXTestCaseResultSkipped;
}

@end

#pragma mark - GXTestSuiteRecord

@implementation GXTestSuiteRecord

- (instancetype)initWithName:(NSString *)name
                   testCases:(NSArray<GXTestCaseRecord *> *)testCases
                   startDate:(NSDate *)startDate
                    duration:(NSTimeInterval)duration {
  self = [super init];
  if (self != nil) {
    _name = [name copy] ?: @"";
    _testCases = [testCases copy] ?: @[];
    _startDate = startDate ?: [NSDate date];
    _duration = (isfinite(duration) && duration > 0.0) ? duration : 0.0;
    NSUInteger failures = 0;
    NSUInteger disabled = 0;
    NSUInteger skipped = 0;
    for (GXTestCaseRecord *tc in _testCases) {
      if (tc.failed) {
        failures++;
      }
      if (tc.isDisabled) {
        disabled++;
      }
      if (tc.skipped) {
        skipped++;
      }
    }
    _totalTestCount = _testCases.count;
    _failureCount = failures;
    _disabledCount = disabled;
    _skippedCount = skipped;
    _errorCount = 0;
  }
  return self;
}

@end

#pragma mark - GXTestReport

@implementation GXTestReport

- (instancetype)initWithName:(NSString *)name
                  testSuites:(NSArray<GXTestSuiteRecord *> *)testSuites
                   startDate:(NSDate *)startDate
                    duration:(NSTimeInterval)duration {
  self = [super init];
  if (self != nil) {
    _name = (name.length > 0) ? [name copy] : @"AllTests";
    _testSuites = [testSuites copy] ?: @[];
    _startDate = startDate ?: [NSDate date];
    _duration = (isfinite(duration) && duration > 0.0) ? duration : 0.0;
    NSUInteger total = 0;
    NSUInteger failures = 0;
    NSUInteger disabled = 0;
    NSUInteger skipped = 0;
    for (GXTestSuiteRecord *suite in _testSuites) {
      total += suite.totalTestCount;
      failures += suite.failureCount;
      disabled += suite.disabledCount;
      skipped += suite.skippedCount;
    }
    _totalTestCount = total;
    _failureCount = failures;
    _disabledCount = disabled;
    _skippedCount = skipped;
    _errorCount = 0;
  }
  return self;
}

@end

#pragma mark - Internal Mutable Builder Types

@interface GXMutableInFlightTestCase : NSObject
@property(nonatomic, copy) NSString *suiteName;
@property(nonatomic, copy) NSString *testName;
@property(nonatomic) BOOL isDisabled;
@property(nonatomic, strong) NSDate *startDate;
@property(nonatomic) CFAbsoluteTime startMonotonic;
@property(nonatomic, strong) NSMutableArray<GXTestIssueRecord *> *issues;
@end

@implementation GXMutableInFlightTestCase
- (instancetype)initWithSuiteName:(NSString *)suiteName
                         testName:(NSString *)testName
                       isDisabled:(BOOL)isDisabled
                        startDate:(NSDate *)startDate {
  self = [super init];
  if (self != nil) {
    _suiteName = [suiteName copy] ?: @"";
    _testName = [testName copy] ?: @"";
    _isDisabled = isDisabled;
    _startDate = startDate ?: [NSDate date];
    _startMonotonic = [NSProcessInfo processInfo].systemUptime;
    _issues = [NSMutableArray array];
  }
  return self;
}
@end

@interface GXMutableSuiteAccumulator : NSObject
@property(nonatomic, copy) NSString *name;
@property(nonatomic, strong, nullable) NSDate *startDate;
@property(nonatomic) BOOL hasExplicitDuration;
@property(nonatomic) NSTimeInterval explicitDuration;
@property(nonatomic, strong) NSMutableArray<GXTestCaseRecord *> *completedTests;
@property(nonatomic, strong) NSMutableSet<NSString *> *executedTestNames;
@property(nonatomic, strong) NSMutableArray<NSString *> *suppressedTestNames;
@property(nonatomic, strong) NSMutableSet<NSString *> *suppressedTestNameSet;
@property(nonatomic, strong) NSMutableArray<GXTestIssueRecord *> *suiteIssues;
@end

@implementation GXMutableSuiteAccumulator
- (instancetype)initWithName:(NSString *)name {
  self = [super init];
  if (self != nil) {
    _name = [name copy] ?: @"";
    _completedTests = [NSMutableArray array];
    _executedTestNames = [NSMutableSet set];
    _suppressedTestNames = [NSMutableArray array];
    _suppressedTestNameSet = [NSMutableSet set];
    _suiteIssues = [NSMutableArray array];
  }
  return self;
}
@end

#pragma mark - GXTestReportBuilder

@interface GXTestReportBuilder ()
@property(nonatomic, strong, readonly) NSRecursiveLock *lock;
@property(nonatomic, strong, nullable) NSDate *runStartDate;
@property(nonatomic) BOOL hasRunStartMonotonic;
@property(nonatomic) CFAbsoluteTime runStartMonotonic;
@property(nonatomic, strong) NSMutableArray<NSString *> *suiteOrder;
@property(nonatomic, strong) NSMutableDictionary<NSString *, GXMutableSuiteAccumulator *> *suitesByName;
@property(nonatomic, strong) NSMapTable<id, GXMutableInFlightTestCase *> *inFlightByKey;
@end

@implementation GXTestReportBuilder

- (instancetype)init {
  self = [super init];
  if (self != nil) {
    _lock = [[NSRecursiveLock alloc] init];
    _suiteOrder = [NSMutableArray array];
    _suitesByName = [NSMutableDictionary dictionary];
    _inFlightByKey =
        [NSMapTable mapTableWithKeyOptions:(NSPointerFunctionsWeakMemory |
                                            NSPointerFunctionsObjectPointerPersonality)
                              valueOptions:NSPointerFunctionsStrongMemory];
  }
  return self;
}

- (GXMutableSuiteAccumulator *)suiteAccumulatorLockedForName:(NSString *)suiteName {
  NSString *canonical = (suiteName.length > 0) ? suiteName : @"UnknownSuite";
  GXMutableSuiteAccumulator *acc = self.suitesByName[canonical];
  if (acc == nil) {
    acc = [[GXMutableSuiteAccumulator alloc] initWithName:canonical];
    self.suitesByName[canonical] = acc;
    [self.suiteOrder addObject:canonical];
  }
  return acc;
}

- (void)ensureRunStartedLockedWithDate:(nullable NSDate *)startDate {
  if (self.runStartDate == nil) {
    self.runStartDate = startDate ?: [NSDate date];
  }
  if (!self.hasRunStartMonotonic) {
    self.runStartMonotonic = [NSProcessInfo processInfo].systemUptime;
    self.hasRunStartMonotonic = YES;
  }
}

- (void)beginRunWithStartDate:(nullable NSDate *)startDate {
  [self.lock lock];
  @try {
    [self ensureRunStartedLockedWithDate:startDate];
  } @finally {
    [self.lock unlock];
  }
}

- (void)beginTestCaseForKey:(id)key
                  suiteName:(NSString *)suiteName
                   testName:(NSString *)testName
                 isDisabled:(BOOL)isDisabled
                  startDate:(nullable NSDate *)startDate {
  if (key == nil) {
    return;
  }
  [self.lock lock];
  @try {
    NSDate *effectiveStart = startDate ?: [NSDate date];
    [self ensureRunStartedLockedWithDate:effectiveStart];
    GXMutableSuiteAccumulator *suite = [self suiteAccumulatorLockedForName:suiteName];
    if (suite.startDate == nil) {
      suite.startDate = effectiveStart;
    }
    GXMutableInFlightTestCase *inFlight =
        [[GXMutableInFlightTestCase alloc] initWithSuiteName:suite.name
                                                    testName:testName
                                                  isDisabled:isDisabled
                                                   startDate:effectiveStart];
    [self.inFlightByKey setObject:inFlight forKey:key];
  } @finally {
    [self.lock unlock];
  }
}

- (void)recordIssue:(GXTestIssueRecord *)issue
     forTestCaseKey:(id)key
          suiteName:(NSString *)suiteName
           testName:(NSString *)testName
         isDisabled:(BOOL)isDisabled {
  if (issue == nil || key == nil) {
    return;
  }
  [self.lock lock];
  @try {
    [self ensureRunStartedLockedWithDate:nil];
    GXMutableInFlightTestCase *inFlight = [self.inFlightByKey objectForKey:key];
    if (inFlight == nil) {
      GXMutableSuiteAccumulator *suite = [self suiteAccumulatorLockedForName:suiteName];
      NSDate *now = [NSDate date];
      if (suite.startDate == nil) {
        suite.startDate = now;
      }
      inFlight = [[GXMutableInFlightTestCase alloc] initWithSuiteName:suite.name
                                                             testName:testName
                                                           isDisabled:isDisabled
                                                            startDate:now];
      [self.inFlightByKey setObject:inFlight forKey:key];
    }
    [inFlight.issues addObject:issue];
  } @finally {
    [self.lock unlock];
  }
}

- (void)finishTestCaseForKey:(id)key
                   suiteName:(NSString *)suiteName
                    testName:(NSString *)testName
                  isDisabled:(BOOL)isDisabled
                    duration:(NSTimeInterval)duration
                     skipped:(BOOL)skipped
                 skipMessage:(nullable NSString *)skipMessage {
  if (key == nil) {
    return;
  }
  [self.lock lock];
  @try {
    [self ensureRunStartedLockedWithDate:nil];
    GXMutableInFlightTestCase *inFlight = [self.inFlightByKey objectForKey:key];
    [self.inFlightByKey removeObjectForKey:key];

    NSString *resolvedSuite = inFlight ? inFlight.suiteName : suiteName;
    NSString *resolvedTest = inFlight ? inFlight.testName : testName;
    BOOL resolvedDisabled = inFlight ? inFlight.isDisabled : isDisabled;
    NSDate *resolvedStart = inFlight ? inFlight.startDate : [NSDate date];
    NSArray<GXTestIssueRecord *> *issues = inFlight ? [inFlight.issues copy] : @[];

    NSTimeInterval resolvedDuration = duration;
    if (!isfinite(resolvedDuration) || resolvedDuration < 0.0) {
      if (inFlight != nil) {
        resolvedDuration =
            MAX(0.0, [NSProcessInfo processInfo].systemUptime - inFlight.startMonotonic);
      } else {
        resolvedDuration = 0.0;
      }
    }

    // Match upstream GoogleTest TestResult::Skipped() invariant (!Failed()):
    // failures always take precedence over skips so a test is never double-counted.
    BOOL effectiveSkipped = skipped && (issues.count == 0);
    GXTestCaseResult result =
        effectiveSkipped ? GXTestCaseResultSkipped : GXTestCaseResultCompleted;
    NSString *resolvedSkipMsg =
        effectiveSkipped ? (skipMessage.length > 0 ? skipMessage : @"Test skipped") : nil;

    GXMutableSuiteAccumulator *suite = [self suiteAccumulatorLockedForName:resolvedSuite];
    if (suite.startDate == nil) {
      suite.startDate = resolvedStart;
    }

    GXTestCaseRecord *record =
        [[GXTestCaseRecord alloc] initWithSuiteName:suite.name
                                           testName:resolvedTest
                                             status:GXTestCaseStatusRun
                                             result:result
                                         isDisabled:resolvedDisabled
                                           duration:resolvedDuration
                                          startDate:resolvedStart
                                           failures:issues
                                        skipMessage:resolvedSkipMsg];
    [suite.completedTests addObject:record];
    [suite.executedTestNames addObject:resolvedTest];
  } @finally {
    [self.lock unlock];
  }
}

- (void)recordSuiteIssue:(GXTestIssueRecord *)issue forSuiteName:(NSString *)suiteName {
  if (issue == nil) {
    return;
  }
  [self.lock lock];
  @try {
    [self ensureRunStartedLockedWithDate:nil];
    GXMutableSuiteAccumulator *suite = [self suiteAccumulatorLockedForName:suiteName];
    if (suite.startDate == nil) {
      suite.startDate = [NSDate date];
    }
    [suite.suiteIssues addObject:issue];
  } @finally {
    [self.lock unlock];
  }
}

- (void)recordSuiteDuration:(NSTimeInterval)duration
                  startDate:(nullable NSDate *)startDate
               forSuiteName:(NSString *)suiteName {
  if (suiteName.length == 0) {
    return;
  }
  [self.lock lock];
  @try {
    GXMutableSuiteAccumulator *suite = self.suitesByName[suiteName];
    if (suite == nil) {
      return;
    }
    if (startDate != nil && suite.startDate == nil) {
      suite.startDate = startDate;
    }
    if (isfinite(duration) && duration >= 0.0) {
      suite.explicitDuration = duration;
      suite.hasExplicitDuration = YES;
    }
  } @finally {
    [self.lock unlock];
  }
}

- (void)addSuppressedDisabledTestWithSuiteName:(NSString *)suiteName
                                      testName:(NSString *)testName {
  if (suiteName.length == 0 || testName.length == 0) {
    return;
  }
  [self.lock lock];
  @try {
    [self ensureRunStartedLockedWithDate:nil];
    GXMutableSuiteAccumulator *suite = [self suiteAccumulatorLockedForName:suiteName];
    if (![suite.suppressedTestNameSet containsObject:testName]) {
      [suite.suppressedTestNameSet addObject:testName];
      [suite.suppressedTestNames addObject:[testName copy]];
    }
  } @finally {
    [self.lock unlock];
  }
}

- (GXTestReport *)buildReportWithEndDate:(nullable NSDate *)endDate {
  [self.lock lock];
  @try {
    NSDate *effectiveEnd = endDate ?: [NSDate date];
    NSDate *effectiveStart = self.runStartDate ?: effectiveEnd;

    // Flush any orphaned in-flight test cases (e.g. late async issues recorded
    // after testCaseDidFinish: or a test case that aborted before DidFinish)
    // so failure issues are never silently dropped.
    NSMutableArray<GXMutableInFlightTestCase *> *orphans = [NSMutableArray array];
    for (id key in self.inFlightByKey) {
      GXMutableInFlightTestCase *inFlight = [self.inFlightByKey objectForKey:key];
      if (inFlight != nil && inFlight.issues.count > 0) {
        [orphans addObject:inFlight];
      }
    }
    [self.inFlightByKey removeAllObjects];

    for (GXMutableInFlightTestCase *orphan in orphans) {
      GXMutableSuiteAccumulator *acc = [self suiteAccumulatorLockedForName:orphan.suiteName];
      if (acc.startDate == nil) {
        acc.startDate = orphan.startDate;
      }
      BOOL mergedIntoCompleted = NO;
      for (NSInteger idx = (NSInteger)acc.completedTests.count - 1; idx >= 0; idx--) {
        GXTestCaseRecord *existing = acc.completedTests[(NSUInteger)idx];
        if ([existing.testName isEqualToString:orphan.testName]) {
          NSMutableArray<GXTestIssueRecord *> *combined =
              [NSMutableArray arrayWithArray:existing.failures];
          [combined addObjectsFromArray:orphan.issues];
          GXTestCaseRecord *updated =
              [[GXTestCaseRecord alloc] initWithSuiteName:existing.suiteName
                                                 testName:existing.testName
                                                   status:existing.status
                                                   result:GXTestCaseResultCompleted
                                               isDisabled:existing.isDisabled
                                                 duration:existing.duration
                                                startDate:existing.startDate
                                                 failures:combined
                                              skipMessage:nil];
          acc.completedTests[(NSUInteger)idx] = updated;
          mergedIntoCompleted = YES;
          break;
        }
      }
      if (!mergedIntoCompleted) {
        NSTimeInterval elapsed =
            MAX(0.0, [NSProcessInfo processInfo].systemUptime - orphan.startMonotonic);
        GXTestCaseRecord *record =
            [[GXTestCaseRecord alloc] initWithSuiteName:acc.name
                                               testName:orphan.testName
                                                 status:GXTestCaseStatusRun
                                                 result:GXTestCaseResultCompleted
                                             isDisabled:orphan.isDisabled
                                               duration:elapsed
                                              startDate:orphan.startDate
                                               failures:orphan.issues
                                            skipMessage:nil];
        [acc.completedTests addObject:record];
        [acc.executedTestNames addObject:orphan.testName];
      }
    }

    NSMutableArray<GXTestSuiteRecord *> *suiteRecords =
        [NSMutableArray arrayWithCapacity:self.suiteOrder.count];
    NSTimeInterval summedSuiteDurations = 0.0;

    for (NSString *suiteName in self.suiteOrder) {
      GXMutableSuiteAccumulator *acc = self.suitesByName[suiteName];
      if (acc == nil) {
        continue;
      }

      NSDate *suiteStart = acc.startDate ?: effectiveStart;
      NSMutableArray<GXTestCaseRecord *> *cases =
          [NSMutableArray arrayWithArray:acc.completedTests];

      // Append suppressed DISABLED_ tests that did not execute.
      for (NSString *suppressedName in acc.suppressedTestNames) {
        if ([acc.executedTestNames containsObject:suppressedName]) {
          continue;
        }
        GXTestCaseRecord *suppressedRecord =
            [[GXTestCaseRecord alloc] initWithSuiteName:acc.name
                                               testName:suppressedName
                                                 status:GXTestCaseStatusNotRun
                                                 result:GXTestCaseResultSuppressed
                                             isDisabled:YES
                                               duration:0.0
                                              startDate:suiteStart
                                               failures:@[]
                                            skipMessage:nil];
        [cases addObject:suppressedRecord];
      }

      // If the suite itself recorded +setUp / +tearDown issues, emit a synthetic
      // test case entry matching GoogleTest's suite-level ad-hoc failure behavior.
      if (acc.suiteIssues.count > 0) {
        GXTestCaseRecord *suiteFailureRecord =
            [[GXTestCaseRecord alloc] initWithSuiteName:acc.name
                                               testName:@"setUp/tearDown"
                                                 status:GXTestCaseStatusRun
                                                 result:GXTestCaseResultCompleted
                                             isDisabled:NO
                                               duration:0.0
                                              startDate:suiteStart
                                               failures:acc.suiteIssues
                                            skipMessage:nil];
        [cases addObject:suiteFailureRecord];
      }

      if (cases.count == 0) {
        continue;
      }

      NSTimeInterval suiteDuration = 0.0;
      if (acc.hasExplicitDuration) {
        suiteDuration = acc.explicitDuration;
      } else {
        for (GXTestCaseRecord *tc in cases) {
          suiteDuration += tc.duration;
        }
      }
      summedSuiteDurations += suiteDuration;

      GXTestSuiteRecord *suiteRecord =
          [[GXTestSuiteRecord alloc] initWithName:acc.name
                                        testCases:cases
                                        startDate:suiteStart
                                         duration:suiteDuration];
      [suiteRecords addObject:suiteRecord];
    }

    NSTimeInterval totalDuration = 0.0;
    if (endDate != nil && self.runStartDate != nil) {
      totalDuration = MAX(0.0, [effectiveEnd timeIntervalSinceDate:effectiveStart]);
    } else if (self.hasRunStartMonotonic) {
      totalDuration =
          MAX(0.0, [NSProcessInfo processInfo].systemUptime - self.runStartMonotonic);
    }
    if (totalDuration < summedSuiteDurations) {
      totalDuration = summedSuiteDurations;
    }

    return [[GXTestReport alloc] initWithName:@"AllTests"
                                   testSuites:suiteRecords
                                    startDate:effectiveStart
                                     duration:totalDuration];
  } @finally {
    [self.lock unlock];
  }
}

- (void)reset {
  [self.lock lock];
  @try {
    self.runStartDate = nil;
    self.hasRunStartMonotonic = NO;
    self.runStartMonotonic = 0.0;
    [self.suiteOrder removeAllObjects];
    [self.suitesByName removeAllObjects];
    [self.inFlightByKey removeAllObjects];
  } @finally {
    [self.lock unlock];
  }
}

@end
