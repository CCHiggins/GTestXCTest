#ifndef GTEST_XCTEST_H_
#define GTEST_XCTEST_H_

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

#ifdef __cplusplus
extern "C" {
#endif

/// Installs the GTestXCTest swizzling hooks on XCTestSuite.
/// Called automatically on library load (+load); safe and idempotent to call
/// manually when linked statically.
FOUNDATION_EXPORT void GXInstallXCTestSuiteFilter(void);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END

#endif  // GTEST_XCTEST_H_
