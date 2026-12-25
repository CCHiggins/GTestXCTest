#import "GXReportFilePublisher.h"

#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static NSError *GXPOSIXError(int errCode, NSString *description) {
  return [NSError errorWithDomain:NSPOSIXErrorDomain
                             code:errCode
                         userInfo:@{
                           NSLocalizedDescriptionKey : description ?: @"I/O error",
                         }];
}

static BOOL GXWriteAllBytes(int fd, NSData *data, int *outErrno) {
  const uint8_t *bytes = (const uint8_t *)data.bytes;
  NSUInteger remaining = data.length;
  NSUInteger offset = 0;
  while (remaining > 0) {
    ssize_t written = write(fd, bytes + offset, remaining);
    if (written < 0) {
      if (errno == EINTR) {
        continue;
      }
      if (outErrno != NULL) {
        *outErrno = errno;
      }
      return NO;
    }
    if (written == 0) {
      if (outErrno != NULL) {
        *outErrno = EIO;
      }
      return NO;
    }
    offset += (NSUInteger)written;
    remaining -= (NSUInteger)written;
  }
  return YES;
}

static NSString *GXSanitizedBaseComponent(NSString * _Nullable name) {
  NSString *raw = name.length > 0 ? name : [NSProcessInfo processInfo].processName;
  if (raw.length == 0) {
    return @"xctest";
  }
  NSString *last = [raw lastPathComponent];
  if (last.length == 0 || [last isEqualToString:@"/"] ||
      [last isEqualToString:@"."] || [last isEqualToString:@".."]) {
    return @"xctest";
  }
  NSMutableString *clean = [NSMutableString stringWithCapacity:last.length];
  for (NSUInteger i = 0; i < last.length; i++) {
    unichar c = [last characterAtIndex:i];
    if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
        (c >= '0' && c <= '9') || c == '_' || c == '-' || c == '.') {
      [clean appendFormat:@"%C", c];
    } else {
      [clean appendString:@"_"];
    }
  }
  // Strip leading dots so directory mode never produces hidden dotfiles (".foo.xml").
  while (clean.length > 0 && [clean characterAtIndex:0] == '.') {
    [clean deleteCharactersInRange:NSMakeRange(0, 1)];
  }
  return clean.length > 0 ? clean : @"xctest";
}

/// Creates a unique temp file via open(O_CREAT | O_EXCL | O_WRONLY, 0666) so
/// file permissions automatically respect the process's kernel umask without
/// mutating process-global umask state.
static NSString * _Nullable GXCreateAndPopulateTempFile(NSString *directory,
                                                        NSData *data,
                                                        NSError **error) {
  int fd = -1;
  NSString *tmpPath = nil;
  int lastErr = EEXIST;

  for (NSUInteger attempt = 0; attempt < 256; attempt++) {
    uint64_t r1 = 0;
    uint64_t r2 = 0;
    arc4random_buf(&r1, sizeof(r1));
    arc4random_buf(&r2, sizeof(r2));
    NSString *name = [NSString stringWithFormat:@".gxreport.%08llx%08llx",
                                                (unsigned long long)(r1 & 0xFFFFFFFFULL),
                                                (unsigned long long)(r2 & 0xFFFFFFFFULL)];
    NSString *candidate = [directory stringByAppendingPathComponent:name];
    fd = open(candidate.fileSystemRepresentation, O_CREAT | O_EXCL | O_WRONLY, 0666);
    if (fd >= 0) {
      tmpPath = candidate;
      break;
    }
    lastErr = errno;
    if (lastErr != EEXIST) {
      break;
    }
  }

  if (fd < 0 || tmpPath == nil) {
    if (error != NULL) {
      *error = GXPOSIXError(lastErr,
                            [NSString stringWithFormat:@"Failed creating temp file in '%@': %s",
                                                       directory,
                                                       strerror(lastErr)]);
    }
    return nil;
  }

  int writeErr = 0;
  BOOL wrote = GXWriteAllBytes(fd, data, &writeErr);
  int closeResult = close(fd);
  int closeErr = (closeResult != 0 && errno != EINTR) ? errno : 0;
  if (!wrote || closeErr != 0) {
    int err = !wrote ? writeErr : closeErr;
    unlink(tmpPath.fileSystemRepresentation);
    if (error != NULL) {
      *error = GXPOSIXError(err,
                            [NSString stringWithFormat:@"Failed writing temp report file: %s",
                                                       strerror(err)]);
    }
    return nil;
  }

  return tmpPath;
}

@implementation GXReportFilePublisher

+ (nullable NSString *)publishData:(NSData *)data
                            toPath:(NSString *)targetPath
                       isDirectory:(BOOL)isDirectory
                     fileExtension:(NSString *)fileExtension
                    executableName:(nullable NSString *)executableName
                        shardIndex:(int32_t)shardIndex
                       totalShards:(int32_t)totalShards
                             error:(NSError * _Nullable * _Nullable)error {
  if (targetPath.length == 0) {
    if (error != NULL) {
      *error = GXPOSIXError(EINVAL, @"Report target path must not be empty");
    }
    return nil;
  }

  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *parentDir = isDirectory ? targetPath : [targetPath stringByDeletingLastPathComponent];
  if (parentDir.length == 0) {
    parentDir = @".";
  }

  if (![fm createDirectoryAtPath:parentDir
          withIntermediateDirectories:YES
                           attributes:nil
                                error:error]) {
    return nil;
  }

  if (!isDirectory) {
    NSString *tmpPath = GXCreateAndPopulateTempFile(parentDir, data, error);
    if (tmpPath == nil) {
      return nil;
    }
    if (rename(tmpPath.fileSystemRepresentation, targetPath.fileSystemRepresentation) != 0) {
      int err = errno;
      unlink(tmpPath.fileSystemRepresentation);
      if (error != NULL) {
        *error = GXPOSIXError(err,
                              [NSString stringWithFormat:@"Failed renaming report to '%@': %s",
                                                         targetPath,
                                                         strerror(err)]);
      }
      return nil;
    }
    return targetPath;
  }

  // Directory mode: race-free unique publication across concurrent processes/threads.
  NSString *ext = (fileExtension.length > 0) ? fileExtension : @"xml";
  NSString *execComponent = GXSanitizedBaseComponent(executableName);
  pid_t pid = getpid();
  NSString *baseName = nil;
  if (totalShards > 1 && shardIndex >= 0) {
    baseName = [NSString stringWithFormat:@"%@_shard%dof%d_pid%d",
                                          execComponent,
                                          (int)shardIndex,
                                          (int)totalShards,
                                          (int)pid];
  } else {
    baseName = [NSString stringWithFormat:@"%@_pid%d", execComponent, (int)pid];
  }

  NSString *tmpPath = GXCreateAndPopulateTempFile(parentDir, data, error);
  if (tmpPath == nil) {
    return nil;
  }

  const NSUInteger maxAttempts = 10000;
  BOOL fallbackToOpenExcl = NO;
  for (NSUInteger attempt = 0; attempt < maxAttempts; attempt++) {
    NSString *filename =
        (attempt == 0)
            ? [NSString stringWithFormat:@"%@.%@", baseName, ext]
            : [NSString stringWithFormat:@"%@_%lu.%@",
                                         baseName,
                                         (unsigned long)attempt,
                                         ext];
    NSString *candidate = [parentDir stringByAppendingPathComponent:filename];

    if (link(tmpPath.fileSystemRepresentation, candidate.fileSystemRepresentation) == 0) {
      unlink(tmpPath.fileSystemRepresentation);
      return candidate;
    }

    int err = errno;
    if (err == EEXIST) {
      continue;
    }
    if (err == ENOTSUP || err == EOPNOTSUPP || err == EPERM || err == EXDEV || err == ENOSYS) {
      fallbackToOpenExcl = YES;
      break;
    }
    unlink(tmpPath.fileSystemRepresentation);
    if (error != NULL) {
      *error = GXPOSIXError(err,
                            [NSString stringWithFormat:@"link() failed for '%@': %s",
                                                       candidate,
                                                       strerror(err)]);
    }
    return nil;
  }

  unlink(tmpPath.fileSystemRepresentation);

  if (fallbackToOpenExcl) {
    for (NSUInteger attempt = 0; attempt < maxAttempts; attempt++) {
      NSString *filename =
          (attempt == 0)
              ? [NSString stringWithFormat:@"%@.%@", baseName, ext]
              : [NSString stringWithFormat:@"%@_%lu.%@",
                                           baseName,
                                           (unsigned long)attempt,
                                           ext];
      NSString *candidate = [parentDir stringByAppendingPathComponent:filename];
      int fd = open(candidate.fileSystemRepresentation,
                    O_CREAT | O_EXCL | O_WRONLY,
                    0666);
      if (fd < 0) {
        if (errno == EEXIST) {
          continue;
        }
        int err = errno;
        if (error != NULL) {
          *error = GXPOSIXError(err,
                                [NSString stringWithFormat:@"open(O_EXCL) failed for '%@': %s",
                                                           candidate,
                                                           strerror(err)]);
        }
        return nil;
      }
      int writeErr = 0;
      BOOL wrote = GXWriteAllBytes(fd, data, &writeErr);
      int closeRes = close(fd);
      int closeErr = (closeRes != 0 && errno != EINTR) ? errno : 0;
      if (!wrote || closeErr != 0) {
        int err = !wrote ? writeErr : closeErr;
        unlink(candidate.fileSystemRepresentation);
        if (error != NULL) {
          *error = GXPOSIXError(err,
                                [NSString stringWithFormat:@"Failed writing '%@': %s",
                                                           candidate,
                                                           strerror(err)]);
        }
        return nil;
      }
      return candidate;
    }
  }

  if (error != NULL) {
    *error = GXPOSIXError(EEXIST,
                          [NSString stringWithFormat:@"Exhausted unique report filenames in '%@'",
                                                     parentDir]);
  }
  return nil;
}

@end
