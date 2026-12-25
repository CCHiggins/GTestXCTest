#import "GXJsonReportWriter.h"

/// Escapes a string according to RFC 8259 JSON string rules (replacing lone
/// UTF-16 surrogates with U+FFFD so output is always valid UTF-8 JSON),
/// batching unmodified spans to avoid per-character allocations.
static NSString *GXEscapeJSONString(NSString *input) {
  if (input.length == 0) {
    return @"";
  }
  NSUInteger length = input.length;
  NSMutableString *escaped = nil;
  NSUInteger spanStart = 0;

  for (NSUInteger i = 0; i < length; i++) {
    unichar c = [input characterAtIndex:i];
    NSString *replacement = nil;

    switch (c) {
      case '"':
        replacement = @"\\\"";
        break;
      case '\\':
        replacement = @"\\\\";
        break;
      case '\b':
        replacement = @"\\b";
        break;
      case '\f':
        replacement = @"\\f";
        break;
      case '\n':
        replacement = @"\\n";
        break;
      case '\r':
        replacement = @"\\r";
        break;
      case '\t':
        replacement = @"\\t";
        break;
      default:
        if (c < 0x20) {
          replacement = [NSString stringWithFormat:@"\\u%04x", (unsigned int)c];
        } else if (c >= 0xD800 && c <= 0xDBFF) {
          if (i + 1 < length) {
            unichar low = [input characterAtIndex:i + 1];
            if (low >= 0xDC00 && low <= 0xDFFF) {
              i++;
              break;
            }
          }
          replacement = @"\\ufffd";
        } else if (c >= 0xDC00 && c <= 0xDFFF) {
          replacement = @"\\ufffd";
        }
        break;
    }

    if (replacement != nil) {
      if (escaped == nil) {
        escaped = [NSMutableString stringWithCapacity:length + 16];
      }
      if (i > spanStart) {
        [escaped appendString:[input substringWithRange:NSMakeRange(spanStart, i - spanStart)]];
      }
      [escaped appendString:replacement];
      spanStart = i + 1;
    }
  }

  if (escaped == nil) {
    return input;
  }
  if (spanStart < length) {
    [escaped appendString:[input substringWithRange:NSMakeRange(spanStart, length - spanStart)]];
  }
  return escaped;
}

static NSString *GXJSONStatusString(GXTestCaseStatus status) {
  return (status == GXTestCaseStatusNotRun) ? @"NOTRUN" : @"RUN";
}

static NSString *GXJSONResultString(GXTestCaseResult result) {
  switch (result) {
    case GXTestCaseResultCompleted:
      return @"COMPLETED";
    case GXTestCaseResultSkipped:
      return @"SKIPPED";
    case GXTestCaseResultSuppressed:
      return @"SUPPRESSED";
  }
}

@implementation GXJsonReportWriter

+ (NSString *)jsonStringForReport:(GXTestReport *)report {
  NSMutableString *json = [NSMutableString stringWithCapacity:1024];
  [json appendString:@"{\n"];
  [json appendFormat:@"  \"tests\": %lu,\n", (unsigned long)report.totalTestCount];
  [json appendFormat:@"  \"failures\": %lu,\n", (unsigned long)report.failureCount];
  [json appendFormat:@"  \"disabled\": %lu,\n", (unsigned long)report.disabledCount];
  [json appendFormat:@"  \"errors\": %lu,\n", (unsigned long)report.errorCount];
  [json appendFormat:@"  \"timestamp\": \"%@\",\n",
                     GXEscapeJSONString(GXFormatRFC3339UTCDate(report.startDate))];
  [json appendFormat:@"  \"time\": \"%@\",\n",
                     GXEscapeJSONString(GXFormatJSONDuration(report.duration))];
  [json appendFormat:@"  \"name\": \"%@\",\n", GXEscapeJSONString(report.name)];
  [json appendString:@"  \"testsuites\": ["];

  NSUInteger suiteCount = report.testSuites.count;
  if (suiteCount > 0) {
    [json appendString:@"\n"];
  }

  for (NSUInteger si = 0; si < suiteCount; si++) {
    GXTestSuiteRecord *suite = report.testSuites[si];
    [json appendString:@"    {\n"];
    [json appendFormat:@"      \"name\": \"%@\",\n", GXEscapeJSONString(suite.name)];
    [json appendFormat:@"      \"tests\": %lu,\n", (unsigned long)suite.totalTestCount];
    [json appendFormat:@"      \"failures\": %lu,\n", (unsigned long)suite.failureCount];
    [json appendFormat:@"      \"disabled\": %lu,\n", (unsigned long)suite.disabledCount];
    [json appendFormat:@"      \"errors\": %lu,\n", (unsigned long)suite.errorCount];
    [json appendFormat:@"      \"timestamp\": \"%@\",\n",
                       GXEscapeJSONString(GXFormatRFC3339UTCDate(suite.startDate))];
    [json appendFormat:@"      \"time\": \"%@\",\n",
                       GXEscapeJSONString(GXFormatJSONDuration(suite.duration))];
    [json appendString:@"      \"testsuite\": ["];

    NSUInteger caseCount = suite.testCases.count;
    if (caseCount > 0) {
      [json appendString:@"\n"];
    }

    for (NSUInteger ci = 0; ci < caseCount; ci++) {
      GXTestCaseRecord *tc = suite.testCases[ci];
      [json appendString:@"        {\n"];
      [json appendFormat:@"          \"name\": \"%@\",\n", GXEscapeJSONString(tc.testName)];
      [json appendFormat:@"          \"status\": \"%@\",\n", GXJSONStatusString(tc.status)];
      [json appendFormat:@"          \"result\": \"%@\",\n", GXJSONResultString(tc.result)];
      [json appendFormat:@"          \"timestamp\": \"%@\",\n",
                         GXEscapeJSONString(GXFormatRFC3339UTCDate(tc.startDate))];
      [json appendFormat:@"          \"time\": \"%@\",\n",
                         GXEscapeJSONString(GXFormatJSONDuration(tc.duration))];
      [json appendFormat:@"          \"classname\": \"%@\"",
                         GXEscapeJSONString(tc.suiteName)];

      if (tc.failures.count > 0) {
        [json appendString:@",\n          \"failures\": [\n"];
        for (NSUInteger fi = 0; fi < tc.failures.count; fi++) {
          GXTestIssueRecord *issue = tc.failures[fi];
          NSString *message =
              [NSString stringWithFormat:@"%@\n%@", issue.formattedLocation, issue.detail];
          [json appendString:@"            {\n"];
          [json appendFormat:@"              \"failure\": \"%@\",\n",
                             GXEscapeJSONString(message)];
          [json appendFormat:@"              \"type\": \"%@\"\n",
                             GXEscapeJSONString(issue.type)];
          [json appendString:(fi + 1 < tc.failures.count) ? @"            },\n"
                                                          : @"            }\n"];
        }
        [json appendString:@"          ]"];
      }

      if (tc.skipped) {
        NSString *skipMsg = tc.skipMessage.length > 0 ? tc.skipMessage : @"Test skipped";
        [json appendString:@",\n          \"skipped\": [\n"];
        [json appendString:@"            {\n"];
        [json appendFormat:@"              \"message\": \"%@\"\n",
                           GXEscapeJSONString(skipMsg)];
        [json appendString:@"            }\n"];
        [json appendString:@"          ]"];
      }

      [json appendString:(ci + 1 < caseCount) ? @"\n        },\n" : @"\n        }\n"];
    }

    if (caseCount > 0) {
      [json appendString:@"      ]\n"];
    } else {
      [json appendString:@"]\n"];
    }
    [json appendString:(si + 1 < suiteCount) ? @"    },\n" : @"    }\n"];
  }

  if (suiteCount > 0) {
    [json appendString:@"  ]\n"];
  } else {
    [json appendString:@"]\n"];
  }
  [json appendString:@"}\n"];
  return json;
}

+ (NSData *)jsonDataForReport:(GXTestReport *)report {
  NSString *json = [self jsonStringForReport:report];
  return [json dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data];
}

@end
