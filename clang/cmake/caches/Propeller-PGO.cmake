# CMake cache for building Clang with the full 3-stage pipeline:
#   Stage 1             -> host toolchain + lld + llvm-profdata + runtimes
#   Stage 2 instrumented -> IR PGO instrumentation (with ThinLTO + LLD)
#   Stage 2 optimized   -> PGO-use + ThinLTO + Propeller (via Propeller.cmake)
#
# Prerequisites: same as Propeller.cmake (`perf` branch sampling and
# `generate_propeller_profiles`).
#
# Primary build target: `ninja stage2-propeller-opt-binary`
# Install/test targets: `stage2-propeller-opt-install`,
#                       `stage2-propeller-opt-install-distribution`,
#                       `stage2-propeller-opt-check-clang`.

set(PROPELLER_PGO_CMAKE_CACHE "PGO" CACHE STRING "")
set(LLVM_ENABLE_PROJECTS "clang;lld" CACHE STRING "")

# Enable ThinLTO and LLD across both stage2-instrumented and stage2 so the PGO
# training build matches the final LTO/Propeller optimization pipeline.
set(PGO_INSTRUMENT_LTO "THIN" CACHE STRING "")
set(BOOTSTRAP_LLVM_ENABLE_LLD ON CACHE BOOL "")
set(BOOTSTRAP_BOOTSTRAP_LLVM_ENABLE_LLD ON CACHE BOOL "")

# Activate Propeller only in stage2 (not stage1 or stage2-instrumented).
# stage1 and stage2-instrumented also validate and forward user Propeller
# overrides into stage2 via CLANG_BOOTSTRAP_PASSTHROUGH in clang/CMakeLists.txt.
set(BOOTSTRAP_BOOTSTRAP_CLANG_PROPELLER_INSTRUMENT ON CACHE BOOL "")

# Ensure stage2-instrumented compiles with -funique-internal-linkage-names so
# that internal-linkage function names recorded in clang.profdata match those in
# stage2's Propeller builds (which always enable -funique-internal-linkage-names).
# clang/CMakeLists.txt also guards this flag if BOOTSTRAP_CMAKE_{C,CXX}_FLAGS
# is overridden on the command line after `-C Propeller-PGO.cmake`.
foreach(_propeller_flag_var BOOTSTRAP_CMAKE_C_FLAGS BOOTSTRAP_CMAKE_CXX_FLAGS)
  if(DEFINED ${_propeller_flag_var} AND NOT "${${_propeller_flag_var}}" STREQUAL "")
    if(NOT "${${_propeller_flag_var}}" MATCHES "(^| )-funique-internal-linkage-names( |$)")
      set(${_propeller_flag_var}
        "${${_propeller_flag_var}} -funique-internal-linkage-names"
        CACHE STRING "" FORCE)
    endif()
  else()
    set(${_propeller_flag_var} "-funique-internal-linkage-names" CACHE STRING "")
  endif()
endforeach()
unset(_propeller_flag_var)

# Expose stage2 Propeller targets directly from the top-level build directory
# by forwarding `stage2-<target>` from stage1 to `stage2-instrumented`, which
# in turn delegates `<target>` to stage2 (see Propeller.cmake).
set(CLANG_BOOTSTRAP_TARGETS
  generate-profdata
  stage2-propeller-labels
  stage2-propeller-gen-profiles
  stage2-propeller-opt-binary
  stage2-propeller-opt-install
  stage2-propeller-opt-distribution
  stage2-propeller-opt-install-distribution
  stage2-propeller-opt-check-clang
  stage2-propeller-opt-check-llvm
  stage2-propeller-opt-check-all
  CACHE STRING "")
set(BOOTSTRAP_CLANG_BOOTSTRAP_TARGETS
  propeller-labels
  propeller-gen-profiles
  propeller-opt-binary
  propeller-opt-install
  propeller-opt-distribution
  propeller-opt-install-distribution
  propeller-opt-check-clang
  propeller-opt-check-llvm
  propeller-opt-check-all
  CACHE STRING "")

# Delegate stage2 configuration to Propeller.cmake via PGO.cmake's hook.
# Note: PGO-stage2-instrumented.cmake also includes PGO_BUILD_CONFIGURATION
# during stage2-instrumented configuration, where LLVM_BUILD_INSTRUMENTED=IR
# suppresses Propeller sub-builds until stage2 itself.
set(PGO_BUILD_CONFIGURATION
  ${CMAKE_CURRENT_LIST_DIR}/Propeller.cmake
  CACHE STRING "")
include(${CMAKE_CURRENT_LIST_DIR}/${PROPELLER_PGO_CMAKE_CACHE}.cmake)
