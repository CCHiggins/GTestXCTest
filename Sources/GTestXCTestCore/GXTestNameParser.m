#import "GXTestNameParser.h"

#import <objc/message.h>
#import <objc/runtime.h>

static NSString *GXNormalizeSelectorTestName(NSString *selectorName) {
  // Swift `throws` test methods bridge to `testFooAndReturnError:` and
  // `async` / `async throws` test methods bridge to `testFooWithCompletionHandler:`.
  // Strip these Objective-C bridging suffixes so GoogleTest filters like
  // `MyModule.MyTests.testFoo` match cleanly without colon separator conflicts.
  if ([selectorName hasSuffix:@"AndReturnError:"]) {
    NSUInteger prefixLen = selectorName.length - @"AndReturnError:".length;
    if (prefixLen > 0) {
      return [selectorName substringToIndex:prefixLen];
    }
  }
  if ([selectorName hasSuffix:@"WithCompletionHandler:"]) {
    NSUInteger prefixLen = selectorName.length - @"WithCompletionHandler:".length;
    if (prefixLen > 0) {
      return [selectorName substringToIndex:prefixLen];
    }
  }
  return selectorName;
}

BOOL GXIsTestDisabled(NSString *suiteName, NSString *testName) {
  // Check the unqualified class name component so Swift module-qualified
  // `MyModule.DISABLED_FooTests` is treated as disabled without accidentally
  // disabling an entire Swift module named `DISABLED_Legacy`.
  NSString *unqualifiedClass = suiteName;
  NSRange lastDot = [suiteName rangeOfString:@"." options:NSBackwardsSearch];
  if (lastDot.location != NSNotFound) {
    unqualifiedClass = [suiteName substringFromIndex:NSMaxRange(lastDot)];
  }
  if ([unqualifiedClass hasPrefix:@"DISABLED_"]) {
    return YES;
  }

  if ([testName hasPrefix:@"DISABLED_"] || [testName hasPrefix:@"testDISABLED_"]) {
    return YES;
  }

  return NO;
}

@implementation GXParsedTestName

- (instancetype)initWithSuiteName:(NSString *)suiteName testName:(NSString *)testName {
  self = [super init];
  if (self != nil) {
    _suiteName = [suiteName copy];
    _testName = [testName copy];
    _isDisabled = GXIsTestDisabled(_suiteName, _testName);
  }
  return self;
}

- (NSString *)description {
  return [NSString stringWithFormat:@"%@.%@", self.suiteName, self.testName];
}

@end

GXParsedTestName *GXParseTestNameString(NSString *rawName, NSString * _Nullable fallbackSuiteName) {
  NSString *trimmed = [rawName stringByTrimmingCharactersInSet:
                       [NSCharacterSet whitespaceAndNewlineCharacterSet]];

  // Standard Apple XCTest format: "-[ClassName methodName]" or "+[ClassName methodName]"
  if (([trimmed hasPrefix:@"-["] || [trimmed hasPrefix:@"+["]) && [trimmed hasSuffix:@"]"]) {
    NSString *inner = [trimmed substringWithRange:NSMakeRange(2, trimmed.length - 3)];
    NSRange spaceRange = [inner rangeOfString:@" "];
    if (spaceRange.location != NSNotFound) {
      NSString *suite = [inner substringToIndex:spaceRange.location];
      NSString *method = [inner substringFromIndex:NSMaxRange(spaceRange)];
      if (suite.length > 0 && method.length > 0) {
        return [[GXParsedTestName alloc]
            initWithSuiteName:suite
                     testName:GXNormalizeSelectorTestName(method)];
      }
    }
  }

  // Dot-separated format: "MyModule.MyTests.testFoo" or "MyTests.testFoo"
  NSRange lastDot = [trimmed rangeOfString:@"." options:NSBackwardsSearch];
  if (lastDot.location != NSNotFound && lastDot.location > 0 &&
      NSMaxRange(lastDot) < trimmed.length) {
    NSString *suite = [trimmed substringToIndex:lastDot.location];
    NSString *method = [trimmed substringFromIndex:NSMaxRange(lastDot)];
    return [[GXParsedTestName alloc]
        initWithSuiteName:suite
                 testName:GXNormalizeSelectorTestName(method)];
  }

  NSString *suite = fallbackSuiteName.length > 0 ? fallbackSuiteName : @"UnknownTestSuite";
  NSString *method = trimmed.length > 0 ? GXNormalizeSelectorTestName(trimmed) : @"unknownTest";
  return [[GXParsedTestName alloc] initWithSuiteName:suite testName:method];
}

GXParsedTestName *GXParseTestName(id testObject) {
  if (testObject == nil) {
    return [[GXParsedTestName alloc] initWithSuiteName:@"UnknownTestSuite" testName:@"unknownTest"];
  }

  NSString *className = NSStringFromClass([testObject class]);

  // Primary path: prefer -[XCTest name]. Apple's XCTest normalizes Swift
  // `throws`/`async` method names into `-[MathTests testFetch]` (without
  // `AndReturnError:` / `WithCompletionHandler:`) and preserves custom `-name`
  // overrides used by parameterized test frameworks.
  //
  // Note: For Swift XCTestCase subclasses, -[XCTestCase name] strips the Swift
  // module prefix (returning `-[MathTests testFetch]`), whereas
  // NSStringFromClass([testObject class]) preserves `MyModule.MathTests`.
  // When the parsed suite name matches the unqualified class name, promote it
  // back to the full module-qualified className so `MyModule.*` filters work.
  SEL nameSel = NSSelectorFromString(@"name");
  if ([testObject respondsToSelector:nameSel]) {
    id rawNameObj = ((id (*)(id, SEL))objc_msgSend)(testObject, nameSel);
    if ([rawNameObj isKindOfClass:[NSString class]]) {
      NSString *rawName = (NSString *)rawNameObj;
      if (rawName.length > 0) {
        GXParsedTestName *parsed = GXParseTestNameString(rawName, className);
        NSRange lastDot = [className rangeOfString:@"." options:NSBackwardsSearch];
        if (lastDot.location != NSNotFound) {
          NSString *unqualifiedClass = [className substringFromIndex:NSMaxRange(lastDot)];
          if ([parsed.suiteName isEqualToString:unqualifiedClass]) {
            return [[GXParsedTestName alloc] initWithSuiteName:className
                                                      testName:parsed.testName];
          }
        }
        return parsed;
      }
    }
  }

  // Fallback path: inspect -[XCTestCase invocation] selector.
  SEL invocationSel = NSSelectorFromString(@"invocation");
  if ([testObject respondsToSelector:invocationSel]) {
    id invocationObj = ((id (*)(id, SEL))objc_msgSend)(testObject, invocationSel);
    if ([invocationObj isKindOfClass:[NSInvocation class]]) {
      NSInvocation *invocation = (NSInvocation *)invocationObj;
      if (invocation.selector != NULL) {
        NSString *methodName = NSStringFromSelector(invocation.selector);
        if (methodName.length > 0) {
          return [[GXParsedTestName alloc]
              initWithSuiteName:className
                       testName:GXNormalizeSelectorTestName(methodName)];
        }
      }
    }
  }

  return [[GXParsedTestName alloc] initWithSuiteName:className testName:@"unknownTest"];
}
