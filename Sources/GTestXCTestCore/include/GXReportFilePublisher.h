#ifndef GTEST_XCTEST_GX_REPORT_FILE_PUBLISHER_H_
#define GTEST_XCTEST_GX_REPORT_FILE_PUBLISHER_H_

#import <Foundation/Foundation.h>
#import "GXConfiguration.h"

NS_ASSUME_NONNULL_BEGIN

/// Publishes serialized report bytes to disk atomically and without races.
///
/// - Explicit file mode (`isDirectory == NO`): ensures parent directories exist,
///   writes complete payload to a sibling `mkstemp` temp file, and atomically
///   `rename()`s it onto `targetPath`.
/// - Directory mode (`isDirectory == YES`): ensures `targetPath` directory exists,
///   builds a collision-resistant base filename incorporating executable name,
///   optional shard info, and PID, writes to a `mkstemp` temp file inside the
///   directory, and atomically publishes via POSIX `link()` (retrying `_1`, `_2`,
///   ... on `EEXIST`) followed by `unlink()` of the temp file.
GX_CORE_INTERNAL
@interface GXReportFilePublisher : NSObject

+ (nullable NSString *)publishData:(NSData *)data
                            toPath:(NSString *)targetPath
                       isDirectory:(BOOL)isDirectory
                     fileExtension:(NSString *)fileExtension
                    executableName:(nullable NSString *)executableName
                        shardIndex:(int32_t)shardIndex
                       totalShards:(int32_t)totalShards
                             error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END

#endif  // GTEST_XCTEST_GX_REPORT_FILE_PUBLISHER_H_
