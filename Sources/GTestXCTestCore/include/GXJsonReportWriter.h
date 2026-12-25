#ifndef GTEST_XCTEST_GX_JSON_REPORT_WRITER_H_
#define GTEST_XCTEST_GX_JSON_REPORT_WRITER_H_

#import <Foundation/Foundation.h>
#import "GXTestReportModel.h"

NS_ASSUME_NONNULL_BEGIN

/// Serializes a GXTestReport into GoogleTest JsonUnitTestResultPrinter-compatible JSON.
GX_CORE_INTERNAL
@interface GXJsonReportWriter : NSObject

+ (NSString *)jsonStringForReport:(GXTestReport *)report;
+ (NSData *)jsonDataForReport:(GXTestReport *)report;

@end

NS_ASSUME_NONNULL_END

#endif  // GTEST_XCTEST_GX_JSON_REPORT_WRITER_H_
