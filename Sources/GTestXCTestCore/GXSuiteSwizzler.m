#import "GXSuiteSwizzler.h"
#import "GXConfiguration.h"
#import "GXSuiteTreeCache.h"

#import <objc/message.h>
#import <objc/runtime.h>
#include <pthread.h>
#include <stdatomic.h>

typedef void (*GXAddTestIMP)(id, SEL, id);
typedef NSArray * (*GXTestsIMP)(id, SEL);

static pthread_mutex_t gInstallMutex = PTHREAD_MUTEX_INITIALIZER;
static _Atomic bool gIsInstalled = false;
static BOOL gBundleObserverRegistered = NO;

static _Atomic(GXAddTestIMP) gOriginalAddTestIMP = NULL;
static _Atomic(GXTestsIMP) gOriginalTestsIMP = NULL;
static _Atomic(SEL) gTestsSelector = NULL;
static GXSuiteTreeCache *gRetainedTreeCache = nil;
static _Atomic(void *) gSharedTreeCachePtr = NULL;
static GXTestObservationReporter *gRetainedObservationReporter = nil;
static _Atomic(void *) gSharedObservationReporterPtr = NULL;

// Per-thread re-entrancy guard when invoking a custom XCTestSuite subclass's
// overridden -tests implementation that calls [super tests].
static _Thread_local BOOL gInRawTestsCall = NO;

static void gx_swizzled_addTest(id self, SEL _cmd, id test) {
  GXAddTestIMP originalAddTest =
      atomic_load_explicit(&gOriginalAddTestIMP, memory_order_acquire);
  if (originalAddTest != NULL) {
    originalAddTest(self, _cmd, test);
  }
  GXSuiteTreeCache *cache = (__bridge GXSuiteTreeCache *)atomic_load_explicit(
      &gSharedTreeCachePtr, memory_order_acquire);
  if (test != nil && cache != nil) {
    [cache recordParent:self forChild:test];
  }
}

static NSArray *gx_swizzled_tests(id self, SEL _cmd) {
  GXTestsIMP originalTests =
      atomic_load_explicit(&gOriginalTestsIMP, memory_order_acquire);
  if (gInRawTestsCall) {
    return originalTests != NULL ? originalTests(self, _cmd) : @[];
  }

  GXSuiteTreeCache *cache = (__bridge GXSuiteTreeCache *)atomic_load_explicit(
      &gSharedTreeCachePtr, memory_order_acquire);
  SEL testsSel = atomic_load_explicit(&gTestsSelector, memory_order_acquire);

  if (cache == nil || originalTests == NULL || testsSel == NULL) {
    return originalTests != NULL ? originalTests(self, _cmd) : @[];
  }

  return [cache filteredTestsForSuite:self
                     rawTestsProvider:^NSArray *(id suite) {
    // Respect custom XCTestSuite subclasses that override -tests while guarding
    // against recursion if the subclass invokes [super tests].
    IMP suiteIMP = class_getMethodImplementation(object_getClass(suite), testsSel);
    if (suiteIMP != NULL && suiteIMP != (IMP)gx_swizzled_tests) {
      BOOL previous = gInRawTestsCall;
      gInRawTestsCall = YES;
      @try {
        return ((GXTestsIMP)objc_msgSend)(suite, testsSel);
      } @finally {
        gInRawTestsCall = previous;
      }
    }
    return originalTests(suite, testsSel);
  }];
}

static IMP gx_replaceInstanceMethod(Class cls, SEL selector, IMP replacement) {
  Method method = class_getInstanceMethod(cls, selector);
  if (method == NULL) {
    return NULL;
  }

  IMP original = method_getImplementation(method);
  const char *types = method_getTypeEncoding(method);

  // If the method was inherited from a superclass rather than implemented
  // directly on cls, add it to cls first so we never mutate the superclass.
  if (class_addMethod(cls, selector, replacement, types)) {
    return original;
  }

  return method_setImplementation(method, replacement);
}

void GXInstallXCTestSuiteFilter(void) {
  if (atomic_load_explicit(&gIsInstalled, memory_order_acquire)) {
    return;
  }

  pthread_mutex_lock(&gInstallMutex);
  if (atomic_load_explicit(&gIsInstalled, memory_order_relaxed)) {
    pthread_mutex_unlock(&gInstallMutex);
    return;
  }

  Class suiteClass = NSClassFromString(@"XCTestSuite");
  if (suiteClass == Nil) {
    // XCTest.framework may be dynamically loaded after libGTestXCTest.dylib
    // (for example in app-hosted test targets). Observe bundle loads so
    // installation retries automatically once XCTest arrives.
    if (!gBundleObserverRegistered) {
      gBundleObserverRegistered = YES;
      [[NSNotificationCenter defaultCenter]
          addObserverForName:NSBundleDidLoadNotification
                      object:nil
                       queue:nil
                  usingBlock:^(__unused NSNotification *note) {
        if (!atomic_load_explicit(&gIsInstalled, memory_order_acquire) &&
            NSClassFromString(@"XCTestSuite") != Nil) {
          GXInstallXCTestSuiteFilter();
        }
      }];
    }
    pthread_mutex_unlock(&gInstallMutex);
    return;
  }

  SEL addTestSel = NSSelectorFromString(@"addTest:");
  SEL testsSel = NSSelectorFromString(@"tests");

  Method addTestMethod = class_getInstanceMethod(suiteClass, addTestSel);
  Method testsMethod = class_getInstanceMethod(suiteClass, testsSel);
  if (addTestMethod == NULL || testsMethod == NULL) {
    pthread_mutex_unlock(&gInstallMutex);
    return;
  }

  // IMPORTANT: Do NOT call [policy ensureBridgeInitialized] here!
  // GXInstallXCTestSuiteFilter() is invoked from +load, which dyld runs BEFORE
  // C++ static constructors in libGTestXCTest.dylib. Initializing GoogleTest
  // flags lazily on first policy query ensures all C++ flag globals are
  // constructed first and CLI --gtest_* flags are never overwritten.
  GXBridgeFilterPolicy *policy = [GXBridgeFilterPolicy sharedPolicy];
  gRetainedTreeCache = [[GXSuiteTreeCache alloc] initWithPolicy:policy
                                                     suiteClass:suiteClass];

  // Publish original IMPs and shared state BEFORE replacing method
  // implementations so no concurrent caller ever observes NULL IMPs.
  GXAddTestIMP origAdd = (GXAddTestIMP)method_getImplementation(addTestMethod);
  GXTestsIMP origTests = (GXTestsIMP)method_getImplementation(testsMethod);
  atomic_store_explicit(&gTestsSelector, testsSel, memory_order_release);
  atomic_store_explicit(&gSharedTreeCachePtr,
                        (__bridge void *)gRetainedTreeCache,
                        memory_order_release);
  atomic_store_explicit(&gOriginalAddTestIMP, origAdd, memory_order_release);
  atomic_store_explicit(&gOriginalTestsIMP, origTests, memory_order_release);

  GXAddTestIMP replacedAdd = (GXAddTestIMP)gx_replaceInstanceMethod(
      suiteClass, addTestSel, (IMP)gx_swizzled_addTest);
  if (replacedAdd != NULL && replacedAdd != origAdd) {
    atomic_store_explicit(&gOriginalAddTestIMP, replacedAdd, memory_order_release);
  }
  GXTestsIMP replacedTests = (GXTestsIMP)gx_replaceInstanceMethod(
      suiteClass, testsSel, (IMP)gx_swizzled_tests);
  if (replacedTests != NULL && replacedTests != origTests) {
    atomic_store_explicit(&gOriginalTestsIMP, replacedTests, memory_order_release);
  }

  // Register the runtime-only XCTestObservation reporter (still without calling
  // GTestBridge; report configuration is queried lazily when test execution starts).
  GXSuiteTreeCache *capturedCache = gRetainedTreeCache;
  gRetainedObservationReporter =
      [[GXTestObservationReporter alloc]
              initWithPolicy:policy
          suppressedProvider:^NSArray<GXParsedTestName *> *(id _Nullable rootSuite) {
            if (rootSuite != nil) {
              return [capturedCache reportableSuppressedTestsForSuite:rootSuite];
            }
            return [capturedCache allReportableSuppressedTests];
          }
         didFinishRunHandler:^{
           [capturedCache clearPrunedUnattachedDisabledLeaves];
         }];
  atomic_store_explicit(&gSharedObservationReporterPtr,
                        (__bridge void *)gRetainedObservationReporter,
                        memory_order_release);

  Class centerClass = NSClassFromString(@"XCTestObservationCenter");
  SEL sharedCenterSel = NSSelectorFromString(@"sharedTestObservationCenter");
  SEL addObserverSel = NSSelectorFromString(@"addTestObserver:");
  if (centerClass != Nil && [centerClass respondsToSelector:sharedCenterSel]) {
    // Dynamically adopt <XCTestObservation> at runtime so XCTestObservationCenter's
    // protocol conformance check passes without any compile-time XCTest.framework link.
    Protocol *obsProtocol = objc_getProtocol("XCTestObservation");
    if (obsProtocol != NULL) {
      class_addProtocol([GXTestObservationReporter class], obsProtocol);
    }
    id center = ((id (*)(id, SEL))objc_msgSend)(centerClass, sharedCenterSel);
    if (center != nil && [center respondsToSelector:addObserverSel]) {
      ((void (*)(id, SEL, id))objc_msgSend)(center, addObserverSel, gRetainedObservationReporter);
    }
  }

  atomic_store_explicit(&gIsInstalled, true, memory_order_release);
  pthread_mutex_unlock(&gInstallMutex);
}

BOOL GXIsXCTestSuiteFilterInstalled(void) {
  return atomic_load_explicit(&gIsInstalled, memory_order_acquire) ? YES : NO;
}

GXSuiteTreeCache * _Nullable GXSharedSuiteTreeCache(void) {
  return (__bridge GXSuiteTreeCache *)atomic_load_explicit(
      &gSharedTreeCachePtr, memory_order_acquire);
}

GXTestObservationReporter * _Nullable GXSharedTestObservationReporter(void) {
  return (__bridge GXTestObservationReporter *)atomic_load_explicit(
      &gSharedObservationReporterPtr, memory_order_acquire);
}
