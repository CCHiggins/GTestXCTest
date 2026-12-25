#import "GXXUnitReportWriter.h"

static BOOL GXIsValidXML10CodePoint(uint32_t cp) {
  return (cp == 0x09 || cp == 0x0A || cp == 0x0D ||
          (cp >= 0x20 && cp <= 0xD7FF) ||
          (cp >= 0xE000 && cp <= 0xFFFD) ||
          (cp >= 0x10000 && cp <= 0x10FFFF));
}

/// Removes characters illegal in XML 1.0 (e.g. NUL, control chars 0x00-0x08,
/// 0x0B-0x0C, 0x0E-0x1F, lone UTF-16 surrogates, 0xFFFE, 0xFFFF), batching
/// valid contiguous spans to avoid per-character allocations.
static NSString *GXSanitizeXML10String(NSString *input) {
  if (input.length == 0) {
    return @"";
  }
  NSUInteger length = input.length;
  NSMutableString *output = nil;
  NSUInteger spanStart = 0;

  for (NSUInteger i = 0; i < length; i++) {
    unichar c = [input characterAtIndex:i];
    BOOL valid = NO;
    NSUInteger step = 1;

    if (c >= 0xD800 && c <= 0xDBFF) {
      // High surrogate: valid only when followed by a low surrogate.
      if (i + 1 < length) {
        unichar low = [input characterAtIndex:i + 1];
        if (low >= 0xDC00 && low <= 0xDFFF) {
          uint32_t cp =
              0x10000 + (((uint32_t)(c - 0xD800) << 10) | (uint32_t)(low - 0xDC00));
          valid = GXIsValidXML10CodePoint(cp);
          step = 2;
        }
      }
    } else if (c >= 0xDC00 && c <= 0xDFFF) {
      valid = NO;
    } else {
      valid = GXIsValidXML10CodePoint((uint32_t)c);
    }

    if (!valid) {
      if (output == nil) {
        output = [NSMutableString stringWithCapacity:length];
      }
      if (i > spanStart) {
        [output appendString:[input substringWithRange:NSMakeRange(spanStart, i - spanStart)]];
      }
      spanStart = i + step;
    }
    if (step == 2) {
      i++;
    }
  }

  if (output == nil) {
    return input;
  }
  if (spanStart < length) {
    [output appendString:[input substringWithRange:NSMakeRange(spanStart, length - spanStart)]];
  }
  return output;
}

static NSString *GXEscapeXMLAttribute(NSString *input) {
  NSString *sanitized = GXSanitizeXML10String(input);
  NSUInteger length = sanitized.length;
  NSMutableString *escaped = nil;
  NSUInteger spanStart = 0;

  for (NSUInteger i = 0; i < length; i++) {
    unichar c = [sanitized characterAtIndex:i];
    NSString *replacement = nil;
    switch (c) {
      case '&':
        replacement = @"&amp;";
        break;
      case '<':
        replacement = @"&lt;";
        break;
      case '>':
        replacement = @"&gt;";
        break;
      case '"':
        replacement = @"&quot;";
        break;
      case '\'':
        replacement = @"&apos;";
        break;
      case '\n':
        replacement = @"&#xA;";
        break;
      case '\r':
        replacement = @"&#xD;";
        break;
      case '\t':
        replacement = @"&#x9;";
        break;
      default:
        break;
    }
    if (replacement != nil) {
      if (escaped == nil) {
        escaped = [NSMutableString stringWithCapacity:length + 16];
      }
      if (i > spanStart) {
        [escaped appendString:[sanitized substringWithRange:NSMakeRange(spanStart, i - spanStart)]];
      }
      [escaped appendString:replacement];
      spanStart = i + 1;
    }
  }

  if (escaped == nil) {
    return sanitized;
  }
  if (spanStart < length) {
    [escaped appendString:[sanitized substringWithRange:NSMakeRange(spanStart, length - spanStart)]];
  }
  return escaped;
}

static void GXAppendXMLCDataSection(NSMutableString *xml, NSString *input) {
  NSString *sanitized = GXSanitizeXML10String(input);
  NSString *safe = [sanitized stringByReplacingOccurrencesOfString:@"]]>"
                                                        withString:@"]]]]><![CDATA[>"];
  [xml appendString:@"<![CDATA["];
  [xml appendString:safe];
  [xml appendString:@"]]>"];
}

static NSString *GXXMLStatusString(GXTestCaseStatus status) {
  return (status == GXTestCaseStatusNotRun) ? @"notrun" : @"run";
}

static NSString *GXXMLResultString(GXTestCaseResult result) {
  switch (result) {
    case GXTestCaseResultCompleted:
      return @"completed";
    case GXTestCaseResultSkipped:
      return @"skipped";
    case GXTestCaseResultSuppressed:
      return @"suppressed";
  }
}

@implementation GXXUnitReportWriter

+ (NSString *)xmlStringForReport:(GXTestReport *)report {
  NSMutableString *xml = [NSMutableString stringWithCapacity:1024];
  [xml appendString:@"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"];
  // Note: Root <testsuites> intentionally includes the JUnit-standard `skipped`
  // summary attribute alongside GoogleTest's per-<testsuite> `skipped` count.
  [xml appendFormat:
           @"<testsuites tests=\"%lu\" failures=\"%lu\" disabled=\"%lu\" "
           @"skipped=\"%lu\" errors=\"%lu\" time=\"%@\" timestamp=\"%@\" name=\"%@\">\n",
           (unsigned long)report.totalTestCount,
           (unsigned long)report.failureCount,
           (unsigned long)report.disabledCount,
           (unsigned long)report.skippedCount,
           (unsigned long)report.errorCount,
           GXFormatXMLDuration(report.duration),
           GXFormatRFC3339UTCDate(report.startDate),
           GXEscapeXMLAttribute(report.name)];

  for (GXTestSuiteRecord *suite in report.testSuites) {
    [xml appendFormat:
             @"  <testsuite name=\"%@\" tests=\"%lu\" failures=\"%lu\" "
             @"disabled=\"%lu\" skipped=\"%lu\" errors=\"%lu\" time=\"%@\" timestamp=\"%@\">\n",
             GXEscapeXMLAttribute(suite.name),
             (unsigned long)suite.totalTestCount,
             (unsigned long)suite.failureCount,
             (unsigned long)suite.disabledCount,
             (unsigned long)suite.skippedCount,
             (unsigned long)suite.errorCount,
             GXFormatXMLDuration(suite.duration),
             GXFormatRFC3339UTCDate(suite.startDate)];

    for (GXTestCaseRecord *tc in suite.testCases) {
      [xml appendFormat:
               @"    <testcase name=\"%@\" status=\"%@\" result=\"%@\" "
               @"time=\"%@\" timestamp=\"%@\" classname=\"%@\"",
               GXEscapeXMLAttribute(tc.testName),
               GXXMLStatusString(tc.status),
               GXXMLResultString(tc.result),
               GXFormatXMLDuration(tc.duration),
               GXFormatRFC3339UTCDate(tc.startDate),
               GXEscapeXMLAttribute(tc.suiteName)];

      BOOL hasChildren = (tc.failures.count > 0 || tc.skipped);
      if (!hasChildren) {
        [xml appendString:@" />\n"];
        continue;
      }

      [xml appendString:@">\n"];
      for (GXTestIssueRecord *issue in tc.failures) {
        NSString *location = issue.formattedLocation;
        NSString *summaryMsg =
            [NSString stringWithFormat:@"%@\n%@", location, issue.summary];
        NSString *detailMsg =
            [NSString stringWithFormat:@"%@\n%@", location, issue.detail];
        [xml appendFormat:@"      <failure message=\"%@\" type=\"%@\">",
                          GXEscapeXMLAttribute(summaryMsg),
                          GXEscapeXMLAttribute(issue.type)];
        GXAppendXMLCDataSection(xml, detailMsg);
        [xml appendString:@"</failure>\n"];
      }

      if (tc.skipped) {
        NSString *skipMsg = tc.skipMessage.length > 0 ? tc.skipMessage : @"Test skipped";
        [xml appendFormat:@"      <skipped message=\"%@\" />\n",
                          GXEscapeXMLAttribute(skipMsg)];
      }

      [xml appendString:@"    </testcase>\n"];
    }

    [xml appendString:@"  </testsuite>\n"];
  }

  [xml appendString:@"</testsuites>\n"];
  return xml;
}

+ (NSData *)xmlDataForReport:(GXTestReport *)report {
  NSString *xml = [self xmlStringForReport:report];
  return [xml dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data];
}

@end
