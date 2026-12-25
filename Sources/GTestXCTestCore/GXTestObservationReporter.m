#import "GXTestObservationReporter.h"
#import "GXJsonReportWriter.h"
#import "GXReportFilePublisher.h"
#import "GXXUnitReportWriter.h"

#import <objc/message.h>
#import <objc/runtime.h>
#include <stdio.h>

static id _Nullable GXSafeObjectMsgSend(id _Nullable target, NSString *selectorName) {
  if (target == nil) {
    return nil;
  }
  SEL sel = NSSelectorFromString(selectorName);
  if (![target respondsToSelector:sel]) {
    return nil;
  }
  return ((id (*)(id, SEL))objc_msgSend)(target, sel);
}

static BOOL GXSafeBoolMsgSend(id _Nullable target, NSString *selectorName, BOOL defaultValue) {
  if (target == nil) {
    return defaultValue;
  }
  SEL sel = NSSelectorFromString(selectorName);
  if (![target respondsToSelector:sel]) {
    return defaultValue;
  }
  return ((BOOL (*)(id, SEL))objc_msgSend)(target, sel);
}

static NSInteger GXSafeIntegerMsgSend(id _Nullable target,
                                      NSString *selectorName,
                                      NSInteger defaultValue) {
  if (target == nil) {
    return defaultValue;
  }
  SEL sel = NSSelectorFromString(selectorName);
  if (![target respondsToSelector:sel]) {
    return defaultValue;
  }
  return ((NSInteger (*)(id, SEL))objc_msgSend)(target, sel);
}

static NSTimeInterval GXSafeDoubleMsgSend(id _Nullable target,
                                          NSString *selectorName,
                                          NSTimeInterval defaultValue) {
  if (target == nil) {
    return defaultValue;
  }
  SEL sel = NSSelectorFromString(selectorName);
  if (![target respondsToSelector:sel]) {
    return defaultValue;
  }
  return ((NSTimeInterval (*)(id, SEL))objc_msgSend)(target, sel);
}

static NSString * _Nullable GXSafeStringProperty(id _Nullable target, NSString *selectorName) {
  id val = GXSafeObjectMsgSend(target, selectorName);
  return [val isKindOfClass:[NSString class]] ? (NSString *)val : nil;
}

static NSDate * _Nullable GXSafeDateProperty(id _Nullable target, NSString *selectorName) {
  id val = GXSafeObjectMsgSend(target, selectorName);
  return [val isKindOfClass:[NSDate class]] ? (NSDate *)val : nil;
}

/// Extracts an immutable GXTestIssueRecord from a runtime XCTIssue object.
/// Returns nil if the issue is a non-failure (e.g. XCTIssueSeverityWarning).
static GXTestIssueRecord * _Nullable GXExtractIssueRecord(id _Nullable issue) {
  if (issue == nil) {
    return nil;
  }

  // Xcode 26+ introduces warning-severity XCTIssues with isFailure == NO.
  // Older Xcode/OS versions lack -isFailure and treat every recorded XCTIssue as a failure.
  if (!GXSafeBoolMsgSend(issue, @"isFailure", YES)) {
    return nil;
  }

  NSInteger rawType = GXSafeIntegerMsgSend(issue, @"type", -1);
  NSString *typeStr = GXStringForXCTIssueType(rawType);

  NSString *compact = GXSafeStringProperty(issue, @"compactDescription") ?: @"Test failure";
  NSString *detailed = GXSafeStringProperty(issue, @"detailedDescription");

  NSString *filePath = nil;
  NSUInteger lineNumber = 0;
  id sourceContext = GXSafeObjectMsgSend(issue, @"sourceCodeContext");
  id location = GXSafeObjectMsgSend(sourceContext, @"location");
  if (location != nil) {
    id fileURL = GXSafeObjectMsgSend(location, @"fileURL");
    if ([fileURL isKindOfClass:[NSURL class]]) {
      filePath = ((NSURL *)fileURL).path;
    } else if ([fileURL isKindOfClass:[NSString class]]) {
      filePath = (NSString *)fileURL;
    }
    NSInteger rawLine = GXSafeIntegerMsgSend(location, @"lineNumber", 0);
    if (rawLine > 0) {
      lineNumber = (NSUInteger)rawLine;
    }
  }

  return [[GXTestIssueRecord alloc] initWithSummary:compact
                                             detail:detailed
                                               type:typeStr
                                           filePath:filePath
                                         lineNumber:lineNumber];
}

@interface GXTestObservationReporter ()
@property(nonatomic, strong, readonly) id<GXReportPolicy> policy;
@property(nonatomic, copy, readonly, nullable) GXSuppressedTestsProvider suppressedProvider;
@property(nonatomic, copy, readonly, nullable) GXDidFinishRunHandler didFinishRunHandler;
@property(nonatomic, strong, readonly) NSRecursiveLock *lock;
@property(nonatomic, strong, readonly) GXTestReportBuilder *builder;
@property(nonatomic, strong, readonly) NSMapTable<id, NSString *> *canonicalSuiteByObject;
@property(nonatomic, strong, readonly) NSMutableDictionary<NSString *, NSMutableSet<NSString *> *> *canonicalSuitesByShortName;
@property(nonatomic, copy, nullable) NSString *bundleExecutableName;
@property(nonatomic, weak, nullable) id outermostSuite;
@property(nonatomic, copy, nullable, readwrite) NSString *lastWrittenReportPath;
@property(nonatomic, strong, nullable, readwrite) GXTestReport *lastBuiltReport;
@end

@implementation GXTestObservationReporter {
  BOOL _bundleActive;
  BOOL _hasFlushedCurrentRun;
  BOOL _warnedUnsupportedFormat;
  NSInteger _suiteDepth;
}

- (instancetype)initWithPolicy:(id<GXReportPolicy>)policy
            suppressedProvider:(nullable GXSuppressedTestsProvider)suppressedProvider {
  return [self initWithPolicy:policy
           suppressedProvider:suppressedProvider
          didFinishRunHandler:nil];
}

- (instancetype)initWithPolicy:(id<GXReportPolicy>)policy
            suppressedProvider:(nullable GXSuppressedTestsProvider)suppressedProvider
          didFinishRunHandler:(nullable GXDidFinishRunHandler)didFinishRunHandler {
  self = [super init];
  if (self != nil) {
    _policy = policy;
    _suppressedProvider = [suppressedProvider copy];
    _didFinishRunHandler = [didFinishRunHandler copy];
    _lock = [[NSRecursiveLock alloc] init];
    _builder = [[GXTestReportBuilder alloc] init];
    _canonicalSuiteByObject =
        [NSMapTable mapTableWithKeyOptions:(NSPointerFunctionsWeakMemory |
                                            NSPointerFunctionsObjectPointerPersonality)
                              valueOptions:NSPointerFunctionsStrongMemory];
    _canonicalSuitesByShortName = [NSMutableDictionary dictionary];
  }
  return self;
}

- (nullable NSString *)lastWrittenReportPath {
  [self.lock lock];
  @try {
    return _lastWrittenReportPath;
  } @finally {
    [self.lock unlock];
  }
}

- (nullable GXTestReport *)lastBuiltReport {
  [self.lock lock];
  @try {
    return _lastBuiltReport;
  } @finally {
    [self.lock unlock];
  }
}

- (BOOL)isReportingEnabledLocked {
  GXReportFormat format = self.policy.reportFormat;
  if (format != GXReportFormatNone) {
    return YES;
  }
  NSString *rawFormat = self.policy.rawReportFormatString;
  if (rawFormat.length > 0 && !_warnedUnsupportedFormat) {
    _warnedUnsupportedFormat = YES;
    fprintf(stderr,
            "[GTestXCTest] Unsupported --gtest_output format '%s' "
            "(supported: xml, json); skipping report generation.\n",
            rawFormat.UTF8String);
  }
  return NO;
}

- (void)registerCanonicalSuiteNameLocked:(NSString *)canonicalSuiteName {
  if (canonicalSuiteName.length == 0) {
    return;
  }
  NSMutableSet<NSString *> *exactSet = self.canonicalSuitesByShortName[canonicalSuiteName];
  if (exactSet == nil) {
    exactSet = [NSMutableSet set];
    self.canonicalSuitesByShortName[canonicalSuiteName] = exactSet;
  }
  [exactSet addObject:canonicalSuiteName];

  NSRange dot = [canonicalSuiteName rangeOfString:@"." options:NSBackwardsSearch];
  if (dot.location != NSNotFound && dot.location + 1 < canonicalSuiteName.length) {
    NSString *shortName = [canonicalSuiteName substringFromIndex:dot.location + 1];
    NSMutableSet<NSString *> *shortSet = self.canonicalSuitesByShortName[shortName];
    if (shortSet == nil) {
      shortSet = [NSMutableSet set];
      self.canonicalSuitesByShortName[shortName] = shortSet;
    }
    [shortSet addObject:canonicalSuiteName];
  }
}

/// Resolves the canonical (module-qualified for Swift) suite name for a runtime
/// XCTestSuite object. Prefers pointer-identity caching populated from the
/// suite's leaf test cases before +setUp runs so:
/// 1. Pre-test Swift +setUp failures map to "Module.Class" instead of "Class".
/// 2. Distinct Swift modules sharing a class name (ModA.MathTests vs ModB.MathTests)
///    never collide.
- (NSString *)canonicalSuiteNameLockedForSuite:(id)testSuite {
  if (testSuite != nil) {
    NSString *cached = [self.canonicalSuiteByObject objectForKey:testSuite];
    if (cached.length > 0) {
      return cached;
    }

    // Inspect leaf children directly (non-suite objects do not respond to -tests).
    id childrenObj = GXSafeObjectMsgSend(testSuite, @"tests");
    if ([childrenObj isKindOfClass:[NSArray class]]) {
      SEL testsSel = NSSelectorFromString(@"tests");
      for (id child in (NSArray *)childrenObj) {
        if (![child respondsToSelector:testsSel]) {
          GXParsedTestName *parsed = GXParseTestName(child);
          if (parsed.suiteName.length > 0) {
            [self.canonicalSuiteByObject setObject:parsed.suiteName forKey:testSuite];
            [self registerCanonicalSuiteNameLocked:parsed.suiteName];
            return parsed.suiteName;
          }
          break;
        }
      }
    }
  }

  NSString *rawName = GXSafeStringProperty(testSuite, @"name") ?: @"UnknownSuite";
  NSSet<NSString *> *candidates = self.canonicalSuitesByShortName[rawName];
  if (candidates.count == 1) {
    NSString *only = [candidates anyObject];
    if (only.length > 0) {
      return only;
    }
  }
  return rawName;
}

- (void)resetRunStateLockedWithStartDate:(NSDate *)startDate {
  [self.builder reset];
  [self.canonicalSuiteByObject removeAllObjects];
  [self.canonicalSuitesByShortName removeAllObjects];
  self.bundleExecutableName = nil;
  self.outermostSuite = nil;
  _hasFlushedCurrentRun = NO;
  [self.builder beginRunWithStartDate:startDate];
}

/// Snapshots the immutable report under self.lock and then performs serialization
/// and disk I/O outside self.lock so concurrent callbacks are never blocked on I/O.
- (void)flushReportReleasingLockWithClearBundleState:(BOOL)clearBundleState {
  GXReportFormat format = GXReportFormatNone;
  NSString *outputPath = nil;
  BOOL isDirectory = NO;
  NSString *executableName = nil;
  int32_t totalShards = -1;
  int32_t shardIndex = -1;
  BOOL verbose = NO;
  GXTestReport *report = nil;
  GXDidFinishRunHandler finishHandler = nil;

  [self.lock lock];
  @try {
    if (_hasFlushedCurrentRun) {
      if (clearBundleState) {
        _bundleActive = NO;
        self.outermostSuite = nil;
      }
      return;
    }
    _hasFlushedCurrentRun = YES;

    format = self.policy.reportFormat;
    outputPath = self.policy.reportOutputPath;
    if (format != GXReportFormatNone && outputPath.length > 0) {
      id rootForSuppressed = self.outermostSuite;
      if (self.suppressedProvider != nil) {
        NSArray<GXParsedTestName *> *suppressed = self.suppressedProvider(rootForSuppressed);
        for (GXParsedTestName *parsed in suppressed) {
          [self registerCanonicalSuiteNameLocked:parsed.suiteName];
          [self.builder addSuppressedDisabledTestWithSuiteName:parsed.suiteName
                                                      testName:parsed.testName];
        }
      }
      report = [self.builder buildReportWithEndDate:[NSDate date]];
      isDirectory = self.policy.reportOutputIsDirectory;
      executableName = [self.bundleExecutableName copy];
      verbose = self.policy.verboseLoggingEnabled;
      if (![self.policy shouldShardWithTotalShards:&totalShards shardIndex:&shardIndex]) {
        totalShards = -1;
        shardIndex = -1;
      }
    }

    if (clearBundleState) {
      _bundleActive = NO;
      finishHandler = self.didFinishRunHandler;
    }
    self.outermostSuite = nil;
  } @finally {
    [self.lock unlock];
  }

  // Clear bundle-scoped pruned disabled state once the bundle finishes.
  if (finishHandler != nil) {
    finishHandler();
  }

  if (report == nil || outputPath.length == 0) {
    return;
  }

  NSData *payload = nil;
  NSString *fileExt = nil;
  if (format == GXReportFormatXML) {
    payload = [GXXUnitReportWriter xmlDataForReport:report];
    fileExt = @"xml";
  } else if (format == GXReportFormatJSON) {
    payload = [GXJsonReportWriter jsonDataForReport:report];
    fileExt = @"json";
  } else {
    return;
  }

  NSError *publishError = nil;
  NSString *writtenPath =
      [GXReportFilePublisher publishData:payload
                                  toPath:outputPath
                             isDirectory:isDirectory
                           fileExtension:fileExt
                          executableName:executableName
                              shardIndex:shardIndex
                             totalShards:totalShards
                                   error:&publishError];

  [self.lock lock];
  @try {
    _lastBuiltReport = report;
    if (writtenPath != nil) {
      _lastWrittenReportPath = [writtenPath copy];
    }
  } @finally {
    [self.lock unlock];
  }

  if (writtenPath == nil) {
    fprintf(stderr,
            "[GTestXCTest] Failed to write %s report to '%s': %s\n",
            fileExt.UTF8String,
            outputPath.UTF8String,
            publishError.localizedDescription.UTF8String ?: "unknown error");
    return;
  }

  if (verbose) {
    fprintf(stderr,
            "[GTestXCTest] Wrote %s report (%lu tests, %lu failures, %lu disabled, %lu skipped) "
            "to '%s'\n",
            fileExt.UTF8String,
            (unsigned long)report.totalTestCount,
            (unsigned long)report.failureCount,
            (unsigned long)report.disabledCount,
            (unsigned long)report.skippedCount,
            writtenPath.UTF8String);
  }
}

#pragma mark - XCTestObservation Callbacks

- (void)testBundleWillStart:(id)testBundle {
  [self.lock lock];
  @try {
    if (![self isReportingEnabledLocked]) {
      return;
    }
    _bundleActive = YES;
    _suiteDepth = 0;
    [self resetRunStateLockedWithStartDate:[NSDate date]];

    id bundleURL = GXSafeObjectMsgSend(testBundle, @"bundleURL");
    if ([bundleURL isKindOfClass:[NSURL class]]) {
      NSString *stem =
          [[((NSURL *)bundleURL) lastPathComponent] stringByDeletingPathExtension];
      self.bundleExecutableName = stem.length > 0 ? stem : nil;
    } else {
      NSString *bundlePath = GXSafeStringProperty(testBundle, @"bundlePath");
      if (bundlePath.length > 0) {
        NSString *stem = [[bundlePath lastPathComponent] stringByDeletingPathExtension];
        self.bundleExecutableName = stem.length > 0 ? stem : nil;
      }
    }
  } @finally {
    [self.lock unlock];
  }
}

- (void)testBundleDidFinish:(id)testBundle {
  (void)testBundle;
  BOOL shouldFlush = NO;
  GXDidFinishRunHandler finishHandler = nil;
  [self.lock lock];
  @try {
    if ([self isReportingEnabledLocked]) {
      shouldFlush = YES;
    } else {
      _bundleActive = NO;
      self.outermostSuite = nil;
      finishHandler = self.didFinishRunHandler;
    }
  } @finally {
    [self.lock unlock];
  }

  if (shouldFlush) {
    [self flushReportReleasingLockWithClearBundleState:YES];
  } else if (finishHandler != nil) {
    finishHandler();
  }
}

- (void)testSuiteWillStart:(id)testSuite {
  [self.lock lock];
  @try {
    if (![self isReportingEnabledLocked]) {
      return;
    }
    if (!_bundleActive && _suiteDepth == 0) {
      [self resetRunStateLockedWithStartDate:[NSDate date]];
    }
    if (_suiteDepth == 0 && self.outermostSuite == nil) {
      self.outermostSuite = testSuite;
    }
    // Eagerly resolve canonical Swift module-qualified suite name before +setUp runs.
    (void)[self canonicalSuiteNameLockedForSuite:testSuite];
    _suiteDepth++;
  } @finally {
    [self.lock unlock];
  }
}

- (void)testSuite:(id)testSuite didRecordIssue:(id)issue {
  [self.lock lock];
  @try {
    if (![self isReportingEnabledLocked]) {
      return;
    }
    GXTestIssueRecord *record = GXExtractIssueRecord(issue);
    if (record == nil) {
      return;
    }
    NSString *suiteName = [self canonicalSuiteNameLockedForSuite:testSuite];
    [self.builder recordSuiteIssue:record forSuiteName:suiteName];
  } @finally {
    [self.lock unlock];
  }
}

- (void)testSuite:(id)testSuite didRecordExpectedFailure:(id)expectedFailure {
  // Expected failures are intentionally not recorded as failures in xUnit / JSON output.
  (void)testSuite;
  (void)expectedFailure;
}

- (void)testSuiteDidFinish:(id)testSuite {
  BOOL shouldFlushProgrammatic = NO;
  [self.lock lock];
  @try {
    if (![self isReportingEnabledLocked]) {
      return;
    }
    NSString *suiteName = [self canonicalSuiteNameLockedForSuite:testSuite];
    id testRun = GXSafeObjectMsgSend(testSuite, @"testRun");
    if (testRun != nil) {
      NSTimeInterval duration = GXSafeDoubleMsgSend(testRun, @"totalDuration", -1.0);
      NSDate *startDate = GXSafeDateProperty(testRun, @"startDate");
      if (duration >= 0.0) {
        [self.builder recordSuiteDuration:duration startDate:startDate forSuiteName:suiteName];
      }
    }

    if (_suiteDepth > 0) {
      _suiteDepth--;
    }
    if (!_bundleActive && _suiteDepth == 0) {
      shouldFlushProgrammatic = YES;
    }
  } @finally {
    [self.lock unlock];
  }

  if (shouldFlushProgrammatic) {
    [self flushReportReleasingLockWithClearBundleState:NO];
  }
}

- (void)testCaseWillStart:(id)testCase {
  [self.lock lock];
  @try {
    if (![self isReportingEnabledLocked]) {
      return;
    }
    GXParsedTestName *parsed = GXParseTestName(testCase);
    [self registerCanonicalSuiteNameLocked:parsed.suiteName];
    id testRun = GXSafeObjectMsgSend(testCase, @"testRun");
    NSDate *startDate = GXSafeDateProperty(testRun, @"startDate") ?: [NSDate date];
    [self.builder beginTestCaseForKey:testCase
                            suiteName:parsed.suiteName
                             testName:parsed.testName
                           isDisabled:parsed.isDisabled
                            startDate:startDate];
  } @finally {
    [self.lock unlock];
  }
}

- (void)testCase:(id)testCase didRecordIssue:(id)issue {
  [self.lock lock];
  @try {
    if (![self isReportingEnabledLocked]) {
      return;
    }
    GXTestIssueRecord *record = GXExtractIssueRecord(issue);
    if (record == nil) {
      return;
    }
    GXParsedTestName *parsed = GXParseTestName(testCase);
    [self registerCanonicalSuiteNameLocked:parsed.suiteName];
    [self.builder recordIssue:record
               forTestCaseKey:testCase
                    suiteName:parsed.suiteName
                     testName:parsed.testName
                   isDisabled:parsed.isDisabled];
  } @finally {
    [self.lock unlock];
  }
}

- (void)testCase:(id)testCase didRecordExpectedFailure:(id)expectedFailure {
  // Expected failures (XCTExpectFailure) are intentionally not failures.
  (void)testCase;
  (void)expectedFailure;
}

- (void)testCaseDidFinish:(id)testCase {
  [self.lock lock];
  @try {
    if (![self isReportingEnabledLocked]) {
      return;
    }
    GXParsedTestName *parsed = GXParseTestName(testCase);
    [self registerCanonicalSuiteNameLocked:parsed.suiteName];
    id testRun = GXSafeObjectMsgSend(testCase, @"testRun");
    NSTimeInterval duration = GXSafeDoubleMsgSend(testRun, @"totalDuration", -1.0);
    BOOL skipped = GXSafeBoolMsgSend(testRun, @"hasBeenSkipped", NO);
    [self.builder finishTestCaseForKey:testCase
                             suiteName:parsed.suiteName
                              testName:parsed.testName
                            isDisabled:parsed.isDisabled
                              duration:duration
                               skipped:skipped
                           skipMessage:nil];
  } @finally {
    [self.lock unlock];
  }
}

@end
