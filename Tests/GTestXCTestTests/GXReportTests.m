#import <XCTest/XCTest.h>
#import "GTestXCTestCore.h"
#import "GTestBridge.h"

#include <stdlib.h>

#pragma mark - Synthetic Doubles for Reporting Tests

@interface GXReportFakeLeaf : NSObject
@property(nonatomic, copy, readonly) NSString *name;
- (instancetype)initWithSuiteName:(NSString *)suiteName testName:(NSString *)testName;
@end

@implementation GXReportFakeLeaf
- (instancetype)initWithSuiteName:(NSString *)suiteName testName:(NSString *)testName {
  self = [super init];
  if (self != nil) {
    _name = [NSString stringWithFormat:@"-[%@ %@]", suiteName, testName];
  }
  return self;
}
@end

@interface GXReportFakeSuite : NSObject
@property(nonatomic, copy, readonly) NSString *name;
@property(nonatomic, strong, readonly) NSMutableArray *mutableTests;
@property(nonatomic, strong, nullable) id testRun;
- (instancetype)initWithName:(NSString *)name;
- (void)addTest:(id)test;
- (NSArray *)tests;
@end

@implementation GXReportFakeSuite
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
@end

@interface GXReportFakeFilterPolicy : NSObject <GXFilterPolicy>
@property(nonatomic) BOOL alsoRunDisabledTests;
@property(nonatomic) int32_t totalShards;
@property(nonatomic) int32_t shardIndex;
@property(nonatomic, copy, nullable) BOOL (^matcher)(NSString *suiteName, NSString *testName);
@end

@implementation GXReportFakeFilterPolicy
- (instancetype)init {
  self = [super init];
  if (self != nil) {
    _totalShards = -1;
    _shardIndex = -1;
  }
  return self;
}
- (BOOL)isDefaultFilter { return self.matcher == nil; }
- (BOOL)verboseLoggingEnabled { return NO; }
- (NSString *)filterDescription { return @"*"; }
- (BOOL)matchesTestWithSuiteName:(NSString *)suiteName testName:(NSString *)testName {
  return self.matcher ? self.matcher(suiteName, testName) : YES;
}
- (BOOL)shouldShardWithTotalShards:(int32_t *)outTotalShards shardIndex:(int32_t *)outShardIndex {
  if (self.totalShards > 1 && self.shardIndex >= 0 && self.shardIndex < self.totalShards) {
    if (outTotalShards) *outTotalShards = self.totalShards;
    if (outShardIndex) *outShardIndex = self.shardIndex;
    return YES;
  }
  if (outTotalShards) *outTotalShards = -1;
  if (outShardIndex) *outShardIndex = -1;
  return NO;
}
- (BOOL)shouldRunOnShardWithTotalShards:(int32_t)totalShards
                             shardIndex:(int32_t)shardIndex
                                 testID:(int32_t)testID {
  return gx_gtest_should_run_on_shard(totalShards, shardIndex, testID) ? YES : NO;
}
- (void)notifyShardProtocolAcknowledged {}
@end

@interface GXFakeReportPolicy : NSObject <GXReportPolicy>
@property(nonatomic) GXReportFormat reportFormat;
@property(nonatomic, copy, nullable) NSString *reportOutputPath;
@property(nonatomic) BOOL reportOutputIsDirectory;
@property(nonatomic, copy, nullable) NSString *rawReportFormatString;
@property(nonatomic) BOOL verboseLoggingEnabled;
@property(nonatomic) int32_t totalShards;
@property(nonatomic) int32_t shardIndex;
@end

@implementation GXFakeReportPolicy
- (instancetype)init {
  self = [super init];
  if (self != nil) {
    _totalShards = -1;
    _shardIndex = -1;
  }
  return self;
}
- (BOOL)shouldShardWithTotalShards:(int32_t *)outTotalShards shardIndex:(int32_t *)outShardIndex {
  if (self.totalShards > 1 && self.shardIndex >= 0 && self.shardIndex < self.totalShards) {
    if (outTotalShards) *outTotalShards = self.totalShards;
    if (outShardIndex) *outShardIndex = self.shardIndex;
    return YES;
  }
  if (outTotalShards) *outTotalShards = -1;
  if (outShardIndex) *outShardIndex = -1;
  return NO;
}
@end

@interface GXFakeSourceLocation : NSObject
@property(nonatomic, strong, nullable) NSURL *fileURL;
@property(nonatomic) NSInteger lineNumber;
@end
@implementation GXFakeSourceLocation
@end

@interface GXFakeSourceContext : NSObject
@property(nonatomic, strong, nullable) GXFakeSourceLocation *location;
@end
@implementation GXFakeSourceContext
@end

@interface GXFakeXCTIssue : NSObject
@property(nonatomic) NSInteger type;
@property(nonatomic) BOOL isFailure;
@property(nonatomic, copy) NSString *compactDescription;
@property(nonatomic, copy, nullable) NSString *detailedDescription;
@property(nonatomic, strong, nullable) GXFakeSourceContext *sourceCodeContext;
@end

@implementation GXFakeXCTIssue
- (instancetype)init {
  self = [super init];
  if (self != nil) {
    _isFailure = YES;
  }
  return self;
}
@end

@interface GXFakeTestRun : NSObject
@property(nonatomic, strong, nullable) NSDate *startDate;
@property(nonatomic) NSTimeInterval totalDuration;
@property(nonatomic) BOOL hasBeenSkipped;
@end
@implementation GXFakeTestRun
@end

@interface GXFakeObservableTestCase : NSObject
@property(nonatomic, copy) NSString *name;
@property(nonatomic, strong, nullable) GXFakeTestRun *testRun;
@end
@implementation GXFakeObservableTestCase
@end

@interface GXFakeBundle : NSObject
@property(nonatomic, strong) NSURL *bundleURL;
@end
@implementation GXFakeBundle
@end

#pragma mark - Minimal XML Verification Delegate

@interface GXXMLTreeNode : NSObject
@property(nonatomic, copy) NSString *elementName;
@property(nonatomic, copy) NSDictionary<NSString *, NSString *> *attributes;
@property(nonatomic, strong) NSMutableArray<GXXMLTreeNode *> *children;
@property(nonatomic, strong) NSMutableString *textContent;
@end

@implementation GXXMLTreeNode
- (instancetype)initWithName:(NSString *)name attributes:(NSDictionary<NSString *, NSString *> *)attrs {
  self = [super init];
  if (self != nil) {
    _elementName = [name copy];
    _attributes = [attrs copy] ?: @{};
    _children = [NSMutableArray array];
    _textContent = [NSMutableString string];
  }
  return self;
}
@end

@interface GXXMLDOMBuilder : NSObject <NSXMLParserDelegate>
@property(nonatomic, strong, nullable) GXXMLTreeNode *root;
@property(nonatomic, strong) NSMutableArray<GXXMLTreeNode *> *stack;
@end

@implementation GXXMLDOMBuilder
- (instancetype)init {
  self = [super init];
  if (self != nil) {
    _stack = [NSMutableArray array];
  }
  return self;
}
- (void)parser:(NSXMLParser *)parser
    didStartElement:(NSString *)elementName
       namespaceURI:(NSString *)namespaceURI
      qualifiedName:(NSString *)qName
         attributes:(NSDictionary<NSString *, NSString *> *)attributeDict {
  (void)parser; (void)namespaceURI; (void)qName;
  GXXMLTreeNode *node = [[GXXMLTreeNode alloc] initWithName:elementName attributes:attributeDict];
  if (self.stack.count > 0) {
    [self.stack.lastObject.children addObject:node];
  } else {
    self.root = node;
  }
  [self.stack addObject:node];
}
- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)string {
  (void)parser;
  [self.stack.lastObject.textContent appendString:string];
}
- (void)parser:(NSXMLParser *)parser foundCDATA:(NSData *)CDATABlock {
  (void)parser;
  NSString *text = [[NSString alloc] initWithData:CDATABlock encoding:NSUTF8StringEncoding];
  if (text != nil) {
    [self.stack.lastObject.textContent appendString:text];
  }
}
- (void)parser:(NSXMLParser *)parser
    didEndElement:(NSString *)elementName
     namespaceURI:(NSString *)namespaceURI
    qualifiedName:(NSString *)qName {
  (void)parser; (void)elementName; (void)namespaceURI; (void)qName;
  if (self.stack.count > 0) {
    [self.stack removeLastObject];
  }
}
@end

#pragma mark - Test Case

@interface GXReportTests : XCTestCase
@property(nonatomic, copy) NSString *tempDir;
@end

@implementation GXReportTests

- (void)setUp {
  [super setUp];
  self.tempDir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gx_report_tests_%@",
                                                                [NSUUID UUID].UUIDString]];
  [[NSFileManager defaultManager] createDirectoryAtPath:self.tempDir
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:nil];
}

- (void)tearDown {
  if (self.tempDir.length > 0) {
    [[NSFileManager defaultManager] removeItemAtPath:self.tempDir error:nil];
  }
  [super tearDown];
}

- (GXXMLTreeNode *)parseXMLData:(NSData *)data {
  NSXMLParser *parser = [[NSXMLParser alloc] initWithData:data];
  GXXMLDOMBuilder *builder = [[GXXMLDOMBuilder alloc] init];
  parser.delegate = builder;
  BOOL ok = [parser parse];
  XCTAssertTrue(ok, @"XML must parse strictly without errors: %@", parser.parserError);
  XCTAssertNil(parser.parserError);
  XCTAssertNotNil(builder.root);
  return builder.root;
}

- (NSDictionary *)parseJSONData:(NSData *)data {
  NSError *error = nil;
  id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:&error];
  XCTAssertNil(error, @"JSON must parse cleanly: %@", error);
  XCTAssertTrue([obj isKindOfClass:[NSDictionary class]]);
  return (NSDictionary *)obj;
}

#pragma mark - GXSuiteTreeCache Suppressed DISABLED_ Tracking

- (void)testSuiteTreeCacheSuppressedDisabledTestsRespectsFilterAndAlsoRunFlag {
  GXReportFakeFilterPolicy *policy = [[GXReportFakeFilterPolicy alloc] init];
  policy.matcher = ^BOOL(NSString *suiteName, NSString *testName) {
    return [suiteName hasPrefix:@"ModA."];
  };
  GXSuiteTreeCache *cache =
      [[GXSuiteTreeCache alloc] initWithPolicy:policy suiteClass:[GXReportFakeSuite class]];

  GXReportFakeSuite *root = [[GXReportFakeSuite alloc] initWithName:@"All tests"];
  GXReportFakeSuite *bundle = [[GXReportFakeSuite alloc] initWithName:@"AppTests.xctest"];
  GXReportFakeSuite *clsA = [[GXReportFakeSuite alloc] initWithName:@"TestsA"];
  GXReportFakeSuite *clsB = [[GXReportFakeSuite alloc] initWithName:@"TestsB"];

  id a1 = [[GXReportFakeLeaf alloc] initWithSuiteName:@"ModA.TestsA" testName:@"testActive"];
  id a2 = [[GXReportFakeLeaf alloc] initWithSuiteName:@"ModA.TestsA" testName:@"testDISABLED_One"];
  id a3 = [[GXReportFakeLeaf alloc] initWithSuiteName:@"ModA.DISABLED_Suite" testName:@"testTwo"];
  id b1 = [[GXReportFakeLeaf alloc] initWithSuiteName:@"ModB.TestsB" testName:@"testDISABLED_FilteredOut"];

  [clsA addTest:a1]; [cache recordParent:clsA forChild:a1];
  [clsA addTest:a2]; [cache recordParent:clsA forChild:a2];
  [clsA addTest:a3]; [cache recordParent:clsA forChild:a3];
  [clsB addTest:b1]; [cache recordParent:clsB forChild:b1];
  [bundle addTest:clsA]; [cache recordParent:bundle forChild:clsA];
  [bundle addTest:clsB]; [cache recordParent:bundle forChild:clsB];
  [root addTest:bundle]; [cache recordParent:root forChild:bundle];

  GXRawTestsProvider provider = ^NSArray *(id s) { return ((GXReportFakeSuite *)s).tests; };
  NSArray *selectedClsA = [cache filteredTestsForSuite:clsA rawTestsProvider:provider];
  XCTAssertEqual(selectedClsA.count, 1U);

  NSArray<GXParsedTestName *> *suppressed = [cache reportableSuppressedTestsForSuite:root];
  XCTAssertEqual(suppressed.count, 2U);
  NSSet<NSString *> *suppressedIDs = [NSSet setWithArray:@[
    [NSString stringWithFormat:@"%@.%@", suppressed[0].suiteName, suppressed[0].testName],
    [NSString stringWithFormat:@"%@.%@", suppressed[1].suiteName, suppressed[1].testName],
  ]];
  NSSet<NSString *> *expected = [NSSet setWithArray:@[
    @"ModA.TestsA.testDISABLED_One",
    @"ModA.DISABLED_Suite.testTwo",
  ]];
  XCTAssertEqualObjects(suppressedIDs, expected);

  // When alsoRunDisabledTests is enabled, nothing is suppressed.
  policy.alsoRunDisabledTests = YES;
  [cache invalidateAllCaches];
  NSArray *selectedWithDisabled = [cache filteredTestsForSuite:clsA rawTestsProvider:provider];
  XCTAssertEqual(selectedWithDisabled.count, 3U);
  XCTAssertEqual([cache reportableSuppressedTestsForSuite:root].count, 0U);
}

- (void)testSuiteTreeCacheSuppressedDisabledTestsPartitionAcrossShardsWithoutDuplicates {
  NSMutableArray<NSString *> *allSuppressedAcrossShards = [NSMutableArray array];
  NSMutableArray<NSString *> *allRunnableAcrossShards = [NSMutableArray array];

  for (int32_t shard = 0; shard < 3; shard++) {
    GXReportFakeFilterPolicy *policy = [[GXReportFakeFilterPolicy alloc] init];
    policy.totalShards = 3;
    policy.shardIndex = shard;
    GXSuiteTreeCache *cache =
        [[GXSuiteTreeCache alloc] initWithPolicy:policy suiteClass:[GXReportFakeSuite class]];

    GXReportFakeSuite *root = [[GXReportFakeSuite alloc] initWithName:@"All tests"];
    GXReportFakeSuite *bundle = [[GXReportFakeSuite alloc] initWithName:@"Bundle.xctest"];
    GXReportFakeSuite *cls = [[GXReportFakeSuite alloc] initWithName:@"MixTests"];

    NSArray<NSArray<NSString *> *> *specs = @[
      @[@"Mod.MixTests", @"testA"],
      @[@"Mod.MixTests", @"testDISABLED_1"],
      @[@"Mod.MixTests", @"testB"],
      @[@"Mod.MixTests", @"testDISABLED_2"],
      @[@"Mod.MixTests", @"testC"],
      @[@"Mod.DISABLED_Class", @"testD"],
    ];
    for (NSArray<NSString *> *pair in specs) {
      id leaf = [[GXReportFakeLeaf alloc] initWithSuiteName:pair[0] testName:pair[1]];
      [cls addTest:leaf];
      [cache recordParent:cls forChild:leaf];
    }
    [bundle addTest:cls]; [cache recordParent:bundle forChild:cls];
    [root addTest:bundle]; [cache recordParent:root forChild:bundle];

    GXRawTestsProvider provider = ^NSArray *(id s) { return ((GXReportFakeSuite *)s).tests; };
    NSArray *runnable = [cache filteredTestsForSuite:cls rawTestsProvider:provider];
    for (id leaf in runnable) {
      GXParsedTestName *p = GXParseTestName(leaf);
      [allRunnableAcrossShards addObject:[NSString stringWithFormat:@"%@.%@", p.suiteName, p.testName]];
    }
    for (GXParsedTestName *p in [cache reportableSuppressedTestsForSuite:root]) {
      [allSuppressedAcrossShards addObject:[NSString stringWithFormat:@"%@.%@", p.suiteName, p.testName]];
    }
  }

  XCTAssertEqual(allRunnableAcrossShards.count, 3U);
  XCTAssertEqual([NSSet setWithArray:allRunnableAcrossShards].count, 3U);
  XCTAssertEqual(allSuppressedAcrossShards.count, 3U);
  XCTAssertEqual([NSSet setWithArray:allSuppressedAcrossShards].count, 3U);
}

#pragma mark - XML & JSON Writer Tests

- (GXTestReport *)makeRichSampleReport {
  NSDate *fixedDate = [NSDate dateWithTimeIntervalSince1970:1766613900];  // 2025-12-24T22:05:00Z
  GXTestReportBuilder *builder = [[GXTestReportBuilder alloc] init];
  [builder beginRunWithStartDate:fixedDate];

  NSObject *keyPass = [[NSObject alloc] init];
  [builder beginTestCaseForKey:keyPass suiteName:@"Mod.MathTests" testName:@"testPass" isDisabled:NO startDate:fixedDate];
  [builder finishTestCaseForKey:keyPass suiteName:@"Mod.MathTests" testName:@"testPass" isDisabled:NO duration:0.012 skipped:NO skipMessage:nil];

  NSObject *keyFail = [[NSObject alloc] init];
  [builder beginTestCaseForKey:keyFail suiteName:@"Mod.MathTests" testName:@"testMultiFail" isDisabled:NO startDate:fixedDate];
  [builder recordIssue:[[GXTestIssueRecord alloc] initWithSummary:@"XCTAssertEqual failed: 1 != 2"
                                                           detail:@"Detailed assertion failure"
                                                             type:GXStringForXCTIssueType(0)
                                                         filePath:@"/repo/MathTests.swift"
                                                       lineNumber:42]
        forTestCaseKey:keyFail suiteName:@"Mod.MathTests" testName:@"testMultiFail" isDisabled:NO];
  [builder recordIssue:[[GXTestIssueRecord alloc] initWithSummary:@"Caught Swift error"
                                                           detail:@"MyError.boom"
                                                             type:GXStringForXCTIssueType(1)
                                                         filePath:@"/repo/MathTests.swift"
                                                       lineNumber:45]
        forTestCaseKey:keyFail suiteName:@"Mod.MathTests" testName:@"testMultiFail" isDisabled:NO];
  [builder finishTestCaseForKey:keyFail suiteName:@"Mod.MathTests" testName:@"testMultiFail" isDisabled:NO duration:0.025 skipped:NO skipMessage:nil];

  NSObject *keySkip = [[NSObject alloc] init];
  [builder beginTestCaseForKey:keySkip suiteName:@"Mod.MathTests" testName:@"testSkip" isDisabled:NO startDate:fixedDate];
  [builder finishTestCaseForKey:keySkip suiteName:@"Mod.MathTests" testName:@"testSkip" isDisabled:NO duration:0.001 skipped:YES skipMessage:@"Not supported on macOS"];

  [builder addSuppressedDisabledTestWithSuiteName:@"Mod.MathTests" testName:@"testDISABLED_Legacy"];
  [builder recordSuiteIssue:[[GXTestIssueRecord alloc] initWithSummary:@"+setUp failed"
                                                                detail:@"Database unavailable"
                                                                  type:GXStringForXCTIssueType(2)
                                                              filePath:@"/repo/SuiteSetup.m"
                                                            lineNumber:10]
               forSuiteName:@"LegacySuite"];

  return [builder buildReportWithEndDate:[fixedDate dateByAddingTimeInterval:0.100]];
}

- (void)testXMLWriterValidatesSchemaAndCountsWithNSXMLParser {
  GXTestReport *report = [self makeRichSampleReport];
  NSData *xmlData = [GXXUnitReportWriter xmlDataForReport:report];
  GXXMLTreeNode *root = [self parseXMLData:xmlData];

  XCTAssertEqualObjects(root.elementName, @"testsuites");
  XCTAssertEqualObjects(root.attributes[@"tests"], @"5");
  XCTAssertEqualObjects(root.attributes[@"failures"], @"2");
  XCTAssertEqualObjects(root.attributes[@"disabled"], @"1");
  XCTAssertEqualObjects(root.attributes[@"skipped"], @"1");
  XCTAssertEqualObjects(root.attributes[@"errors"], @"0");
  XCTAssertEqualObjects(root.attributes[@"name"], @"AllTests");
  XCTAssertEqualObjects(root.attributes[@"time"], @"0.100");
  XCTAssertEqual(root.children.count, 2U);

  GXXMLTreeNode *mathSuite = root.children[0];
  XCTAssertEqualObjects(mathSuite.attributes[@"name"], @"Mod.MathTests");
  XCTAssertEqualObjects(mathSuite.attributes[@"tests"], @"4");
  XCTAssertEqualObjects(mathSuite.attributes[@"failures"], @"1");
  XCTAssertEqualObjects(mathSuite.attributes[@"disabled"], @"1");
  XCTAssertEqualObjects(mathSuite.attributes[@"skipped"], @"1");
  XCTAssertEqual(mathSuite.children.count, 4U);

  // testMultiFail has 2 <failure> elements with XCTIssueType values.
  GXXMLTreeNode *failNode = mathSuite.children[1];
  XCTAssertEqualObjects(failNode.attributes[@"name"], @"testMultiFail");
  XCTAssertEqual(failNode.children.count, 2U);
  XCTAssertEqualObjects(failNode.children[0].attributes[@"type"], @"assertionFailure");
  XCTAssertTrue([failNode.children[0].textContent containsString:@"/repo/MathTests.swift:42"]);
  XCTAssertEqualObjects(failNode.children[1].attributes[@"type"], @"thrownError");

  // testSkip has <skipped>.
  GXXMLTreeNode *skipNode = mathSuite.children[2];
  XCTAssertEqualObjects(skipNode.attributes[@"result"], @"skipped");
  XCTAssertEqual(skipNode.children.count, 1U);
  XCTAssertEqualObjects(skipNode.children[0].elementName, @"skipped");
  XCTAssertEqualObjects(skipNode.children[0].attributes[@"message"], @"Not supported on macOS");

  // Suppressed DISABLED_ test matches upstream GoogleTest XML.
  GXXMLTreeNode *disabledNode = mathSuite.children[3];
  XCTAssertEqualObjects(disabledNode.attributes[@"name"], @"testDISABLED_Legacy");
  XCTAssertEqualObjects(disabledNode.attributes[@"status"], @"notrun");
  XCTAssertEqualObjects(disabledNode.attributes[@"result"], @"suppressed");
  XCTAssertEqualObjects(disabledNode.attributes[@"time"], @"0");

  // Suite-level failure emitted as synthetic setUp/tearDown test case.
  GXXMLTreeNode *legacySuite = root.children[1];
  XCTAssertEqualObjects(legacySuite.attributes[@"name"], @"LegacySuite");
  XCTAssertEqualObjects(legacySuite.children[0].attributes[@"name"], @"setUp/tearDown");
  XCTAssertEqualObjects(legacySuite.children[0].children[0].attributes[@"type"], @"uncaughtException");
}

- (void)testXMLAndJSONWritersSanitizeHostileCharacters {
  NSDate *fixedDate = [NSDate dateWithTimeIntervalSince1970:1766613900];
  NSString *hostile = [NSString stringWithFormat:@"A<B>&\"' ]]> \n\t\r %C%C%C Emoji 🎉",
                                                 (unichar)0x00,
                                                 (unichar)0x07,
                                                 (unichar)0x1B];

  GXTestIssueRecord *issue =
      [[GXTestIssueRecord alloc] initWithSummary:hostile
                                          detail:hostile
                                            type:@"assertionFailure"
                                        filePath:@"/tmp/a<b>&\"'.swift"
                                      lineNumber:7];
  GXTestCaseRecord *tc =
      [[GXTestCaseRecord alloc] initWithSuiteName:@"Mod.Hostile"
                                         testName:@"testEscape"
                                           status:GXTestCaseStatusRun
                                           result:GXTestCaseResultCompleted
                                       isDisabled:NO
                                         duration:0.005
                                        startDate:fixedDate
                                         failures:@[issue]
                                      skipMessage:nil];
  GXTestSuiteRecord *suite =
      [[GXTestSuiteRecord alloc] initWithName:@"Mod.Hostile"
                                    testCases:@[tc]
                                    startDate:fixedDate
                                     duration:0.005];
  GXTestReport *report =
      [[GXTestReport alloc] initWithName:@"AllTests"
                              testSuites:@[suite]
                               startDate:fixedDate
                                duration:0.005];

  // XML must parse cleanly via NSXMLParser, preserving ]]> and emoji while stripping control bytes.
  NSData *xmlData = [GXXUnitReportWriter xmlDataForReport:report];
  GXXMLTreeNode *xmlRoot = [self parseXMLData:xmlData];
  GXXMLTreeNode *failureNode = xmlRoot.children[0].children[0].children[0];
  XCTAssertTrue([failureNode.textContent containsString:@"]]>"]);
  XCTAssertTrue([failureNode.textContent containsString:@"Emoji 🎉"]);
  XCTAssertFalse([failureNode.textContent containsString:@"\x07"]);

  // JSON must parse cleanly via NSJSONSerialization.
  NSData *jsonData = [GXJsonReportWriter jsonDataForReport:report];
  NSDictionary *jsonRoot = [self parseJSONData:jsonData];
  NSArray *suites = jsonRoot[@"testsuites"];
  NSDictionary *tcDict = suites[0][@"testsuite"][0];
  NSDictionary *failDict = tcDict[@"failures"][0];
  XCTAssertTrue([failDict[@"failure"] containsString:@"Emoji 🎉"]);
  XCTAssertTrue([failDict[@"failure"] containsString:@"]]>"]);
}

- (void)testJSONWriterMatchesGoogleTestSchema {
  GXTestReport *report = [self makeRichSampleReport];
  NSData *jsonData = [GXJsonReportWriter jsonDataForReport:report];
  NSDictionary *root = [self parseJSONData:jsonData];

  XCTAssertEqualObjects(root[@"tests"], @5);
  XCTAssertEqualObjects(root[@"failures"], @2);
  XCTAssertEqualObjects(root[@"disabled"], @1);
  XCTAssertEqualObjects(root[@"errors"], @0);
  XCTAssertEqualObjects(root[@"name"], @"AllTests");
  XCTAssertEqualObjects(root[@"time"], @"0.100s");

  NSArray *suites = root[@"testsuites"];
  XCTAssertEqual(suites.count, 2U);
  NSDictionary *mathSuite = suites[0];
  XCTAssertEqualObjects(mathSuite[@"name"], @"Mod.MathTests");
  XCTAssertEqualObjects(mathSuite[@"tests"], @4);
  XCTAssertEqualObjects(mathSuite[@"disabled"], @1);

  NSArray *cases = mathSuite[@"testsuite"];
  XCTAssertEqualObjects(cases[0][@"status"], @"RUN");
  XCTAssertEqualObjects(cases[0][@"result"], @"COMPLETED");
  XCTAssertEqualObjects(cases[1][@"failures"][0][@"type"], @"assertionFailure");
  XCTAssertEqualObjects(cases[1][@"failures"][1][@"type"], @"thrownError");
  XCTAssertEqualObjects(cases[2][@"result"], @"SKIPPED");
  XCTAssertEqualObjects(cases[2][@"skipped"][0][@"message"], @"Not supported on macOS");
  XCTAssertEqualObjects(cases[3][@"status"], @"NOTRUN");
  XCTAssertEqualObjects(cases[3][@"result"], @"SUPPRESSED");
  XCTAssertEqualObjects(cases[3][@"time"], @"0s");
}

- (void)testEmptyReportSerializesToValidXMLAndJSON {
  NSDate *fixedDate = [NSDate dateWithTimeIntervalSince1970:1766613900];
  GXTestReport *empty =
      [[GXTestReport alloc] initWithName:@"AllTests" testSuites:@[] startDate:fixedDate duration:0.0];

  GXXMLTreeNode *xmlRoot = [self parseXMLData:[GXXUnitReportWriter xmlDataForReport:empty]];
  XCTAssertEqualObjects(xmlRoot.attributes[@"tests"], @"0");
  XCTAssertEqual(xmlRoot.children.count, 0U);

  NSDictionary *jsonRoot = [self parseJSONData:[GXJsonReportWriter jsonDataForReport:empty]];
  XCTAssertEqualObjects(jsonRoot[@"tests"], @0);
  XCTAssertEqual([(NSArray *)jsonRoot[@"testsuites"] count], 0U);
}

#pragma mark - GXReportFilePublisher Tests

- (void)testFilePublisherExplicitModeCreatesIntermediateDirsAndReplacesAtomically {
  NSString *nestedPath = [self.tempDir stringByAppendingPathComponent:@"nested/sub/report.xml"];
  NSData *v1 = [@"<testsuites tests=\"1\"/>" dataUsingEncoding:NSUTF8StringEncoding];
  NSError *error = nil;
  NSString *written1 = [GXReportFilePublisher publishData:v1
                                                   toPath:nestedPath
                                              isDirectory:NO
                                            fileExtension:@"xml"
                                           executableName:@"TestApp"
                                               shardIndex:-1
                                              totalShards:-1
                                                    error:&error];
  XCTAssertNil(error);
  XCTAssertEqualObjects(written1, nestedPath);
  XCTAssertEqualObjects([NSData dataWithContentsOfFile:nestedPath], v1);

  NSData *v2 = [@"<testsuites tests=\"2\"/>" dataUsingEncoding:NSUTF8StringEncoding];
  NSString *written2 = [GXReportFilePublisher publishData:v2
                                                   toPath:nestedPath
                                              isDirectory:NO
                                            fileExtension:@"xml"
                                           executableName:@"TestApp"
                                               shardIndex:-1
                                              totalShards:-1
                                                    error:&error];
  XCTAssertNil(error);
  XCTAssertEqualObjects(written2, nestedPath);
  XCTAssertEqualObjects([NSData dataWithContentsOfFile:nestedPath], v2);

  // Verify no leftover hidden temp files remain.
  NSArray<NSString *> *entries =
      [[NSFileManager defaultManager] contentsOfDirectoryAtPath:[nestedPath stringByDeletingLastPathComponent]
                                                          error:nil];
  XCTAssertEqualObjects(entries, @[@"report.xml"]);
}

- (void)testFilePublisherDirectoryModeConcurrentWorkersNeverCollide {
  NSString *outDir = [self.tempDir stringByAppendingPathComponent:@"parallel_reports"];
  const NSUInteger workers = 16;
  NSMutableArray *paths = [NSMutableArray arrayWithCapacity:workers];
  for (NSUInteger i = 0; i < workers; i++) {
    [paths addObject:[NSNull null]];
  }
  NSLock *arrayLock = [[NSLock alloc] init];
  dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);
  dispatch_group_t group = dispatch_group_create();

  for (NSUInteger i = 0; i < workers; i++) {
    dispatch_group_async(group, queue, ^{
      NSString *payloadStr = [NSString stringWithFormat:@"<testsuites name=\"worker_%lu\"/>",
                                                        (unsigned long)i];
      NSData *payload = [payloadStr dataUsingEncoding:NSUTF8StringEncoding];
      NSError *err = nil;
      NSString *written = [GXReportFilePublisher publishData:payload
                                                      toPath:outDir
                                                 isDirectory:YES
                                               fileExtension:@"xml"
                                              executableName:@"ParallelTests"
                                                  shardIndex:1
                                                 totalShards:3
                                                       error:&err];
      XCTAssertNil(err);
      XCTAssertNotNil(written);
      if (written != nil) {
        [arrayLock lock];
        paths[i] = written;
        [arrayLock unlock];
      }
    });
  }
  dispatch_group_wait(group, DISPATCH_TIME_FOREVER);

  NSMutableSet<NSString *> *uniquePaths = [NSMutableSet set];
  for (NSUInteger i = 0; i < workers; i++) {
    XCTAssertTrue([paths[i] isKindOfClass:[NSString class]]);
    NSString *path = paths[i];
    [uniquePaths addObject:path];
    XCTAssertTrue([[path lastPathComponent] containsString:@"ParallelTests_shard1of3_pid"]);
    XCTAssertTrue([path hasSuffix:@".xml"]);
    NSString *contents = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    NSString *expected = [NSString stringWithFormat:@"<testsuites name=\"worker_%lu\"/>", (unsigned long)i];
    XCTAssertEqualObjects(contents, expected);
  }
  XCTAssertEqual(uniquePaths.count, workers);

  // Zero leftover .gxreport.* temp files.
  NSArray<NSString *> *dirContents =
      [[NSFileManager defaultManager] contentsOfDirectoryAtPath:outDir error:nil];
  XCTAssertEqual(dirContents.count, workers);
}

#pragma mark - GXTestObservationReporter Tests

- (GXFakeXCTIssue *)makeIssueWithType:(NSInteger)type
                            isFailure:(BOOL)isFailure
                              compact:(NSString *)compact
                             detailed:(NSString *)detailed
                                 file:(NSString *)file
                                 line:(NSInteger)line {
  GXFakeXCTIssue *issue = [[GXFakeXCTIssue alloc] init];
  issue.type = type;
  issue.isFailure = isFailure;
  issue.compactDescription = compact;
  issue.detailedDescription = detailed;
  GXFakeSourceLocation *loc = [[GXFakeSourceLocation alloc] init];
  loc.fileURL = [NSURL fileURLWithPath:file];
  loc.lineNumber = line;
  GXFakeSourceContext *ctx = [[GXFakeSourceContext alloc] init];
  ctx.location = loc;
  issue.sourceCodeContext = ctx;
  return issue;
}

- (void)testObservationReporterFullLifecycleWritesValidXML {
  NSString *outPath = [self.tempDir stringByAppendingPathComponent:@"lifecycle.xml"];
  GXFakeReportPolicy *policy = [[GXFakeReportPolicy alloc] init];
  policy.reportFormat = GXReportFormatXML;
  policy.reportOutputPath = outPath;
  policy.reportOutputIsDirectory = NO;

  GXParsedTestName *suppressed =
      [[GXParsedTestName alloc] initWithSuiteName:@"Mod.SampleTests" testName:@"testDISABLED_Skipped"];
  GXTestObservationReporter *reporter =
      [[GXTestObservationReporter alloc] initWithPolicy:policy
                                     suppressedProvider:^NSArray<GXParsedTestName *> *(id rootSuite) {
        (void)rootSuite;
        return @[suppressed];
      }];

  GXFakeBundle *bundle = [[GXFakeBundle alloc] init];
  bundle.bundleURL = [NSURL fileURLWithPath:@"/tmp/SampleTests.xctest"];
  GXReportFakeSuite *allSuite = [[GXReportFakeSuite alloc] initWithName:@"All tests"];
  GXReportFakeSuite *classSuite = [[GXReportFakeSuite alloc] initWithName:@"SampleTests"];

  [reporter testBundleWillStart:bundle];
  [reporter testSuiteWillStart:allSuite];
  [reporter testSuiteWillStart:classSuite];

  // 1. Passing test
  GXFakeObservableTestCase *tcPass = [[GXFakeObservableTestCase alloc] init];
  tcPass.name = @"-[Mod.SampleTests testPass]";
  tcPass.testRun = [[GXFakeTestRun alloc] init];
  tcPass.testRun.totalDuration = 0.011;
  [reporter testCaseWillStart:tcPass];
  [reporter testCaseDidFinish:tcPass];

  // 2. Failing test with 1 real error + 1 warning (ignored) + 1 expected failure (ignored)
  GXFakeObservableTestCase *tcFail = [[GXFakeObservableTestCase alloc] init];
  tcFail.name = @"-[Mod.SampleTests testFail]";
  tcFail.testRun = [[GXFakeTestRun alloc] init];
  tcFail.testRun.totalDuration = 0.022;
  [reporter testCaseWillStart:tcFail];
  [reporter testCase:tcFail
      didRecordIssue:[self makeIssueWithType:0
                                   isFailure:YES
                                     compact:@"XCTAssertTrue failed"
                                    detailed:@"Expected true"
                                        file:@"/src/SampleTests.swift"
                                        line:19]];
  [reporter testCase:tcFail
      didRecordIssue:[self makeIssueWithType:4
                                   isFailure:NO
                                     compact:@"Warning only"
                                    detailed:@"Non-fatal warning"
                                        file:@"/src/SampleTests.swift"
                                        line:20]];
  [reporter testCase:tcFail didRecordExpectedFailure:[[NSObject alloc] init]];
  [reporter testCaseDidFinish:tcFail];

  // 3. Skipped test
  GXFakeObservableTestCase *tcSkip = [[GXFakeObservableTestCase alloc] init];
  tcSkip.name = @"-[Mod.SampleTests testSkip]";
  tcSkip.testRun = [[GXFakeTestRun alloc] init];
  tcSkip.testRun.totalDuration = 0.002;
  tcSkip.testRun.hasBeenSkipped = YES;
  [reporter testCaseWillStart:tcSkip];
  [reporter testCaseDidFinish:tcSkip];

  // 4. Suite-level +tearDown issue (mapped to canonical Mod.SampleTests!)
  [reporter testSuite:classSuite
       didRecordIssue:[self makeIssueWithType:2
                                    isFailure:YES
                                      compact:@"+tearDown crashed"
                                     detailed:@"Uncaught NSException"
                                         file:@"/src/SampleTests.swift"
                                         line:99]];

  [reporter testSuiteDidFinish:classSuite];
  [reporter testSuiteDidFinish:allSuite];
  [reporter testBundleDidFinish:bundle];

  XCTAssertEqualObjects(reporter.lastWrittenReportPath, outPath);
  NSData *data = [NSData dataWithContentsOfFile:outPath];
  XCTAssertNotNil(data);

  GXXMLTreeNode *root = [self parseXMLData:data];
  // 3 executed + 1 suppressed DISABLED_ + 1 synthetic setUp/tearDown = 5 tests
  XCTAssertEqualObjects(root.attributes[@"tests"], @"5");
  XCTAssertEqualObjects(root.attributes[@"failures"], @"2");
  XCTAssertEqualObjects(root.attributes[@"disabled"], @"1");
  XCTAssertEqualObjects(root.attributes[@"skipped"], @"1");
  XCTAssertEqual(root.children.count, 1U);
  XCTAssertEqualObjects(root.children[0].attributes[@"name"], @"Mod.SampleTests");
  // Warning was ignored, so testFail has exactly 1 <failure>.
  XCTAssertEqual(root.children[0].children[1].children.count, 1U);
}

- (void)testObservationReporterJSONDirectoryModeAndEmptyShard {
  NSString *dirPath = [self.tempDir stringByAppendingPathComponent:@"json_dir"];
  GXFakeReportPolicy *policy = [[GXFakeReportPolicy alloc] init];
  policy.reportFormat = GXReportFormatJSON;
  policy.reportOutputPath = dirPath;
  policy.reportOutputIsDirectory = YES;
  policy.totalShards = 4;
  policy.shardIndex = 3;

  GXTestObservationReporter *reporter =
      [[GXTestObservationReporter alloc] initWithPolicy:policy suppressedProvider:nil];

  GXFakeBundle *bundle = [[GXFakeBundle alloc] init];
  bundle.bundleURL = [NSURL fileURLWithPath:@"/tmp/EmptyShardTests.xctest"];
  [reporter testBundleWillStart:bundle];
  [reporter testBundleDidFinish:bundle];

  NSString *written = reporter.lastWrittenReportPath;
  XCTAssertNotNil(written);
  XCTAssertTrue([[written lastPathComponent] containsString:@"EmptyShardTests_shard3of4_pid"]);
  XCTAssertTrue([written hasSuffix:@".json"]);

  NSDictionary *json = [self parseJSONData:[NSData dataWithContentsOfFile:written]];
  XCTAssertEqualObjects(json[@"tests"], @0);
  XCTAssertEqualObjects(json[@"failures"], @0);
  XCTAssertEqual([(NSArray *)json[@"testsuites"] count], 0U);
}

- (void)testObservationReporterProgrammaticSuiteRunFlushesWithoutBundleCallbacks {
  NSString *outPath = [self.tempDir stringByAppendingPathComponent:@"programmatic.xml"];
  GXFakeReportPolicy *policy = [[GXFakeReportPolicy alloc] init];
  policy.reportFormat = GXReportFormatXML;
  policy.reportOutputPath = outPath;

  GXTestObservationReporter *reporter =
      [[GXTestObservationReporter alloc] initWithPolicy:policy suppressedProvider:nil];

  GXReportFakeSuite *root = [[GXReportFakeSuite alloc] initWithName:@"ProgrammaticRoot"];
  GXFakeObservableTestCase *tc = [[GXFakeObservableTestCase alloc] init];
  tc.name = @"-[DirectSuite testSolo]";
  tc.testRun = [[GXFakeTestRun alloc] init];
  tc.testRun.totalDuration = 0.005;

  [reporter testSuiteWillStart:root];
  [reporter testCaseWillStart:tc];
  [reporter testCaseDidFinish:tc];
  [reporter testSuiteDidFinish:root];

  XCTAssertEqualObjects(reporter.lastWrittenReportPath, outPath);
  GXXMLTreeNode *xmlRoot = [self parseXMLData:[NSData dataWithContentsOfFile:outPath]];
  XCTAssertEqualObjects(xmlRoot.attributes[@"tests"], @"1");
}

- (void)testObservationReporterDisabledPolicyIsNoOpAndConcurrentIssuesSafe {
  // Disabled policy writes nothing.
  GXFakeReportPolicy *disabledPolicy = [[GXFakeReportPolicy alloc] init];
  disabledPolicy.reportFormat = GXReportFormatNone;
  GXTestObservationReporter *noopReporter =
      [[GXTestObservationReporter alloc] initWithPolicy:disabledPolicy suppressedProvider:nil];
  [noopReporter testBundleWillStart:[[GXFakeBundle alloc] init]];
  [noopReporter testBundleDidFinish:[[GXFakeBundle alloc] init]];
  XCTAssertNil(noopReporter.lastWrittenReportPath);

  // Concurrent issue recording from background threads under TSan/ASan.
  NSString *outPath = [self.tempDir stringByAppendingPathComponent:@"concurrent.xml"];
  GXFakeReportPolicy *policy = [[GXFakeReportPolicy alloc] init];
  policy.reportFormat = GXReportFormatXML;
  policy.reportOutputPath = outPath;
  GXTestObservationReporter *reporter =
      [[GXTestObservationReporter alloc] initWithPolicy:policy suppressedProvider:nil];

  GXFakeBundle *bundle = [[GXFakeBundle alloc] init];
  bundle.bundleURL = [NSURL fileURLWithPath:@"/tmp/ConcurrentTests.xctest"];
  GXFakeObservableTestCase *tc = [[GXFakeObservableTestCase alloc] init];
  tc.name = @"-[Mod.ConcurrentTests testParallelAssertions]";
  tc.testRun = [[GXFakeTestRun alloc] init];
  tc.testRun.totalDuration = 0.050;

  [reporter testBundleWillStart:bundle];
  [reporter testCaseWillStart:tc];

  dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);
  dispatch_group_t group = dispatch_group_create();
  for (NSUInteger i = 0; i < 16; i++) {
    dispatch_group_async(group, queue, ^{
      GXFakeXCTIssue *issue = [self makeIssueWithType:0
                                            isFailure:YES
                                              compact:[NSString stringWithFormat:@"Failure %lu", (unsigned long)i]
                                             detailed:@"Concurrent detail"
                                                 file:@"/src/Concurrent.swift"
                                                 line:(NSInteger)(i + 1)];
      [reporter testCase:tc didRecordIssue:issue];
    });
  }
  dispatch_group_wait(group, DISPATCH_TIME_FOREVER);

  [reporter testCaseDidFinish:tc];
  [reporter testBundleDidFinish:bundle];

  GXXMLTreeNode *root = [self parseXMLData:[NSData dataWithContentsOfFile:outPath]];
  XCTAssertEqualObjects(root.attributes[@"tests"], @"1");
  XCTAssertEqualObjects(root.attributes[@"failures"], @"1");
  XCTAssertEqual(root.children[0].children[0].children.count, 16U);
}

#pragma mark - Review Hardening & Coverage Gap Tests

- (void)testBridgeFilterPolicyReportConfiguration {
  GXBridgeFilterPolicy *policy = [GXBridgeFilterPolicy sharedPolicy];
  const char *argv[] = {"xctest", NULL};

  @try {
    unsetenv("GTEST_OUTPUT");
    unsetenv("XML_OUTPUT_FILE");
    gx_gtest_reinit_for_testing(1, argv);
    XCTAssertEqual(policy.reportFormat, GXReportFormatNone);
    XCTAssertNil(policy.reportOutputPath);
    XCTAssertFalse(policy.reportOutputIsDirectory);

    setenv("GTEST_OUTPUT", "xml", 1);
    gx_gtest_reinit_for_testing(1, argv);
    XCTAssertEqual(policy.reportFormat, GXReportFormatXML);
    XCTAssertFalse(policy.reportOutputIsDirectory);
    XCTAssertTrue([policy.reportOutputPath hasSuffix:@"/test_detail.xml"]);

    setenv("GTEST_OUTPUT", "xml:", 1);
    gx_gtest_reinit_for_testing(1, argv);
    XCTAssertEqual(policy.reportFormat, GXReportFormatXML);
    XCTAssertTrue(policy.reportOutputIsDirectory);
    XCTAssertTrue([policy.reportOutputPath hasPrefix:@"/"]);

    setenv("GTEST_OUTPUT", "xml:/tmp/gx_dir/", 1);
    gx_gtest_reinit_for_testing(1, argv);
    XCTAssertEqual(policy.reportFormat, GXReportFormatXML);
    XCTAssertTrue(policy.reportOutputIsDirectory);
    XCTAssertEqualObjects(policy.reportOutputPath, @"/tmp/gx_dir");

    setenv("GTEST_OUTPUT", "xml:rel/dir/", 1);
    gx_gtest_reinit_for_testing(1, argv);
    XCTAssertEqual(policy.reportFormat, GXReportFormatXML);
    XCTAssertTrue(policy.reportOutputIsDirectory);
    XCTAssertTrue([policy.reportOutputPath hasSuffix:@"/rel/dir"]);

    setenv("GTEST_OUTPUT", "json:/tmp/out.json", 1);
    gx_gtest_reinit_for_testing(1, argv);
    XCTAssertEqual(policy.reportFormat, GXReportFormatJSON);
    XCTAssertFalse(policy.reportOutputIsDirectory);
    XCTAssertEqualObjects(policy.reportOutputPath, @"/tmp/out.json");

    unsetenv("GTEST_OUTPUT");
    setenv("XML_OUTPUT_FILE", "/tmp/bazel.xml", 1);
    gx_gtest_reinit_for_testing(1, argv);
    XCTAssertEqual(policy.reportFormat, GXReportFormatXML);
    XCTAssertFalse(policy.reportOutputIsDirectory);
    XCTAssertEqualObjects(policy.reportOutputPath, @"/tmp/bazel.xml");

    unsetenv("XML_OUTPUT_FILE");
    setenv("GTEST_OUTPUT", "tap:/tmp/a.tap", 1);
    gx_gtest_reinit_for_testing(1, argv);
    XCTAssertEqual(policy.reportFormat, GXReportFormatNone);
    XCTAssertEqualObjects(policy.rawReportFormatString, @"tap");

    setenv("GTEST_OUTPUT", ":file.xml", 1);
    gx_gtest_reinit_for_testing(1, argv);
    XCTAssertEqual(policy.reportFormat, GXReportFormatNone);
    XCTAssertNil(policy.reportOutputPath);
  } @finally {
    unsetenv("GTEST_OUTPUT");
    unsetenv("XML_OUTPUT_FILE");
    gx_gtest_reinit_for_testing(1, argv);
  }
}

- (void)testUnattachedAllDisabledClassPruningScopingAndShardSafety {
  GXReportFakeFilterPolicy *policy = [[GXReportFakeFilterPolicy alloc] init];
  GXSuiteTreeCache *cache =
      [[GXSuiteTreeCache alloc] initWithPolicy:policy suiteClass:[GXReportFakeSuite class]];
  GXRawTestsProvider provider = ^NSArray *(id s) { return ((GXReportFakeSuite *)s).tests; };

  // 1. Simulate Apple XCTest querying an unattached all-disabled class suite and discarding it.
  GXReportFakeSuite *disabledCls = [[GXReportFakeSuite alloc] initWithName:@"DISABLED_OnlySuite"];
  id disabledLeaf = [[GXReportFakeLeaf alloc] initWithSuiteName:@"Mod.DISABLED_OnlySuite"
                                                       testName:@"testQuarantined"];
  [disabledCls addTest:disabledLeaf];
  [cache recordParent:disabledCls forChild:disabledLeaf];
  XCTAssertEqual([cache filteredTestsForSuite:disabledCls rawTestsProvider:provider].count, 0U);

  // 2. An unrelated programmatic multi-level suite MUST NOT inherit pruned disabled leaves.
  GXReportFakeSuite *customRoot = [[GXReportFakeSuite alloc] initWithName:@"CustomProgrammaticRoot"];
  GXReportFakeSuite *activeCls = [[GXReportFakeSuite alloc] initWithName:@"ActiveSuite"];
  id activeLeaf = [[GXReportFakeLeaf alloc] initWithSuiteName:@"Mod.ActiveSuite" testName:@"testRun"];
  [activeCls addTest:activeLeaf]; [cache recordParent:activeCls forChild:activeLeaf];
  [customRoot addTest:activeCls]; [cache recordParent:customRoot forChild:activeCls];
  XCTAssertEqual([cache filteredTestsForSuite:customRoot rawTestsProvider:provider].count, 1U);
  XCTAssertEqual([cache reportableSuppressedTestsForSuite:customRoot].count, 0U);

  // 3. A standard "All tests" root suite DOES merge the pruned disabled class.
  GXReportFakeSuite *allRoot = [[GXReportFakeSuite alloc] initWithName:@"All tests"];
  GXReportFakeSuite *bundle = [[GXReportFakeSuite alloc] initWithName:@"GTestXCTestPackageTests.xctest"];
  GXReportFakeSuite *activeCls2 = [[GXReportFakeSuite alloc] initWithName:@"ActiveSuite2"];
  id activeLeaf2 = [[GXReportFakeLeaf alloc] initWithSuiteName:@"Mod.ActiveSuite2" testName:@"testRun2"];
  [activeCls2 addTest:activeLeaf2]; [cache recordParent:activeCls2 forChild:activeLeaf2];
  [bundle addTest:activeCls2]; [cache recordParent:bundle forChild:activeCls2];
  [allRoot addTest:bundle]; [cache recordParent:allRoot forChild:bundle];

  XCTAssertEqual([cache filteredTestsForSuite:allRoot rawTestsProvider:provider].count, 1U);
  NSArray<GXParsedTestName *> *suppressed = [cache reportableSuppressedTestsForSuite:allRoot];
  XCTAssertEqual(suppressed.count, 1U);
  XCTAssertEqualObjects(suppressed[0].suiteName, @"Mod.DISABLED_OnlySuite");

  // 4. If alsoRunDisabledTests toggles YES + sharding is active (without invalidateAllCaches),
  //    stale pruned entries must NOT shift runnable shard indices or inject NSNull.
  policy.alsoRunDisabledTests = YES;
  policy.totalShards = 2;
  policy.shardIndex = 0;
  id activeLeaf3 = [[GXReportFakeLeaf alloc] initWithSuiteName:@"Mod.ActiveSuite2" testName:@"testRun3"];
  [activeCls2 addTest:activeLeaf3];
  [cache recordParent:activeCls2 forChild:activeLeaf3];  // invalidates cache without clearing pruned list
  NSArray *selectedCls2 = [cache filteredTestsForSuite:activeCls2 rawTestsProvider:provider];
  XCTAssertEqual(selectedCls2.count, 1U);
  XCTAssertEqualObjects(GXParseTestName(selectedCls2[0]).testName, @"testRun2");

  // 5. clearPrunedUnattachedDisabledLeaves prevents leakage into subsequent bundles.
  policy.alsoRunDisabledTests = NO;
  policy.totalShards = -1;
  policy.shardIndex = -1;
  [cache clearPrunedUnattachedDisabledLeaves];
  GXReportFakeSuite *nextRoot = [[GXReportFakeSuite alloc] initWithName:@"All tests"];
  XCTAssertEqual([cache filteredTestsForSuite:nextRoot rawTestsProvider:provider].count, 0U);
  XCTAssertEqual([cache reportableSuppressedTestsForSuite:nextRoot].count, 0U);
}

- (void)testObservationReporterSwiftPreTestSetUpFailureAndCrossModuleSameClassName {
  NSString *outPath = [self.tempDir stringByAppendingPathComponent:@"setup_and_modules.xml"];
  GXFakeReportPolicy *policy = [[GXFakeReportPolicy alloc] init];
  policy.reportFormat = GXReportFormatXML;
  policy.reportOutputPath = outPath;

  GXTestObservationReporter *reporter =
      [[GXTestObservationReporter alloc] initWithPolicy:policy suppressedProvider:nil];

  GXFakeBundle *bundle = [[GXFakeBundle alloc] init];
  bundle.bundleURL = [NSURL fileURLWithPath:@"/tmp/MultiModTests.xctest"];
  GXReportFakeSuite *allSuite = [[GXReportFakeSuite alloc] initWithName:@"All tests"];

  // Two distinct Swift modules sharing the same unqualified class name "MathTests".
  GXReportFakeSuite *suiteA = [[GXReportFakeSuite alloc] initWithName:@"MathTests"];
  GXFakeObservableTestCase *tcA = [[GXFakeObservableTestCase alloc] init];
  tcA.name = @"-[ModA.MathTests testOne]";
  tcA.testRun = [[GXFakeTestRun alloc] init];
  tcA.testRun.totalDuration = 0.005;
  [suiteA addTest:tcA];

  GXReportFakeSuite *suiteB = [[GXReportFakeSuite alloc] initWithName:@"MathTests"];
  GXFakeObservableTestCase *tcB = [[GXFakeObservableTestCase alloc] init];
  tcB.name = @"-[ModB.MathTests testTwo]";
  tcB.testRun = [[GXFakeTestRun alloc] init];
  tcB.testRun.totalDuration = 0.007;
  [suiteB addTest:tcB];

  [allSuite addTest:suiteA];
  [allSuite addTest:suiteB];

  [reporter testBundleWillStart:bundle];
  [reporter testSuiteWillStart:allSuite];

  // Suite A: +setUp fails BEFORE any testCaseWillStart:!
  [reporter testSuiteWillStart:suiteA];
  [reporter testSuite:suiteA
       didRecordIssue:[self makeIssueWithType:0
                                    isFailure:YES
                                      compact:@"ModA +setUp failed"
                                     detailed:@"ModA setup boom"
                                         file:@"/src/ModA.swift"
                                         line:10]];
  [reporter testCaseWillStart:tcA];
  [reporter testCaseDidFinish:tcA];
  [reporter testSuiteDidFinish:suiteA];

  // Suite B: runs test, then +tearDown fails.
  [reporter testSuiteWillStart:suiteB];
  [reporter testCaseWillStart:tcB];
  [reporter testCaseDidFinish:tcB];
  [reporter testSuite:suiteB
       didRecordIssue:[self makeIssueWithType:2
                                    isFailure:YES
                                      compact:@"ModB +tearDown failed"
                                     detailed:@"ModB teardown boom"
                                         file:@"/src/ModB.swift"
                                         line:20]];
  [reporter testSuiteDidFinish:suiteB];

  [reporter testSuiteDidFinish:allSuite];
  [reporter testBundleDidFinish:bundle];

  GXXMLTreeNode *root = [self parseXMLData:[NSData dataWithContentsOfFile:outPath]];
  XCTAssertEqual(root.children.count, 2U, @"Must not split into an unqualified MathTests suite");
  XCTAssertEqualObjects(root.children[0].attributes[@"name"], @"ModA.MathTests");
  XCTAssertEqualObjects(root.children[0].attributes[@"failures"], @"1");
  XCTAssertEqualObjects(root.children[1].attributes[@"name"], @"ModB.MathTests");
  XCTAssertEqualObjects(root.children[1].attributes[@"failures"], @"1");
}

- (void)testFailedAndSkippedTestPrefersFailureAndLateIssuesAreNotDropped {
  GXTestReportBuilder *builder = [[GXTestReportBuilder alloc] init];
  NSDate *fixedDate = [NSDate dateWithTimeIntervalSince1970:1766613900];
  [builder beginRunWithStartDate:fixedDate];

  // Case 1: records failure AND skips -> must count as failure only (not skipped).
  NSObject *key1 = [[NSObject alloc] init];
  [builder beginTestCaseForKey:key1 suiteName:@"Mod.EdgeTests" testName:@"testFailThenSkip" isDisabled:NO startDate:fixedDate];
  [builder recordIssue:[[GXTestIssueRecord alloc] initWithSummary:@"Failed before skip"
                                                           detail:nil
                                                             type:@"assertionFailure"
                                                         filePath:@"/src/Edge.swift"
                                                       lineNumber:12]
        forTestCaseKey:key1 suiteName:@"Mod.EdgeTests" testName:@"testFailThenSkip" isDisabled:NO];
  [builder finishTestCaseForKey:key1 suiteName:@"Mod.EdgeTests" testName:@"testFailThenSkip" isDisabled:NO duration:0.01 skipped:YES skipMessage:@"Skipped later"];

  // Case 2: finishes cleanly, then receives a late async issue on a background thread.
  NSObject *key2 = [[NSObject alloc] init];
  [builder beginTestCaseForKey:key2 suiteName:@"Mod.EdgeTests" testName:@"testLateAsyncIssue" isDisabled:NO startDate:fixedDate];
  [builder finishTestCaseForKey:key2 suiteName:@"Mod.EdgeTests" testName:@"testLateAsyncIssue" isDisabled:NO duration:0.01 skipped:NO skipMessage:nil];
  [builder recordIssue:[[GXTestIssueRecord alloc] initWithSummary:@"Late async assertion"
                                                           detail:nil
                                                             type:@"assertionFailure"
                                                         filePath:@"/src/Edge.swift"
                                                       lineNumber:25]
        forTestCaseKey:key2 suiteName:@"Mod.EdgeTests" testName:@"testLateAsyncIssue" isDisabled:NO];

  GXTestReport *report = [builder buildReportWithEndDate:[fixedDate dateByAddingTimeInterval:0.05]];
  XCTAssertEqual(report.totalTestCount, 2U);
  XCTAssertEqual(report.failureCount, 2U);
  XCTAssertEqual(report.skippedCount, 0U);
  XCTAssertEqual(report.testSuites[0].testCases[0].result, GXTestCaseResultCompleted);
  XCTAssertTrue(report.testSuites[0].testCases[1].failed);
}

- (void)testWritersHandleLoneSurrogatesNonCharactersCDataBoundariesAndDurationExtremes {
  // Duration extremes (0, negative, NaN, Infinity, huge overflow value, rounding).
  XCTAssertEqualObjects(GXFormatXMLDuration(0.0), @"0");
  XCTAssertEqualObjects(GXFormatXMLDuration(-5.0), @"0");
  XCTAssertEqualObjects(GXFormatXMLDuration(NAN), @"0");
  XCTAssertEqualObjects(GXFormatXMLDuration(INFINITY), @"0");
  XCTAssertEqualObjects(GXFormatXMLDuration(1e18), @"1000000000000.000");
  XCTAssertEqualObjects(GXFormatXMLDuration(1.0), @"1.000");
  XCTAssertEqualObjects(GXFormatXMLDuration(0.0004), @"0");
  XCTAssertEqualObjects(GXFormatXMLDuration(0.0006), @"0.001");
  XCTAssertEqualObjects(GXFormatJSONDuration(1.0), @"1.000s");
  XCTAssertEqualObjects(GXFormatJSONDuration(0.0), @"0s");

  // Lone high surrogate, lone low surrogate, 0xFFFE, 0xFFFF, boundary ]]> and ]]]]>.
  unichar trickyChars[] = {']', ']', '>', 'A', 0xD800, 'B', 0xDC00, 'C', 0xFFFE, 0xFFFF, ']', ']', ']', ']', '>'};
  NSString *tricky = [NSString stringWithCharacters:trickyChars length:sizeof(trickyChars) / sizeof(unichar)];

  NSDate *fixedDate = [NSDate dateWithTimeIntervalSince1970:1766613900];
  GXTestIssueRecord *issue =
      [[GXTestIssueRecord alloc] initWithSummary:tricky
                                          detail:tricky
                                            type:@"assertionFailure"
                                        filePath:nil
                                      lineNumber:0];
  GXTestCaseRecord *tc =
      [[GXTestCaseRecord alloc] initWithSuiteName:@"Mod.Unicode"
                                         testName:@"testSurrogates"
                                           status:GXTestCaseStatusRun
                                           result:GXTestCaseResultCompleted
                                       isDisabled:NO
                                         duration:0.001
                                        startDate:fixedDate
                                         failures:@[issue]
                                      skipMessage:nil];
  GXTestSuiteRecord *suite =
      [[GXTestSuiteRecord alloc] initWithName:@"Mod.Unicode" testCases:@[tc] startDate:fixedDate duration:0.001];
  GXTestReport *report =
      [[GXTestReport alloc] initWithName:@"AllTests" testSuites:@[suite] startDate:fixedDate duration:0.001];

  GXXMLTreeNode *xmlRoot = [self parseXMLData:[GXXUnitReportWriter xmlDataForReport:report]];
  NSString *cdata = xmlRoot.children[0].children[0].children[0].textContent;
  XCTAssertTrue([cdata containsString:@"]]>ABC]]]]>"]);

  NSDictionary *jsonRoot = [self parseJSONData:[GXJsonReportWriter jsonDataForReport:report]];
  NSString *jsonFailure = jsonRoot[@"testsuites"][0][@"testsuite"][0][@"failures"][0][@"failure"];
  XCTAssertTrue([jsonFailure containsString:@"]]>"]);
  XCTAssertTrue([jsonFailure containsString:@"unknown file"]);
}

- (void)testFilePublisherErrorPathsDotfileSanitizationAndBundleNameReset {
  NSData *payload = [@"<testsuites tests=\"0\"/>" dataUsingEncoding:NSUTF8StringEncoding];

  // Empty targetPath fails with EINVAL.
  NSError *err = nil;
  NSString *resEmpty = [GXReportFilePublisher publishData:payload
                                                   toPath:@""
                                              isDirectory:NO
                                            fileExtension:@"xml"
                                           executableName:@"App"
                                               shardIndex:-1
                                              totalShards:-1
                                                    error:&err];
  XCTAssertNil(resEmpty);
  XCTAssertNotNil(err);
  XCTAssertEqual(err.code, EINVAL);

  // Explicit file path targeting an existing directory fails cleanly with zero leftover temp files.
  NSString *existingDir = [self.tempDir stringByAppendingPathComponent:@"existing_dir"];
  [[NSFileManager defaultManager] createDirectoryAtPath:existingDir
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:nil];
  err = nil;
  NSString *resIsDir = [GXReportFilePublisher publishData:payload
                                                   toPath:existingDir
                                              isDirectory:NO
                                            fileExtension:@"xml"
                                           executableName:@"App"
                                               shardIndex:-1
                                              totalShards:-1
                                                    error:&err];
  XCTAssertNil(resIsDir);
  XCTAssertNotNil(err);
  NSArray<NSString *> *parentEntries =
      [[NSFileManager defaultManager] contentsOfDirectoryAtPath:self.tempDir error:nil];
  for (NSString *entry in parentEntries) {
    XCTAssertFalse([entry hasPrefix:@".gxreport."], @"No temp file may leak on error");
  }

  // Dotfile / ".." sanitization never creates hidden dotfiles in directory mode.
  NSString *dotDir = [self.tempDir stringByAppendingPathComponent:@"dot_sanitize"];
  NSString *p1 = [GXReportFilePublisher publishData:payload
                                             toPath:dotDir
                                        isDirectory:YES
                                      fileExtension:@"xml"
                                     executableName:@".."
                                         shardIndex:-1
                                        totalShards:-1
                                              error:&err];
  XCTAssertNotNil(p1);
  XCTAssertTrue([[p1 lastPathComponent] hasPrefix:@"xctest_pid"]);

  NSString *p2 = [GXReportFilePublisher publishData:payload
                                             toPath:dotDir
                                        isDirectory:YES
                                      fileExtension:@"xml"
                                     executableName:@"..hiddenApp"
                                         shardIndex:-1
                                        totalShards:-1
                                              error:&err];
  XCTAssertNotNil(p2);
  XCTAssertTrue([[p2 lastPathComponent] hasPrefix:@"hiddenApp_pid"]);

  // Stale bundleExecutableName is cleared when a programmatic run follows a bundle run.
  NSString *seqDir = [self.tempDir stringByAppendingPathComponent:@"seq_runs"];
  GXFakeReportPolicy *policy = [[GXFakeReportPolicy alloc] init];
  policy.reportFormat = GXReportFormatXML;
  policy.reportOutputPath = seqDir;
  policy.reportOutputIsDirectory = YES;
  GXTestObservationReporter *reporter =
      [[GXTestObservationReporter alloc] initWithPolicy:policy suppressedProvider:nil];

  GXFakeBundle *bundle1 = [[GXFakeBundle alloc] init];
  bundle1.bundleURL = [NSURL fileURLWithPath:@"/tmp/FirstBundle.xctest"];
  [reporter testBundleWillStart:bundle1];
  [reporter testBundleDidFinish:bundle1];
  XCTAssertTrue([[reporter.lastWrittenReportPath lastPathComponent] hasPrefix:@"FirstBundle_pid"]);

  GXReportFakeSuite *progSuite = [[GXReportFakeSuite alloc] initWithName:@"ProgSuite"];
  [reporter testSuiteWillStart:progSuite];
  [reporter testSuiteDidFinish:progSuite];
  XCTAssertFalse([[reporter.lastWrittenReportPath lastPathComponent] hasPrefix:@"FirstBundle_pid"],
                 @"Programmatic run must not inherit stale FirstBundle executable name");
}

@end
