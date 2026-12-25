#include "GTestBridge.h"

// Include C, C++, and POSIX system headers BEFORE pushing hidden visibility so
// standard library and SDK declarations retain their expected visibility.
#include <algorithm>
#include <any>
#include <atomic>
#include <cassert>
#include <cctype>
#include <cerrno>
#include <chrono>
#include <climits>
#include <cmath>
#include <condition_variable>
#include <csignal>
#include <cstdarg>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <cwchar>
#include <exception>
#include <fstream>
#include <functional>
#include <initializer_list>
#include <iomanip>
#include <ios>
#include <iosfwd>
#include <iostream>
#include <iterator>
#include <limits>
#include <list>
#include <locale>
#include <map>
#include <memory>
#include <mutex>
#include <optional>
#include <ostream>
#include <regex>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <string_view>
#include <thread>
#include <tuple>
#include <type_traits>
#include <typeinfo>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <variant>
#include <vector>

#include <arpa/inet.h>
#include <cxxabi.h>
#include <fcntl.h>
#include <float.h>
#include <netdb.h>
#include <pthread.h>
#include <regex.h>
#include <sched.h>
#include <signal.h>
#include <strings.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>
#include <wctype.h>

#ifdef __APPLE__
#include <AvailabilityMacros.h>
#include <TargetConditionals.h>
#if !TARGET_OS_IPHONE
#include <crt_externs.h>
#endif
#include <mach/mach_init.h>
#include <mach/task.h>
#include <mach/vm_map.h>
#include <sys/sysctl.h>
#endif

// Embed upstream GoogleTest as a single hidden-visibility compilation unit so
// libGTestXCTest.dylib exports zero testing::* symbols and cannot collide with
// any GoogleTest linked by a consuming test target.
#define GTEST_CREATE_SHARED_LIBRARY 0
#define GTEST_LINKED_AS_SHARED_LIBRARY 0
#define GTEST_API_
#define GTEST_IMPLEMENTATION_ 1

#pragma GCC visibility push(hidden)
#include "third_party/googletest/googletest/src/gtest-all.cc"
#pragma GCC visibility pop

namespace {

std::mutex& BridgeMutex() {
  static auto* mutex = new std::mutex();
  return *mutex;
}

bool& IsInitialized() {
  static bool initialized = false;
  return initialized;
}

std::string& InitialWorkingDir() {
  static auto* dir = new std::string();
  return *dir;
}

void CaptureInitialWorkingDirLocked() {
  if (InitialWorkingDir().empty()) {
    InitialWorkingDir() = ::testing::internal::FilePath::GetCurrentDir().string();
  }
}

void ParseFilteredGTestArgsLocked(int argc, const char* const* argv) {
  std::vector<std::string> owned_args;
  owned_args.reserve(argc > 0 ? static_cast<size_t>(argc) : 1);

  if (argc > 0 && argv != nullptr && argv[0] != nullptr && argv[0][0] != '\0') {
    owned_args.emplace_back(argv[0]);
  } else {
    owned_args.emplace_back("xctest");
  }

  if (argv != nullptr) {
    for (int i = 1; i < argc; ++i) {
      if (argv[i] != nullptr && std::strncmp(argv[i], "--gtest_", 8) == 0) {
        owned_args.emplace_back(argv[i]);
      }
    }
  }

  // Populate GoogleTest's g_argvs so GetCurrentExecutableName() reflects argv[0]
  // when resolving directory-mode output filenames.
  ::testing::internal::g_argvs = owned_args;
  CaptureInitialWorkingDirLocked();

  std::vector<char*> mutable_argv;
  mutable_argv.reserve(owned_args.size() + 1);
  for (std::string& arg : owned_args) {
    mutable_argv.push_back(&arg[0]);
  }
  mutable_argv.push_back(nullptr);

  int mutable_argc = static_cast<int>(owned_args.size());
  ::testing::internal::ParseGoogleTestFlagsOnly(&mutable_argc,
                                                mutable_argv.data());
}

void ResetFlagsFromEnvironmentLocked() {
  ::testing::internal::g_help_flag = false;
  GTEST_FLAG_SET(
      filter,
      ::testing::internal::StringFromGTestEnv("filter",
                                              ::testing::kUniversalFilter));
  GTEST_FLAG_SET(
      also_run_disabled_tests,
      ::testing::internal::BoolFromGTestEnv("also_run_disabled_tests", false));
  GTEST_FLAG_SET(
      output,
      ::testing::internal::StringFromGTestEnv(
          "output", ::testing::internal::OutputFlagAlsoCheckEnvVar().c_str()));
  GTEST_FLAG_SET(
      shard_index,
      ::testing::internal::Int32FromEnvOrDie(::testing::kTestShardIndex, -1));
  GTEST_FLAG_SET(
      total_shards,
      ::testing::internal::Int32FromEnvOrDie(::testing::kTestTotalShards, -1));
}

}  // namespace

extern "C" {

void gx_gtest_init(int argc, const char* const* argv) {
  std::lock_guard<std::mutex> lock(BridgeMutex());
  if (IsInitialized()) {
    return;
  }
  ParseFilteredGTestArgsLocked(argc, argv);
  IsInitialized() = true;
}

void gx_gtest_reinit_for_testing(int argc, const char* const* argv) {
  std::lock_guard<std::mutex> lock(BridgeMutex());
  ResetFlagsFromEnvironmentLocked();
  ParseFilteredGTestArgsLocked(argc, argv);
  IsInitialized() = true;
}

bool gx_gtest_filter_matches_test(const char* test_suite_name,
                                  const char* test_name) {
  if (test_suite_name == nullptr || test_name == nullptr) {
    return false;
  }
  std::lock_guard<std::mutex> lock(BridgeMutex());
  return ::testing::internal::UnitTestOptions::FilterMatchesTest(
      std::string(test_suite_name), std::string(test_name));
}

bool gx_gtest_is_filter_default(void) {
  std::lock_guard<std::mutex> lock(BridgeMutex());
  return GTEST_FLAG_GET(filter) == ::testing::kUniversalFilter;
}

char* gx_gtest_copy_current_filter(void) {
  std::lock_guard<std::mutex> lock(BridgeMutex());
  return strdup(GTEST_FLAG_GET(filter).c_str());
}

bool gx_gtest_also_run_disabled_tests(void) {
  std::lock_guard<std::mutex> lock(BridgeMutex());
  return GTEST_FLAG_GET(also_run_disabled_tests);
}

bool gx_gtest_should_shard(int32_t* out_total_shards,
                           int32_t* out_shard_index) {
  std::lock_guard<std::mutex> lock(BridgeMutex());
  const bool should_shard =
      ::testing::internal::ShouldShard(/*in_subprocess_for_death_test=*/false);
  if (should_shard) {
    if (out_total_shards != nullptr) {
      *out_total_shards = GTEST_FLAG_GET(total_shards);
    }
    if (out_shard_index != nullptr) {
      *out_shard_index = GTEST_FLAG_GET(shard_index);
    }
  } else {
    if (out_total_shards != nullptr) {
      *out_total_shards = -1;
    }
    if (out_shard_index != nullptr) {
      *out_shard_index = -1;
    }
  }
  return should_shard;
}

bool gx_gtest_should_run_on_shard(int32_t total_shards,
                                  int32_t shard_index,
                                  int32_t test_id) {
  return ::testing::internal::ShouldRunTestOnShard(total_shards, shard_index,
                                                   test_id);
}

void gx_gtest_write_shard_status_file_if_needed(void) {
  std::lock_guard<std::mutex> lock(BridgeMutex());
  ::testing::internal::WriteToShardStatusFileIfNeeded();
}

char* gx_gtest_copy_output_format(void) {
  std::lock_guard<std::mutex> lock(BridgeMutex());
  return strdup(::testing::internal::UnitTestOptions::GetOutputFormat().c_str());
}

char* gx_gtest_copy_output_spec(void) {
  std::lock_guard<std::mutex> lock(BridgeMutex());
  return strdup(GTEST_FLAG_GET(output).c_str());
}

char* gx_gtest_copy_output_target_path(bool* out_is_directory) {
  std::lock_guard<std::mutex> lock(BridgeMutex());
  if (out_is_directory != nullptr) {
    *out_is_directory = false;
  }

  const std::string output_spec = GTEST_FLAG_GET(output);
  const std::string format =
      ::testing::internal::UnitTestOptions::GetOutputFormat();
  if (output_spec.empty() || format.empty()) {
    return strdup("");
  }

  CaptureInitialWorkingDirLocked();
  const ::testing::internal::FilePath base_dir(
      InitialWorkingDir().empty()
          ? ::testing::internal::FilePath::GetCurrentDir().string()
          : InitialWorkingDir());

  const std::string::size_type colon_pos = output_spec.find(':');
  if (colon_pos != std::string::npos) {
    const std::string path_part = output_spec.substr(colon_pos + 1);
    const bool is_dir = path_part.empty() || path_part.back() == '/';
    if (is_dir) {
      if (out_is_directory != nullptr) {
        *out_is_directory = true;
      }
      ::testing::internal::FilePath dir_path(path_part);
      if (dir_path.IsEmpty()) {
        dir_path = base_dir;
      } else if (!dir_path.IsAbsolutePath() && !base_dir.IsEmpty()) {
        dir_path = ::testing::internal::FilePath::ConcatPaths(base_dir, dir_path);
      }
      const ::testing::internal::FilePath normalized =
          dir_path.IsRootDirectory() ? dir_path
                                     : dir_path.RemoveTrailingPathSeparator();
      return strdup(normalized.string().c_str());
    }
  }

  std::string resolved =
      ::testing::internal::UnitTestOptions::GetAbsolutePathToOutputFile();
  const ::testing::internal::FilePath resolved_path(resolved);
  if (!resolved_path.IsAbsolutePath() && !base_dir.IsEmpty()) {
    resolved =
        ::testing::internal::FilePath::ConcatPaths(base_dir, resolved_path)
            .string();
  }
  return strdup(resolved.c_str());
}

char* gx_gtest_copy_output_file_path(void) {
  std::lock_guard<std::mutex> lock(BridgeMutex());
  const std::string output_spec = GTEST_FLAG_GET(output);
  const std::string format =
      ::testing::internal::UnitTestOptions::GetOutputFormat();
  if (output_spec.empty() || format.empty()) {
    return strdup("");
  }

  CaptureInitialWorkingDirLocked();
  const ::testing::internal::FilePath base_dir(
      InitialWorkingDir().empty()
          ? ::testing::internal::FilePath::GetCurrentDir().string()
          : InitialWorkingDir());

  const std::string::size_type colon_pos = output_spec.find(':');
  if (colon_pos != std::string::npos) {
    const std::string path_part = output_spec.substr(colon_pos + 1);
    if (path_part.empty() || path_part.back() == '/') {
      ::testing::internal::FilePath dir_path(path_part);
      if (dir_path.IsEmpty()) {
        dir_path = base_dir;
      } else if (!dir_path.IsAbsolutePath() && !base_dir.IsEmpty()) {
        dir_path = ::testing::internal::FilePath::ConcatPaths(base_dir, dir_path);
      }
      const std::string resolved =
          ::testing::internal::FilePath::GenerateUniqueFileName(
              dir_path, ::testing::internal::GetCurrentExecutableName(),
              format.c_str())
              .string();
      return strdup(resolved.c_str());
    }
  }

  std::string resolved =
      ::testing::internal::UnitTestOptions::GetAbsolutePathToOutputFile();
  const ::testing::internal::FilePath resolved_path(resolved);
  if (!resolved_path.IsAbsolutePath() && !base_dir.IsEmpty()) {
    resolved =
        ::testing::internal::FilePath::ConcatPaths(base_dir, resolved_path)
            .string();
  }
  return strdup(resolved.c_str());
}

}  // extern "C"
