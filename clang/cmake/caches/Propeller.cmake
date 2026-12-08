# CMake cache for building Clang optimized with ThinLTO and Propeller
# (https://github.com/google/llvm-propeller), without PGO/FDO.
#
# Prerequisites:
#   - Linux `perf` with hardware branch sampling (e.g., Intel LBR or ARM SPE).
#   - `generate_propeller_profiles` built from https://github.com/google/llvm-propeller
#     (available in PATH or passed via -DPATH_TO_GENERATE_PROPELLER_PROFILES=...).
#
# Primary build target: `ninja propeller-opt-binary`
# Install/test targets: `propeller-opt-install`, `propeller-opt-install-distribution`,
#                       `propeller-opt-check-clang`, `propeller-opt-check-llvm`.

set(CMAKE_BUILD_TYPE RELEASE CACHE STRING "")

# Enable the 3-step Propeller pipeline in clang/CMakeLists.txt:
#   1) Build an annotated Clang with -fbasic-block-address-map + --build-id.
#   2) Sample that binary under `perf` while building Clang, and run
#      `generate_propeller_profiles` to emit cc_profile.txt / ld_profile.txt.
#   3) Rebuild Clang with basic block sections and symbol ordering applied.
set(CLANG_PROPELLER_INSTRUMENT ON CACHE BOOL "")

# Include LLD in the stage1 toolchain because ThinLTO Propeller builds rely on
# LLD's --lto-basic-block-address-map and --lto-basic-block-sections support.
set(LLVM_ENABLE_PROJECTS "clang;lld" CACHE STRING "")
set(LLVM_TARGETS_TO_BUILD Native CACHE STRING "")

# Projects and targets built in the annotated and final Propeller-optimized stages,
# and during the profile-collection Clang build. Override these when optimizing
# additional tools or narrowing the profiling workload.
set(CLANG_PROPELLER_INSTRUMENT_PROJECTS "clang" CACHE STRING "")
set(CLANG_PROPELLER_PROFILING_PROJECTS "clang" CACHE STRING "")
set(CLANG_PROPELLER_PROFILING_TARGETS "clang" CACHE STRING "")
set(CLANG_PROPELLER_TARGETS_TO_BUILD "${LLVM_TARGETS_TO_BUILD}" CACHE STRING "")

# Enable ThinLTO for the annotated and final Propeller-optimized builds while
# leaving the host/stage1 compiler non-LTO for faster initial bootstrapping.
set(CLANG_PROPELLER_ENABLE_LTO "THIN" CACHE STRING "")

# Optional extra compiler and linker flags forwarded to both the annotated
# (labels) build and the final Propeller-optimized build.
set(CLANG_PROPELLER_EXTRA_CMAKE_CC_FLAGS "" CACHE STRING "")
set(CLANG_PROPELLER_EXTRA_CMAKE_LINKER_FLAGS "" CACHE STRING "")

# Location of `generate_propeller_profiles` (resolved against PATH or the build
# directory if relative) and input profile format (`PERF_LBR` or `PERF_SPE`).
set(PATH_TO_GENERATE_PROPELLER_PROFILES "generate_propeller_profiles" CACHE STRING "")
set(CLANG_PROPELLER_PROFILE_TYPE "PERF_LBR" CACHE STRING "")

# Arguments passed to `perf` when sampling the profile-collection build. A
# fixed sample period (`-c 5000000`) bounds `propeller_perf.data` size, RAM
# usage, and single-threaded profile conversion time on high-core-count hosts.
set(PROPELLER_PERF_PROFILE_COLLECTION_PREFIX "record -e cycles:u -j any,u -c 5000000" CACHE STRING "")

# Toolchain distribution settings (used by propeller-opt-install-distribution).
set(LLVM_INSTALL_TOOLCHAIN_ONLY ON CACHE BOOL "")
set(LLVM_DISTRIBUTION_COMPONENTS
  clang
  clang-resource-headers
  CACHE STRING "")
