#ifndef GTEST_XCTEST_GX_XUNIT_REPORT_WRITER_H_
#define GTEST_XCTEST_GX_XUNIT_REPORT_WRITER_H_

#import <Foundation/Foundation.h>
#import "GXTestReportModel.h"

NS_ASSUME_NONNULL_BEGIN

/// Serializes a GXTestReport into strict XML 1.0 xUnit / GoogleTest-compatible XML.
GX_CORE_INTERNAL
@interface GXXUnitReportWriter : NSObject

+ (NSString *)xmlStringForReport:(GXTestReport *)report;
+ (NSData *)xmlDataForReport:(GXTestReport *)report;

@end

NS_ASSUME_NONNULL_END

#endif  // GTEST_XCTEST_GX_XUNIT_REPORT_WRITER_H_
