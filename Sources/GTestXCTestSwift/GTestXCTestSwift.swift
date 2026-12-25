// Anchor Swift source so Xcode links the dynamic GTestXCTest framework with
// Swift/LLVM runtime support (avoiding Xcode's missing ___llvm_profile_runtime
// linker bug on pure C/ObjC dynamic SPM products when building on macOS).
import GTestXCTest

/// Installs the GTestXCTest swizzling hooks on XCTestSuite.
/// Called automatically on library load; safe and idempotent to call manually.
public func installGTestXCTestSuiteFilter() {
    GXInstallXCTestSuiteFilter()
}
