#ifndef GTEST_XCTEST_GX_SUITE_SWIZZLER_H_
#define GTEST_XCTEST_GX_SUITE_SWIZZLER_H_

#import <Foundation/Foundation.h>
#import "GXSuiteTreeCache.h"

NS_ASSUME_NONNULL_BEGIN

#ifdef __cplusplus
extern "C" {
#endif

/// Installs method swizzling on XCTestSuite (-addTest: and -tests) using the
/// Objective-C runtime. Safe and idempotent; becomes a no-op if XCTestSuite is
/// not loaded in the current process.
FOUNDATION_EXPORT void GXInstallXCTestSuiteFilter(void);

/// Returns YES if XCTestSuite swizzling has been installed in this process.
GX_CORE_INTERNAL BOOL GXIsXCTestSuiteFilterInstalled(void);

/// Returns the process-wide GXSuiteTreeCache used by the installed swizzler
/// (nil until GXInstallXCTestSuiteFilter() has successfully installed hooks).
GX_CORE_INTERNAL GXSuiteTreeCache * _Nullable GXSharedSuiteTreeCache(void);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END

#endif  // GTEST_XCTEST_GX_SUITE_SWIZZLER_H_
