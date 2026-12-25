#ifndef GTEST_XCTEST_GTEST_BRIDGE_H_
#define GTEST_XCTEST_GTEST_BRIDGE_H_

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Note: Upstream GoogleTest (testing::*) is compiled with hidden visibility
// inside GTestBridge.cc so zero testing::* symbols are ever exported.
// Bridge entry points themselves use default visibility so Xcode's per-target
// prelinking (ld -r) can link GTestXCTestCore and GTestBridgeTests against GTestBridge.
#define GX_BRIDGE_INTERNAL

/// Initializes GoogleTest flag state from command-line arguments and environment
/// variables. Only arguments starting with "--gtest_" are forwarded to GoogleTest
/// so unrelated runner arguments (such as "--help") do not trigger GTest help
/// output or mutate process-global argv.
///
/// Safe to call multiple times; subsequent calls are no-ops unless
/// gx_gtest_reinit_for_testing() is used.
GX_BRIDGE_INTERNAL void gx_gtest_init(int argc, const char * const *argv);

/// Resets GoogleTest flag defaults from the current process environment and
/// re-parses the provided "--gtest_*" arguments. Intended for unit tests.
GX_BRIDGE_INTERNAL void gx_gtest_reinit_for_testing(int argc, const char * const *argv);

/// Returns true if the active GoogleTest filter matches the given
/// (test_suite_name, test_name) pair.
GX_BRIDGE_INTERNAL bool gx_gtest_filter_matches_test(const char *test_suite_name,
                                                     const char *test_name);

/// Returns true if the active GoogleTest filter is the default universal filter ("*").
GX_BRIDGE_INTERNAL bool gx_gtest_is_filter_default(void);

/// Returns a newly heap-allocated copy (via strdup) of the active GoogleTest
/// filter string. Caller owns the returned pointer and must release it with free().
GX_BRIDGE_INTERNAL char *gx_gtest_copy_current_filter(void);

/// Returns true if --gtest_also_run_disabled_tests or
/// GTEST_ALSO_RUN_DISABLED_TESTS is enabled.
GX_BRIDGE_INTERNAL bool gx_gtest_also_run_disabled_tests(void);

/// Checks whether sharding is active via GoogleTest's ShouldShard() logic.
/// If active (total_shards > 1), writes out_total_shards and out_shard_index
/// (when non-NULL) and returns true.
/// If sharding flags/env vars are invalid (e.g. index >= total or only one set),
/// GoogleTest prints an error and exits with EXIT_FAILURE.
GX_BRIDGE_INTERNAL bool gx_gtest_should_shard(int32_t *out_total_shards,
                                              int32_t *out_shard_index);

/// Delegates directly to GoogleTest's ShouldRunTestOnShard().
GX_BRIDGE_INTERNAL bool gx_gtest_should_run_on_shard(int32_t total_shards,
                                                     int32_t shard_index,
                                                     int32_t test_id);

/// Delegates directly to GoogleTest's WriteToShardStatusFileIfNeeded().
/// Creates/overwrites the file at GTEST_SHARD_STATUS_FILE when set.
GX_BRIDGE_INTERNAL void gx_gtest_write_shard_status_file_if_needed(void);

/// Returns a newly heap-allocated copy (via strdup) of the active GoogleTest
/// output format ("xml", "json", or "") via UnitTestOptions::GetOutputFormat().
/// Caller owns the returned pointer and must release it with free().
GX_BRIDGE_INTERNAL char *gx_gtest_copy_output_format(void);

/// Returns a newly heap-allocated copy (via strdup) of the raw configured
/// GoogleTest output flag (e.g. "xml:/tmp/reports/", "json:/tmp/out.json",
/// or ""). Caller owns the returned pointer and must release it with free().
GX_BRIDGE_INTERNAL char *gx_gtest_copy_output_spec(void);

/// Returns a newly heap-allocated copy (via strdup) of the resolved absolute
/// output file path via UnitTestOptions::GetAbsolutePathToOutputFile(), or ""
/// when no output format is configured. Caller owns the returned pointer and
/// must release it with free().
GX_BRIDGE_INTERNAL char *gx_gtest_copy_output_file_path(void);

/// Returns a newly heap-allocated copy (via strdup) of the resolved absolute
/// output target path without probing the filesystem in directory mode.
/// When the configured output spec denotes a directory (e.g. "xml:/tmp/dir/"
/// or "xml:"), sets *out_is_directory to true and returns the resolved
/// directory path; otherwise sets *out_is_directory to false and returns the
/// resolved file path (or "" when no output format is configured).
/// Caller owns the returned pointer and must release it with free().
GX_BRIDGE_INTERNAL char *gx_gtest_copy_output_target_path(bool *out_is_directory);

#ifdef __cplusplus
}  // extern "C"
#endif

#endif  // GTEST_XCTEST_GTEST_BRIDGE_H_
