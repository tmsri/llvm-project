cmake_minimum_required(VERSION 3.31.0)
set(LLVM_SUBPROJECT_TITLE "Clang")

if(NOT DEFINED LLVM_COMMON_CMAKE_UTILS)
  set(LLVM_COMMON_CMAKE_UTILS ${CMAKE_CURRENT_SOURCE_DIR}/../cmake)
endif()
include(${LLVM_COMMON_CMAKE_UTILS}/Modules/CMakePolicy.cmake
  NO_POLICY_SCOPE)

# If we are not building as a part of LLVM, build Clang as an
# standalone project, using LLVM as an external library:
if(CMAKE_SOURCE_DIR STREQUAL CMAKE_CURRENT_SOURCE_DIR)
  project(Clang)
  set(CLANG_BUILT_STANDALONE TRUE)
endif()

# Make sure that our source directory is on the current cmake module path so that
# we can include cmake files from this directory.
list(INSERT CMAKE_MODULE_PATH 0
  "${CMAKE_CURRENT_SOURCE_DIR}/cmake/modules"
  "${LLVM_COMMON_CMAKE_UTILS}/Modules"
  )

# Must go below project(..)
include(GNUInstallDirs)
include(GetDarwinLinkerVersion)

if(CLANG_BUILT_STANDALONE)
  set(CMAKE_CXX_STANDARD 17 CACHE STRING "C++ standard to conform to")
  set(CMAKE_CXX_STANDARD_REQUIRED YES)
  set(CMAKE_CXX_EXTENSIONS NO)

  if(NOT MSVC_IDE)
    set(LLVM_ENABLE_ASSERTIONS ${ENABLE_ASSERTIONS}
      CACHE BOOL "Enable assertions")
    # Assertions should follow llvm-config's.
    mark_as_advanced(LLVM_ENABLE_ASSERTIONS)
  endif()

  find_package(LLVM REQUIRED HINTS "${LLVM_CMAKE_DIR}")
  list(APPEND CMAKE_MODULE_PATH "${LLVM_DIR}")

  # Turn into CACHE PATHs for overwritting
  set(LLVM_INCLUDE_DIRS ${LLVM_INCLUDE_DIRS} CACHE PATH "Path to llvm/include and any other header dirs needed")
  set(LLVM_BINARY_DIR "${LLVM_BINARY_DIR}" CACHE PATH "Path to LLVM build tree")
  set(LLVM_MAIN_SRC_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../llvm" CACHE PATH "Path to LLVM source tree")
  set(LLVM_TOOLS_BINARY_DIR "${LLVM_TOOLS_BINARY_DIR}" CACHE PATH "Path to llvm/bin")
  set(LLVM_LIBRARY_DIR "${LLVM_LIBRARY_DIR}" CACHE PATH "Path to llvm/lib")

  find_program(LLVM_TABLEGEN_EXE "llvm-tblgen" ${LLVM_TOOLS_BINARY_DIR}
    NO_DEFAULT_PATH)

  # They are used as destination of target generators.
  set(LLVM_RUNTIME_OUTPUT_INTDIR ${CMAKE_BINARY_DIR}/${CMAKE_CFG_INTDIR}/bin)
  set(LLVM_LIBRARY_OUTPUT_INTDIR ${CMAKE_BINARY_DIR}/${CMAKE_CFG_INTDIR}/lib${LLVM_LIBDIR_SUFFIX})
  if(WIN32 OR CYGWIN)
    # DLL platform -- put DLLs into bin.
    set(LLVM_SHLIB_OUTPUT_INTDIR ${LLVM_RUNTIME_OUTPUT_INTDIR})
  else()
    set(LLVM_SHLIB_OUTPUT_INTDIR ${LLVM_LIBRARY_OUTPUT_INTDIR})
  endif()

  option(LLVM_INSTALL_TOOLCHAIN_ONLY
    "Only include toolchain files in the 'install' target." OFF)

  option(LLVM_FORCE_USE_OLD_TOOLCHAIN
    "Set to ON to force using an old, unsupported host toolchain." OFF)
  option(CLANG_ENABLE_BOOTSTRAP "Generate the clang bootstrap target" OFF)
  option(LLVM_ENABLE_LIBXML2 "Use libxml2 if available." ON)

  separate_arguments(LLVM_DEFINITIONS_LIST NATIVE_COMMAND ${LLVM_DEFINITIONS})
  add_definitions(${LLVM_DEFINITIONS_LIST})
  list(APPEND CMAKE_REQUIRED_DEFINITIONS ${LLVM_DEFINITIONS_LIST})

  include(AddLLVM)
  include(TableGen)
  include(HandleLLVMOptions)
  include(VersionFromVCS)
  include(CheckAtomic)
  include(GetErrcMessages)
  include(LLVMDistributionSupport)

  if(CMAKE_CROSSCOMPILING)
    set(LLVM_USE_HOST_TOOLS ON)
    include(CrossCompile)
    llvm_create_cross_target(Clang NATIVE "" Release)
  endif()

  set(PACKAGE_VERSION "${LLVM_PACKAGE_VERSION}")
  set(BUG_REPORT_URL "${LLVM_PACKAGE_BUGREPORT}" CACHE STRING
    "Default URL where bug reports are to be submitted.")

  if (NOT DEFINED LLVM_INCLUDE_TESTS)
    set(LLVM_INCLUDE_TESTS ON)
  endif()

  include_directories(${LLVM_INCLUDE_DIRS})
  link_directories("${LLVM_LIBRARY_DIR}")

  set( CMAKE_RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/bin )
  set( CMAKE_LIBRARY_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/lib${LLVM_LIBDIR_SUFFIX} )
  set( CMAKE_ARCHIVE_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/lib${LLVM_LIBDIR_SUFFIX} )

  find_package(Python3 ${LLVM_MINIMUM_PYTHON_VERSION} REQUIRED
    COMPONENTS Interpreter)

  if(LLVM_INCLUDE_TESTS)
    # Check prebuilt llvm/utils.
    if(EXISTS ${LLVM_TOOLS_BINARY_DIR}/FileCheck${CMAKE_EXECUTABLE_SUFFIX}
        AND EXISTS ${LLVM_TOOLS_BINARY_DIR}/count${CMAKE_EXECUTABLE_SUFFIX}
        AND EXISTS ${LLVM_TOOLS_BINARY_DIR}/not${CMAKE_EXECUTABLE_SUFFIX})
      set(LLVM_UTILS_PROVIDED ON)
    endif()

    # Seek installed Lit.
    find_program(LLVM_LIT
                 NAMES llvm-lit lit.py lit
                 PATHS "${LLVM_MAIN_SRC_DIR}/utils/lit"
                 DOC "Path to lit.py")

    if(EXISTS ${LLVM_MAIN_SRC_DIR}/utils/lit/lit.py)
      # Note: path not really used, except for checking if lit was found
      if(EXISTS ${LLVM_MAIN_SRC_DIR}/utils/llvm-lit)
        add_subdirectory(${LLVM_MAIN_SRC_DIR}/utils/llvm-lit utils/llvm-lit)
      endif()
      if(NOT LLVM_UTILS_PROVIDED)
        add_subdirectory(${LLVM_MAIN_SRC_DIR}/utils/FileCheck utils/FileCheck)
        add_subdirectory(${LLVM_MAIN_SRC_DIR}/utils/count utils/count)
        add_subdirectory(${LLVM_MAIN_SRC_DIR}/utils/not utils/not)
        set(LLVM_UTILS_PROVIDED ON)
        set(CLANG_TEST_DEPS FileCheck count not)
      endif()
    endif()

    if (NOT TARGET llvm_gtest)
        message(FATAL_ERROR "llvm-gtest not found. Please install llvm-gtest or disable tests with -DLLVM_INCLUDE_TESTS=OFF")
    endif()

    if(LLVM_LIT)
      # Define the default arguments to use with 'lit', and an option for the user
      # to override.
      set(LIT_ARGS_DEFAULT "-sv")
      if (MSVC OR XCODE)
        set(LIT_ARGS_DEFAULT "${LIT_ARGS_DEFAULT} --no-progress-bar")
      endif()
      set(LLVM_LIT_ARGS "${LIT_ARGS_DEFAULT}" CACHE STRING "Default options for lit")

      get_errc_messages(LLVM_LIT_ERRC_MESSAGES)

      # On Win32 hosts, provide an option to specify the path to the Unix tools.
      if( WIN32 AND NOT CYGWIN )
        set(LLVM_LIT_TOOLS_DIR "" CACHE PATH "Path to Unix tools for Windows")
      endif()
    else()
      set(LLVM_INCLUDE_TESTS OFF)
    endif()

    umbrella_lit_testsuite_begin(check-all)

    # If LLVM was built with Z3, check if we still have the headers around.
    # They are used by a few tests.
    if (LLVM_WITH_Z3)
      find_package(Z3 4.8.9)
    endif()
  endif() # LLVM_INCLUDE_TESTS
endif() # standalone

# This allows disabling clang's XML dependency even if LLVM finds libxml2.
# By default, clang depends on libxml2 if LLVM does.
option(CLANG_ENABLE_LIBXML2 "Whether libclang may depend on libxml2"
       ${LLVM_ENABLE_LIBXML2})

if(CLANG_ENABLE_LIBXML2)
  # Don't look for libxml if we're using MSan, since uninstrumented third party
  # code may call MSan interceptors like strlen, leading to false positives.
  if(NOT LLVM_USE_SANITIZER MATCHES "Memory.*")
    set (LIBXML2_FOUND 0)
    find_package(LibXml2 2.5.3 QUIET)
    if (LIBXML2_FOUND)
      set(CLANG_HAVE_LIBXML 1)
    endif()
  endif()
endif()

# Standalone builds don't inherit this flag from the llvm/CMakeLists, so set it
# here.
if(CLANG_BUILT_STANDALONE)
  option(CLANG_ENABLE_CIR "Build ClangIR support into the compiler" OFF)
endif()

if(CLANG_ENABLE_CIR)
  if (CLANG_BUILT_STANDALONE)
    message(FATAL_ERROR
      "ClangIR is not yet supported in the standalone build.")
  endif()
  if (NOT "mlir" IN_LIST LLVM_ENABLE_PROJECTS)
    message(FATAL_ERROR
      "Cannot build ClangIR without MLIR enabled")
  endif()
  # Number of translation units the TableGen-generated CIR operation
  # definitions are split into. Shared by the CIROps.td TableGen invocations
  # and the MLIRCIR library sources.
  set(CLANG_CIR_OP_SHARD_COUNT 8)
endif()

include(CheckIncludeFile)
check_include_file(sys/resource.h CLANG_HAVE_RLIMITS)

# This check requires _GNU_SOURCE on linux
check_include_file(dlfcn.h CLANG_HAVE_DLFCN_H)
if( CLANG_HAVE_DLFCN_H )
  include(CMakePushCheckState)
  include(CheckLibraryExists)
  include(CheckSymbolExists)
  check_library_exists(dl dlopen "" HAVE_LIBDL)
  cmake_push_check_state()
  if( HAVE_LIBDL )
    list(APPEND CMAKE_REQUIRED_LIBRARIES dl)
  endif()
  list(APPEND CMAKE_REQUIRED_DEFINITIONS -D_GNU_SOURCE)
  check_symbol_exists(dladdr dlfcn.h CLANG_HAVE_DLADDR)
  cmake_pop_check_state()
endif()

if(NOT DEFINED CLANG_HAVE_EMUTLS_GET_ADDRESS)
  include(CheckCXXSourceCompiles)
  check_cxx_source_compiles([[
    extern "C" void *__emutls_get_address(void *);
    int main() {
      return __emutls_get_address((void *)0) != (void *)0;
    }
  ]] CLANG_HAVE_EMUTLS_GET_ADDRESS)
endif()

set(CLANG_RESOURCE_DIR "" CACHE STRING
  "Relative directory from the Clang binary to its resource files.")

set(C_INCLUDE_DIRS "" CACHE STRING
  "Colon separated list of directories clang will search for headers.")

set(USE_DEPRECATED_GCC_INSTALL_PREFIX OFF CACHE BOOL "Temporary workaround before GCC_INSTALL_PREFIX is completely removed")
set(GCC_INSTALL_PREFIX "" CACHE PATH "Directory where gcc is installed." )
set(DEFAULT_SYSROOT "" CACHE STRING
  "Default <path> to all compiler invocations for --sysroot=<path>." )
if(GCC_INSTALL_PREFIX AND NOT USE_DEPRECATED_GCC_INSTALL_PREFIX)
  message(FATAL_ERROR "GCC_INSTALL_PREFIX is deprecated and will be removed. Use "
    "configuration files (https://clang.llvm.org/docs/UsersManual.html#configuration-files)"
    "to specify the default --gcc-install-dir= or --gcc-triple=. --gcc-toolchain= is discouraged. "
    "See https://github.com/llvm/llvm-project/pull/77537 for detail.")
endif()

cmake_dependent_option(CLANG_USE_XCSELECT "Use libxcselect to find the macOS SDK." OFF "APPLE" OFF)

if(CLANG_USE_XCSELECT)
  if(DEFAULT_SYSROOT)
    message(FATAL_ERROR "Setting DEFAULT_SYSROOT is incompatible with CLANG_USE_XCSELECT.")
  endif()

  check_include_file(xcselect.h CLANG_HAVE_XCSELECT_H)
  if(NOT CLANG_HAVE_XCSELECT_H)
    message(FATAL_ERROR "CLANG_USE_XCSELECT is enabled but xcselect.h was not found.")
  endif()

  include(CheckSymbolExists)
  list(APPEND CMAKE_REQUIRED_LIBRARIES xcselect)
  check_symbol_exists(xcselect_host_sdk_path xcselect.h CLANG_HAVE_XCSELECT_HOST_SDK_PATH)
  list(REMOVE_ITEM CMAKE_REQUIRED_LIBRARIES xcselect)

  if(NOT CLANG_HAVE_XCSELECT_HOST_SDK_PATH)
    message(FATAL_ERROR "CLANG_USE_XCSELECT is enabled but either libxcselect is not available "
      "or it is missing xcselect_host_sdk_path.")
  endif()

  set(XCSELECT_VALID_POLICIES LATEST MATCHING_ONLY MATCHING_PREFERRED)
  set(CLANG_XCSELECT_HOST_SDK_POLICY "LATEST" CACHE STRING
    "Policy to use for xcselect. One of: ${XCSELECT_VALID_POLICIES}")
  set_property(CACHE CLANG_XCSELECT_HOST_SDK_POLICY PROPERTY STRINGS ${XCSELECT_VALID_POLICIES})
  string(TOUPPER ${CLANG_XCSELECT_HOST_SDK_POLICY} CLANG_XCSELECT_HOST_SDK_POLICY)
  list(JOIN XCSELECT_VALID_POLICIES "|" XCSELECT_POLICY_REGEX)

  if(NOT CLANG_XCSELECT_HOST_SDK_POLICY MATCHES "^XCSELECT_HOST_SDK_POLICY_(${XCSELECT_POLICY_REGEX})$")
    if(NOT CLANG_XCSELECT_HOST_SDK_POLICY IN_LIST XCSELECT_VALID_POLICIES)
      message(FATAL_ERROR
        "CLANG_XCSELECT_HOST_SDK_POLICY (${CLANG_XCSELECT_HOST_SDK_POLICY}) must be one of: ${XCSELECT_VALID_POLICIES}")
    endif()
    set(CLANG_XCSELECT_HOST_SDK_POLICY "XCSELECT_HOST_SDK_POLICY_${CLANG_XCSELECT_HOST_SDK_POLICY}")
  endif()
endif()

set(ENABLE_LINKER_BUILD_ID OFF CACHE BOOL "pass --build-id to ld")

set(ENABLE_X86_RELAX_RELOCATIONS ON CACHE BOOL
    "enable x86 relax relocations by default")

set(PPC_LINUX_DEFAULT_IEEELONGDOUBLE OFF CACHE BOOL
    "Enable IEEE binary128 as default long double format on PowerPC Linux.")

set(CLANG_SPAWN_CC1 OFF CACHE BOOL
    "Whether clang should use a new process for the CC1 invocation")

option(CLANG_DEFAULT_PIE_ON_LINUX "Default to -fPIE and -pie on linux-gnu" ON)

set(CLANG_DEFAULT_LINKER "" CACHE STRING
  "Default linker to use (linker name or absolute path, empty for platform default)")

set(CLANG_DEFAULT_CXX_STDLIB "" CACHE STRING
  "Default C++ stdlib to use (\"libstdc++\" or \"libc++\", empty for platform default")
if (NOT(CLANG_DEFAULT_CXX_STDLIB STREQUAL "" OR
        CLANG_DEFAULT_CXX_STDLIB STREQUAL "libstdc++" OR
        CLANG_DEFAULT_CXX_STDLIB STREQUAL "libc++"))
  message(WARNING "Resetting default C++ stdlib to use platform default")
  set(CLANG_DEFAULT_CXX_STDLIB "" CACHE STRING
    "Default C++ stdlib to use (\"libstdc++\" or \"libc++\", empty for platform default" FORCE)
endif()

set(CLANG_DEFAULT_RTLIB "" CACHE STRING
  "Default runtime library to use (\"none\", \"libgcc\" or \"compiler-rt\", empty for platform default)")
if (NOT(CLANG_DEFAULT_RTLIB STREQUAL "" OR
        CLANG_DEFAULT_RTLIB STREQUAL "none" OR
        CLANG_DEFAULT_RTLIB STREQUAL "libgcc" OR
        CLANG_DEFAULT_RTLIB STREQUAL "compiler-rt"))
  message(WARNING "Resetting default rtlib to use platform default")
  set(CLANG_DEFAULT_RTLIB "" CACHE STRING
    "Default runtime library to use (\"none\", \"libgcc\" or \"compiler-rt\", empty for platform default)" FORCE)
endif()

set(CLANG_DEFAULT_UNWINDLIB "" CACHE STRING
  "Default unwind library to use (\"none\" \"libgcc\" or \"libunwind\", empty to match runtime library.)")
if (CLANG_DEFAULT_UNWINDLIB STREQUAL "")
  if (CLANG_DEFAULT_RTLIB STREQUAL "libgcc")
    set (CLANG_DEFAULT_UNWINDLIB "libgcc" CACHE STRING "" FORCE)
  endif()
endif()

if (NOT(CLANG_DEFAULT_UNWINDLIB STREQUAL "" OR
        CLANG_DEFAULT_UNWINDLIB STREQUAL "none" OR
        CLANG_DEFAULT_UNWINDLIB STREQUAL "libgcc" OR
        CLANG_DEFAULT_UNWINDLIB STREQUAL "libunwind"))
  message(WARNING "Resetting default unwindlib to use platform default")
  set(CLANG_DEFAULT_UNWINDLIB "" CACHE STRING
    "Default unwind library to use (\"none\" \"libgcc\" or \"libunwind\", empty to match runtime library.)" FORCE)
endif()

set(CLANG_DEFAULT_OBJCOPY "objcopy" CACHE STRING
  "Default objcopy executable to use.")

set(CLANG_DEFAULT_OPENMP_RUNTIME "libomp" CACHE STRING
  "Default OpenMP runtime used by -fopenmp.")

set(CLANG_SYSTEMZ_DEFAULT_ARCH "z10" CACHE STRING "SystemZ Default Arch")

set(CLANG_VENDOR ${PACKAGE_VENDOR} CACHE STRING
  "Vendor-specific text for showing with version information.")

set(CLANG_REPOSITORY_STRING "" CACHE STRING
  "Vendor-specific text for showing the repository the source is taken from.")

if(CLANG_REPOSITORY_STRING)
  add_definitions(-DCLANG_REPOSITORY_STRING="${CLANG_REPOSITORY_STRING}")
endif()

set(CLANG_VENDOR_UTI "org.llvm.clang" CACHE STRING
  "Vendor-specific uti.")

set(CLANG_PYTHON_BINDINGS_VERSIONS "" CACHE STRING
    "Python versions to install libclang python bindings for")

if(LLVM_LINK_LLVM_DYLIB AND NOT MSVC)
  # We can't rely on default visibility with MSVC. libClang should have its own
  # annotation (CLANG_ABI) and have its API properly annotated for exports on
  # Windows too. See https://github.com/llvm/llvm-project/issues/238871
  set(CLANG_LINK_CLANG_DYLIB_DEFAULT 1)
else()
  set(CLANG_LINK_CLANG_DYLIB_DEFAULT 0)
endif()
set(CLANG_LINK_CLANG_DYLIB ${CLANG_LINK_CLANG_DYLIB_DEFAULT} CACHE BOOL
    "Link tools against libclang-cpp.so")

if (NOT LLVM_LINK_LLVM_DYLIB AND CLANG_LINK_CLANG_DYLIB)
  message(FATAL_ERROR "Cannot set CLANG_LINK_CLANG_DYLIB=ON when "
                      "LLVM_LINK_LLVM_DYLIB=OFF")
endif()

# Whether CLANG_ABI and related macros annotate clang's public interface.
# Work to support this configuration is ongoing.
# See https://github.com/llvm/llvm-project/issues/238871
if((WIN32 AND NOT MINGW) AND CLANG_LINK_CLANG_DYLIB)
  set(CLANG_ENABLE_CLANG_EXPORT_ANNOTATIONS ON)
  set(CLANG_COMPONENT_LIB_DEFINITIONS CLANG_EXPORTS)
else()
  set(CLANG_ENABLE_CLANG_EXPORT_ANNOTATIONS OFF)
  set(CLANG_COMPONENT_LIB_DEFINITIONS "")
endif()

# The libdir suffix must exactly match whatever LLVM's configuration used.
set(CLANG_LIBDIR_SUFFIX "${LLVM_LIBDIR_SUFFIX}")

set(CLANG_TOOLS_INSTALL_DIR "${CMAKE_INSTALL_BINDIR}" CACHE PATH
    "Path for binary subdirectory (defaults to '${CMAKE_INSTALL_BINDIR}')")
mark_as_advanced(CLANG_TOOLS_INSTALL_DIR)

set(CLANG_SOURCE_DIR ${CMAKE_CURRENT_SOURCE_DIR})
set(CLANG_BINARY_DIR ${CMAKE_CURRENT_BINARY_DIR})

if( CMAKE_SOURCE_DIR STREQUAL CMAKE_BINARY_DIR AND NOT MSVC_IDE )
  message(FATAL_ERROR "In-source builds are not allowed. "
"Please create a directory and run cmake "
"from there, passing the path to this source directory as the last argument. "
"This process created the file `CMakeCache.txt' and the directory "
"`CMakeFiles'. Please delete them.")
endif()

# If CLANG_VERSION_* is specified, use it, if not use LLVM_VERSION_*.
if(NOT DEFINED CLANG_VERSION_MAJOR)
  set(CLANG_VERSION_MAJOR ${LLVM_VERSION_MAJOR})
endif()
if(NOT DEFINED CLANG_VERSION_MINOR)
  set(CLANG_VERSION_MINOR ${LLVM_VERSION_MINOR})
endif()
if(NOT DEFINED CLANG_VERSION_PATCHLEVEL)
  set(CLANG_VERSION_PATCHLEVEL ${LLVM_VERSION_PATCH})
endif()
if(NOT DEFINED CLANG_VERSION_SUFFIX)
  set(CLANG_VERSION_SUFFIX ${LLVM_VERSION_SUFFIX})
endif()
set(CLANG_VERSION "${CLANG_VERSION_MAJOR}.${CLANG_VERSION_MINOR}.${CLANG_VERSION_PATCHLEVEL}${CLANG_VERSION_SUFFIX}")
set(MAX_CLANG_ABI_COMPAT_VERSION "${LLVM_VERSION_MAJOR}")
message(STATUS "Clang version: ${CLANG_VERSION}")

# Configure the Version.inc file.
configure_file(
  ${CMAKE_CURRENT_SOURCE_DIR}/include/clang/Basic/Version.inc.in
  ${CMAKE_CURRENT_BINARY_DIR}/include/clang/Basic/Version.inc)

# Add appropriate flags for GCC
if (LLVM_COMPILER_IS_GCC_COMPATIBLE)
  set(CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS} -fno-common")

  # Enable -pedantic for Clang even if it's not enabled for LLVM.
  if (NOT LLVM_ENABLE_PEDANTIC)
    set(CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS} -pedantic -Wno-long-long")
  endif ()

  if (CMAKE_CXX_COMPILER_ID MATCHES "Clang")
    set(CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS} -Wno-nested-anon-types" )
  endif ()
endif ()

# Determine HOST_LINK_VERSION on Darwin.
set(HOST_LINK_VERSION "" CACHE STRING "Host linker version on Darwin")
get_filename_component(CLANG_LINKER_NAME "${CMAKE_LINKER}" NAME)
if (APPLE AND NOT HOST_LINK_VERSION AND NOT CLANG_LINKER_NAME MATCHES "lld")
  get_darwin_linker_version(HOST_LINK_VERSION)
  set(HOST_LINK_VERSION "${HOST_LINK_VERSION}" CACHE STRING "Host linker version on Darwin" FORCE)
endif()
unset(CLANG_LINKER_NAME)
if (HOST_LINK_VERSION)
  message(STATUS "Host linker version: ${HOST_LINK_VERSION}")
endif()

include(AddClang)

set(CMAKE_INCLUDE_CURRENT_DIR ON)

include_directories(BEFORE
  ${CMAKE_CURRENT_BINARY_DIR}/include
  ${CMAKE_CURRENT_SOURCE_DIR}/include
  )

if (NOT LLVM_INSTALL_TOOLCHAIN_ONLY)
  install(DIRECTORY include/clang include/clang-c
    DESTINATION "${CMAKE_INSTALL_INCLUDEDIR}"
    COMPONENT clang-headers
    FILES_MATCHING
    PATTERN "*.def"
    PATTERN "*.h"
    PATTERN "config.h" EXCLUDE
    )

  install(DIRECTORY ${CMAKE_CURRENT_BINARY_DIR}/include/clang
    DESTINATION "${CMAKE_INSTALL_INCLUDEDIR}"
    COMPONENT clang-headers
    FILES_MATCHING
    PATTERN "CMakeFiles" EXCLUDE
    PATTERN "*.inc"
    PATTERN "*.h"
    )

  # Installing the headers needs to depend on generating any public
  # tablegen'd headers.
  add_custom_target(clang-headers DEPENDS clang-tablegen-targets)
  set_target_properties(clang-headers PROPERTIES FOLDER "Clang/Resources")
  if(NOT LLVM_ENABLE_IDE)
    add_llvm_install_targets(install-clang-headers
                             DEPENDS clang-headers
                             COMPONENT clang-headers)
  endif()

  add_custom_target(bash-autocomplete DEPENDS utils/bash-autocomplete.sh)
  set_target_properties(bash-autocomplete PROPERTIES FOLDER "Clang/Misc")
  install(FILES utils/bash-autocomplete.sh
          DESTINATION "${CMAKE_INSTALL_DATADIR}/clang"
          COMPONENT bash-autocomplete)
  if(NOT LLVM_ENABLE_IDE)
    add_llvm_install_targets(install-bash-autocomplete
                             DEPENDS bash-autocomplete
                             COMPONENT bash-autocomplete)
  endif()
endif()

option(CLANG_BUILD_TOOLS
  "Build the Clang tools. If OFF, just generate build targets." ON)

if(LLVM_ENABLE_PLUGINS OR LLVM_EXPORT_SYMBOLS_FOR_PLUGINS)
  set(HAVE_CLANG_PLUGIN_SUPPORT ON)
else()
  set(HAVE_CLANG_PLUGIN_SUPPORT OFF)
endif()
CMAKE_DEPENDENT_OPTION(CLANG_PLUGIN_SUPPORT
  "Build clang with plugin support" ON
  "HAVE_CLANG_PLUGIN_SUPPORT" OFF)

# If libstdc++ is statically linked, clang-repl needs to statically link libstdc++
# itself, which is not possible in many platforms because of current limitations in
# JIT stack. (more platforms need to be supported by JITLink)
if(NOT LLVM_STATIC_LINK_CXX_STDLIB)
  set(HAVE_CLANG_REPL_SUPPORT ON)
endif()

option(CLANG_ENABLE_OBJC_REWRITER "Build the Objective-C rewriter tool" OFF)

option(CLANG_ENABLE_STATIC_ANALYZER
  "Include static analyzer in clang binary." ON)

option(CLANG_ENABLE_PROTO_FUZZER "Build Clang protobuf fuzzer." OFF)

option(CLANG_USE_EXPERIMENTAL_CONST_INTERP
  "Use the new experimental constant interpreter for compile-time evaluation." OFF)

if (DEFINED CLANG_ENABLE_ARCMT)
  set(CLANG_ENABLE_OBJC_REWRITER ${CLANG_ENABLE_ARCMT})
  message(DEPRECATION "'CLANG_ENABLE_ARCMT' is deprecated as ARCMigrate has been removed from Clang. Please use 'CLANG_ENABLE_OBJC_REWRITER' instead to enable or disable the Objective-C rewriter.")
endif()

# This option is a stop-gap, we should commit to removing this as
# soon as possible. See discussion:
# https://discourse.llvm.org/t/rationale-for-removing-versioned-libclang-middle-ground-to-keep-it-behind-option/
option(CLANG_FORCE_MATCHING_LIBCLANG_SOVERSION
  "Force the SOVERSION of libclang to be equal to CLANG_MAJOR" ON)

# Clang version information
set(CLANG_EXECUTABLE_VERSION
    "${CLANG_VERSION_MAJOR}" CACHE STRING
    "Major version number that will be appended to the clang executable name")
set(LIBCLANG_LIBRARY_VERSION
    "${CLANG_VERSION_MAJOR}" CACHE STRING
    "Major version number that will be appended to the libclang library")
mark_as_advanced(CLANG_EXECUTABLE_VERSION LIBCLANG_LIBRARY_VERSION)

option(CLANG_INCLUDE_TESTS
       "Generate build targets for the Clang unit tests."
       ${LLVM_INCLUDE_TESTS})

add_subdirectory(utils/TableGen)

# Export CLANG_TABLEGEN_EXE for use by flang docs.
set(CLANG_TABLEGEN_EXE "${CLANG_TABLEGEN_EXE}" CACHE INTERNAL "")

add_subdirectory(include)

# All targets below may depend on all tablegen'd files.
get_property(CLANG_TABLEGEN_TARGETS GLOBAL PROPERTY CLANG_TABLEGEN_TARGETS)
add_custom_target(clang-tablegen-targets
  DEPENDS
  omp_gen
  ClangDriverOptions
  ${CLANG_TABLEGEN_TARGETS})
set_target_properties(clang-tablegen-targets PROPERTIES FOLDER "Clang/Tablegenning/Targets")
list(APPEND LLVM_COMMON_DEPENDS clang-tablegen-targets)

# Force target to be built as soon as possible. Clang modules builds depend
# header-wise on it as they ship all headers from the umbrella folders. Building
# an entire module might include header, which depends on intrinsics_gen.
if(LLVM_ENABLE_MODULES)
  list(APPEND LLVM_COMMON_DEPENDS intrinsics_gen)
endif()

add_subdirectory(lib)
add_subdirectory(tools)
add_subdirectory(runtime)

option(CLANG_BUILD_EXAMPLES "Build CLANG example programs by default." OFF)
option(CLANG_INCLUDE_EXAMPLES
       "Generate build targets for the Clang examples."
       ${LLVM_INCLUDE_EXAMPLES})
if (CLANG_INCLUDE_EXAMPLES)
  add_subdirectory(examples)
endif()

if(APPLE)
  # this line is needed as a cleanup to ensure that any CMakeCaches with the old
  # default value get updated to the new default.
  if(CLANG_ORDER_FILE STREQUAL "")
    unset(CLANG_ORDER_FILE CACHE)
    unset(CLANG_ORDER_FILE)
  endif()


  set(CLANG_ORDER_FILE ${CMAKE_CURRENT_BINARY_DIR}/clang.order CACHE FILEPATH
    "Order file to use when compiling clang in order to improve startup time (Darwin Only - requires ld64).")

  if(NOT EXISTS ${CLANG_ORDER_FILE})
    string(FIND "${CLANG_ORDER_FILE}" "${CMAKE_CURRENT_BINARY_DIR}" PATH_START)
    if(PATH_START EQUAL 0)
      file(WRITE ${CLANG_ORDER_FILE} "\n")
    else()
      message(FATAL_ERROR "Specified order file '${CLANG_ORDER_FILE}' does not exist.")
    endif()
  endif()
endif()


if( CLANG_INCLUDE_TESTS )
  find_package(Perl)

  add_subdirectory(unittests)
  list(APPEND CLANG_TEST_DEPS ClangUnitTests)
  list(APPEND CLANG_TEST_PARAMS
    clang_unit_site_config=${CMAKE_CURRENT_BINARY_DIR}/test/Unit/lit.site.cfg
  )
  add_subdirectory(test)
  add_subdirectory(bindings/python/tests)

  if(CLANG_BUILT_STANDALONE)
    umbrella_lit_testsuite_end(check-all)
  endif()
endif()

add_subdirectory(utils/perf-training)

option(CLANG_INCLUDE_DOCS "Generate build targets for the Clang docs."
  ${LLVM_INCLUDE_DOCS})
if( CLANG_INCLUDE_DOCS )
  add_subdirectory(docs)
endif()

# Custom target to install all clang libraries.
add_custom_target(clang-libraries)
set_target_properties(clang-libraries PROPERTIES FOLDER "Clang/Install")

if(NOT LLVM_ENABLE_IDE)
  add_llvm_install_targets(install-clang-libraries
                           DEPENDS clang-libraries
                           COMPONENT clang-libraries)
endif()

get_property(CLANG_LIBS GLOBAL PROPERTY CLANG_LIBS)
if(CLANG_LIBS)
  list(REMOVE_DUPLICATES CLANG_LIBS)
  foreach(lib ${CLANG_LIBS})
    add_dependencies(clang-libraries ${lib})
    if(NOT LLVM_ENABLE_IDE)
      add_dependencies(install-clang-libraries install-${lib})
      add_dependencies(install-clang-libraries-stripped install-${lib}-stripped)
    endif()
  endforeach()
endif()

# ClangIR's MLIR dependency is excluded from the aggregate build and install.
# Promote and install only the MLIR targets reachable from Clang's SDK, along
# with the headers needed to consume those targets. If Clang itself is an
# implicit Flang dependency, Flang packages the required targets instead.
if(CLANG_ENABLE_CIR AND "mlir" IN_LIST LLVM_DEPENDENCY_ONLY_PROJECTS AND
   NOT "clang" IN_LIST LLVM_DEPENDENCY_ONLY_PROJECTS)
  get_property(clang_exports GLOBAL PROPERTY CLANG_EXPORTS)
  llvm_install_dependency_target_closure(
    PROJECT Clang
    COMPONENT clang-dependencies
    ROOT_TARGETS ${clang_exports})

  if(NOT LLVM_INSTALL_TOOLCHAIN_ONLY)
    get_target_property(mlir_source_dir mlir-headers SOURCE_DIR)
    get_target_property(mlir_binary_dir mlir-headers BINARY_DIR)
    install(DIRECTORY
      "${mlir_source_dir}/include/mlir"
      "${mlir_source_dir}/include/mlir-c"
      "${mlir_binary_dir}/include/mlir"
      "${mlir_binary_dir}/include/mlir-c"
      DESTINATION "${CMAKE_INSTALL_INCLUDEDIR}"
      COMPONENT clang-dependency-headers
      OPTIONAL
      FILES_MATCHING
      PATTERN "*.def"
      PATTERN "*.h"
      PATTERN "*.gen"
      PATTERN "*.inc"
      PATTERN "*.td"
      PATTERN "CMakeFiles" EXCLUDE)
  endif()
  if(NOT LLVM_ENABLE_IDE)
    add_llvm_install_targets(install-clang-dependency-headers
      DEPENDS clang-dependencies COMPONENT clang-dependency-headers)
  endif()
endif()

add_subdirectory(cmake/modules)

if(CLANG_STAGE)
  message(STATUS "Setting current clang stage to: ${CLANG_STAGE}")
endif()

# Validate Propeller prerequisites (`perf` branch sampling and
# `generate_propeller_profiles`) upfront before bootstrap configuration so
# multi-stage builds (Propeller-PGO.cmake) fail fast before building stage1/IR,
# and normalize any relative PATH_TO_GENERATE_PROPELLER_PROFILES before it is
# forwarded into nested bootstrap build directories.
if ((CLANG_PROPELLER_INSTRUMENT AND NOT LLVM_BUILD_INSTRUMENTED) OR
    BOOTSTRAP_BOOTSTRAP_CLANG_PROPELLER_INSTRUMENT)
  find_program(PERF_EXECUTABLE perf)
  if (NOT PERF_EXECUTABLE)
    message(FATAL_ERROR "perf is not installed/available on this system")
  endif()
  if (DEFINED PROPELLER_PERF_PROFILE_COLLECTION_PREFIX AND
      NOT "${PROPELLER_PERF_PROFILE_COLLECTION_PREFIX}" STREQUAL "")
    set(_propeller_perf_prefix "${PROPELLER_PERF_PROFILE_COLLECTION_PREFIX}")
  elseif (DEFINED BOOTSTRAP_BOOTSTRAP_PROPELLER_PERF_PROFILE_COLLECTION_PREFIX AND
          NOT "${BOOTSTRAP_BOOTSTRAP_PROPELLER_PERF_PROFILE_COLLECTION_PREFIX}" STREQUAL "")
    set(_propeller_perf_prefix "${BOOTSTRAP_BOOTSTRAP_PROPELLER_PERF_PROFILE_COLLECTION_PREFIX}")
  else()
    set(_propeller_perf_prefix "record -e cycles:u -j any,u -c 5000000")
  endif()
  set(_propeller_perf_args "${_propeller_perf_prefix}")
  separate_arguments(_propeller_perf_args UNIX_COMMAND "${_propeller_perf_args}")
  execute_process(
    COMMAND ${PERF_EXECUTABLE} ${_propeller_perf_args} -o /dev/null -- true
    RESULT_VARIABLE _propeller_perf_status
    OUTPUT_QUIET
    ERROR_QUIET
  )
  if (_propeller_perf_status)
    message(FATAL_ERROR "perf with branch sampling (${_propeller_perf_prefix}) is not available on this system")
  else()
    message(STATUS "perf is available and supports branch sampling")
  endif()

  # Resolve `generate_propeller_profiles` from (1) an explicit absolute path,
  # (2) a path relative to the current build directory, or (3) PATH.
  set(_propeller_prof_gen_var "")
  if (DEFINED PATH_TO_GENERATE_PROPELLER_PROFILES AND
      NOT "${PATH_TO_GENERATE_PROPELLER_PROFILES}" STREQUAL "")
    set(_propeller_prof_gen "${PATH_TO_GENERATE_PROPELLER_PROFILES}")
    set(_propeller_prof_gen_var PATH_TO_GENERATE_PROPELLER_PROFILES)
  elseif (DEFINED BOOTSTRAP_BOOTSTRAP_PATH_TO_GENERATE_PROPELLER_PROFILES AND
          NOT "${BOOTSTRAP_BOOTSTRAP_PATH_TO_GENERATE_PROPELLER_PROFILES}" STREQUAL "")
    set(_propeller_prof_gen "${BOOTSTRAP_BOOTSTRAP_PATH_TO_GENERATE_PROPELLER_PROFILES}")
    set(_propeller_prof_gen_var BOOTSTRAP_BOOTSTRAP_PATH_TO_GENERATE_PROPELLER_PROFILES)
  else()
    set(_propeller_prof_gen "generate_propeller_profiles")
  endif()
  if (IS_ABSOLUTE "${_propeller_prof_gen}" AND
      EXISTS "${_propeller_prof_gen}" AND
      NOT IS_DIRECTORY "${_propeller_prof_gen}")
    set(PROPELLER_PROFILE_GENERATOR "${_propeller_prof_gen}")
  elseif (NOT IS_ABSOLUTE "${_propeller_prof_gen}" AND
          EXISTS "${CMAKE_BINARY_DIR}/${_propeller_prof_gen}" AND
          NOT IS_DIRECTORY "${CMAKE_BINARY_DIR}/${_propeller_prof_gen}")
    get_filename_component(PROPELLER_PROFILE_GENERATOR
      "${_propeller_prof_gen}" ABSOLUTE BASE_DIR "${CMAKE_BINARY_DIR}")
  else()
    find_program(PROPELLER_PROFILE_GENERATOR
      NAMES "${_propeller_prof_gen}" generate_propeller_profiles
    )
  endif()
  if (NOT PROPELLER_PROFILE_GENERATOR)
    message(FATAL_ERROR
      "generate_propeller_profiles is not installed/available at: '${_propeller_prof_gen}'. "
      "Build it from https://github.com/google/llvm-propeller and pass "
      "-DPATH_TO_GENERATE_PROPELLER_PROFILES=/path/to/generate_propeller_profiles to cmake.")
  endif()
  execute_process(
    COMMAND ${PROPELLER_PROFILE_GENERATOR} --version
    RESULT_VARIABLE _propeller_gen_prof_status
    OUTPUT_QUIET
    ERROR_QUIET
  )
  if (_propeller_gen_prof_status)
    message(FATAL_ERROR
      "generate_propeller_profiles failed to execute at: '${PROPELLER_PROFILE_GENERATOR}'. "
      "Use -DPATH_TO_GENERATE_PROPELLER_PROFILES= during cmake to specify its location.")
  else()
    message(STATUS "generate_propeller_profiles is available: ${PROPELLER_PROFILE_GENERATOR}")
  endif()
  # Persist the resolved absolute path in cache so nested bootstrap stages
  # running in deeper build subdirectories still resolve the same binary.
  if (_propeller_prof_gen_var AND NOT IS_ABSOLUTE "${${_propeller_prof_gen_var}}")
    set(${_propeller_prof_gen_var} "${PROPELLER_PROFILE_GENERATOR}" CACHE STRING "" FORCE)
  endif()
  unset(_propeller_prof_gen_var)
endif()

if (CLANG_ENABLE_BOOTSTRAP)
  include(ExternalProject)

  add_custom_target(clang-bootstrap-deps DEPENDS clang)

  if(NOT CLANG_STAGE)
    set(CLANG_STAGE stage1)
  endif()

  string(REGEX MATCH "stage([0-9]*)" MATCHED_STAGE "${CLANG_STAGE}")
  if(MATCHED_STAGE)
    if(NOT LLVM_BUILD_INSTRUMENTED)
      math(EXPR STAGE_NUM "${CMAKE_MATCH_1} + 1")
      set(NEXT_CLANG_STAGE stage${STAGE_NUM})
    else()
      set(NEXT_CLANG_STAGE stage${CMAKE_MATCH_1})
    endif()
  else()
    set(NEXT_CLANG_STAGE bootstrap)
  endif()

  if(BOOTSTRAP_LLVM_BUILD_INSTRUMENTED)
    set(NEXT_CLANG_STAGE ${NEXT_CLANG_STAGE}-instrumented)
  endif()
  message(STATUS "Setting next clang stage to: ${NEXT_CLANG_STAGE}")


  set(STAMP_DIR ${CMAKE_CURRENT_BINARY_DIR}/${NEXT_CLANG_STAGE}-stamps/)
  set(BINARY_DIR ${CMAKE_CURRENT_BINARY_DIR}/${NEXT_CLANG_STAGE}-bins/)

  if(BOOTSTRAP_LLVM_ENABLE_LLD)
    # adding lld to clang-bootstrap-deps without having it enabled in
    # LLVM_ENABLE_PROJECTS just generates a cryptic error message.
    if (NOT "lld" IN_LIST LLVM_ENABLE_PROJECTS)
      message(FATAL_ERROR "LLD is enabled in the bootstrap build, but lld is not in LLVM_ENABLE_PROJECTS")
    endif()
    add_dependencies(clang-bootstrap-deps lld)
  endif()

  if (WIN32)
    # Build llvm-rc and llvm-mt which are needed by the Windows build.
    add_dependencies(clang-bootstrap-deps llvm-rc)
    if(LLVM_ENABLE_LIBXML2)
      add_dependencies(clang-bootstrap-deps llvm-mt)
    endif()
  endif()

  # If the next stage is LTO we need to depend on LTO and possibly lld or LLVMgold
  if(BOOTSTRAP_LLVM_ENABLE_LTO OR LLVM_ENABLE_LTO AND NOT LLVM_BUILD_INSTRUMENTED)
    if(APPLE)
      add_dependencies(clang-bootstrap-deps LTO)
      # on Darwin we need to set DARWIN_LTO_LIBRARY so that -flto will work
      # using the just-built compiler, and we need to override DYLD_LIBRARY_PATH
      # so that the host object file tools will use the just-built libLTO.
      # However if System Integrity Protection is enabled the DYLD variables
      # will be scrubbed from the environment of any base system commands. This
      # includes /bin/sh, which ninja uses when executing build commands. To
      # work around the envar being filtered away we pass it in as a CMake
      # variable, and have LLVM's CMake append the envar to the archiver calls.
      set(LTO_LIBRARY -DDARWIN_LTO_LIBRARY=${LLVM_SHLIB_OUTPUT_INTDIR}/libLTO.dylib
        -DDYLD_LIBRARY_PATH=${LLVM_LIBRARY_OUTPUT_INTDIR})
      set(${CLANG_STAGE}_LIBTOOL -DCMAKE_LIBTOOL=${LLVM_RUNTIME_OUTPUT_INTDIR}/llvm-libtool-darwin)
    elseif(MSVC)
      add_dependencies(clang-bootstrap-deps llvm-lib)
      set(${CLANG_STAGE}_AR -DCMAKE_AR=${LLVM_RUNTIME_OUTPUT_INTDIR}/llvm-lib)
    elseif((NOT WIN32) OR MINGW)
      add_dependencies(clang-bootstrap-deps llvm-ar llvm-ranlib)
      if(NOT WIN32 AND NOT BOOTSTRAP_LLVM_ENABLE_LLD AND LLVM_BINUTILS_INCDIR)
        add_dependencies(clang-bootstrap-deps LLVMgold)
      endif()
      set(${CLANG_STAGE}_AR -DCMAKE_AR=${LLVM_RUNTIME_OUTPUT_INTDIR}/llvm-ar${CMAKE_EXECUTABLE_SUFFIX})
      set(${CLANG_STAGE}_RANLIB -DCMAKE_RANLIB=${LLVM_RUNTIME_OUTPUT_INTDIR}/llvm-ranlib${CMAKE_EXECUTABLE_SUFFIX})
    endif()
  endif()

  if(CLANG_BOOTSTRAP_EXTRA_DEPS)
    add_dependencies(clang-bootstrap-deps ${CLANG_BOOTSTRAP_EXTRA_DEPS})
  endif()

  add_custom_target(${NEXT_CLANG_STAGE}-clear
    DEPENDS ${CMAKE_CURRENT_BINARY_DIR}/${NEXT_CLANG_STAGE}-cleared
    )
  add_custom_command(
    OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/${NEXT_CLANG_STAGE}-cleared
    DEPENDS clang-bootstrap-deps
    COMMAND ${CMAKE_COMMAND} -E remove_directory ${BINARY_DIR}
    COMMAND ${CMAKE_COMMAND} -E make_directory ${BINARY_DIR}
    COMMAND ${CMAKE_COMMAND} -E remove_directory ${STAMP_DIR}
    COMMAND ${CMAKE_COMMAND} -E make_directory ${STAMP_DIR}
    COMMENT "Clobberring ${NEXT_CLANG_STAGE} build and stamp directories"
    )

  if(CMAKE_VERBOSE_MAKEFILE)
    set(verbose -DCMAKE_VERBOSE_MAKEFILE=On)
  endif()

  set(_BOOTSTRAP_DEFAULT_PASSTHROUGH
    PACKAGE_VERSION
    PACKAGE_VENDOR
    LLVM_VERSION_MAJOR
    LLVM_VERSION_MINOR
    LLVM_VERSION_PATCH
    LLVM_VERSIONED_DYLIB_NAME_ON_DARWIN
    LLVM_UNVERSIONED_LIBCLANG_ON_DARWIN
    LLVM_UNVERSIONED_LIBLTO_ON_DARWIN
    CLANG_VERSION_MAJOR
    CLANG_VERSION_MINOR
    CLANG_VERSION_PATCHLEVEL
    CLANG_VERSION_SUFFIX
    CLANG_VENDOR
    LLVM_VERSION_SUFFIX
    LLVM_BINUTILS_INCDIR
    CLANG_REPOSITORY_STRING
    CMAKE_MAKE_PROGRAM
    CMAKE_OSX_ARCHITECTURES
    CMAKE_BUILD_TYPE
    LLVM_ENABLE_PROJECTS
    LLVM_ENABLE_RUNTIMES)

  # We don't need to depend on compiler-rt/libcxx if we're building instrumented
  # because the next stage will use the same compiler used to build this stage.
  if(NOT LLVM_BUILD_INSTRUMENTED)
    if(TARGET compiler-rt)
      add_dependencies(clang-bootstrap-deps compiler-rt)
    endif()
    if(TARGET cxx-headers)
      add_dependencies(clang-bootstrap-deps cxx-headers)
    endif()
  endif()

  set(C_COMPILER "clang${CMAKE_EXECUTABLE_SUFFIX}")
  set(CXX_COMPILER "clang++${CMAKE_EXECUTABLE_SUFFIX}")
  if(WIN32 AND NOT MINGW)
    set(C_COMPILER "clang-cl.exe")
    set(CXX_COMPILER "clang-cl.exe")
  endif()

  set(COMPILER_OPTIONS
    -DCMAKE_CXX_COMPILER=${LLVM_RUNTIME_OUTPUT_INTDIR}/${CXX_COMPILER}
    -DCMAKE_C_COMPILER=${LLVM_RUNTIME_OUTPUT_INTDIR}/${C_COMPILER}
    -DCMAKE_ASM_COMPILER=${LLVM_RUNTIME_OUTPUT_INTDIR}/${C_COMPILER}
    -DCMAKE_ASM_COMPILER_ID=Clang)

  # cmake requires CMAKE_LINKER to be specified if the compiler is MSVC-like,
  # otherwise it defaults the linker to be link.exe.
  if(BOOTSTRAP_LLVM_ENABLE_LLD)
    if((NOT MINGW) AND ((WIN32 AND NOT BOOTSTRAP_CMAKE_SYSTEM_NAME) OR BOOTSTRAP_CMAKE_SYSTEM_NAME STREQUAL "Windows"))
      set(${CLANG_STAGE}_LINKER -DCMAKE_LINKER=${LLVM_RUNTIME_OUTPUT_INTDIR}/lld-link${CMAKE_EXECUTABLE_SUFFIX})
    endif()
  endif()

  if(BOOTSTRAP_CMAKE_SYSTEM_NAME)
    set(${CLANG_STAGE}_TABLEGEN
      -DLLVM_TABLEGEN=${LLVM_RUNTIME_OUTPUT_INTDIR}/llvm-tblgen
      -DCLANG_TABLEGEN=${LLVM_RUNTIME_OUTPUT_INTDIR}/clang-tblgen)
    if(TARGET llvm-ifs)
      add_dependencies(clang-bootstrap-deps llvm-ifs)
      set(${CLANG_STAGE}_LLVM_IFS
        -DLLVM_IFS=${LLVM_RUNTIME_OUTPUT_INTDIR}/llvm-ifs${CMAKE_EXECUTABLE_SUFFIX})
    endif()
    if(BOOTSTRAP_CMAKE_SYSTEM_NAME STREQUAL "Linux")
      if(BOOTSTRAP_LLVM_ENABLE_LLD)
        set(${CLANG_STAGE}_LINKER -DCMAKE_LINKER=${LLVM_RUNTIME_OUTPUT_INTDIR}/ld.lld)
      endif()
      if(NOT BOOTSTRAP_LLVM_ENABLE_LTO)
        add_dependencies(clang-bootstrap-deps llvm-ar llvm-ranlib)
        set(${CLANG_STAGE}_AR -DCMAKE_AR=${LLVM_RUNTIME_OUTPUT_INTDIR}/llvm-ar)
        set(${CLANG_STAGE}_RANLIB -DCMAKE_RANLIB=${LLVM_RUNTIME_OUTPUT_INTDIR}/llvm-ranlib)
      endif()
      add_dependencies(clang-bootstrap-deps llvm-objcopy llvm-strip)
      set(${CLANG_STAGE}_OBJCOPY -DCMAKE_OBJCOPY=${LLVM_RUNTIME_OUTPUT_INTDIR}/llvm-objcopy)
      set(${CLANG_STAGE}_STRIP -DCMAKE_STRIP=${LLVM_RUNTIME_OUTPUT_INTDIR}/llvm-strip)
      set(${CLANG_STAGE}_READELF -DCMAKE_READELF=${LLVM_RUNTIME_OUTPUT_INTDIR}/llvm-readelf)
    endif()
  endif()

  if(BOOTSTRAP_LLVM_BUILD_INSTRUMENTED)
    add_dependencies(clang-bootstrap-deps llvm-profdata)
    set(PGO_OPT -DLLVM_PROFDATA=${LLVM_RUNTIME_OUTPUT_INTDIR}/llvm-profdata)
    string(TOUPPER "${BOOTSTRAP_LLVM_BUILD_INSTRUMENTED}" BOOTSTRAP_LLVM_BUILD_INSTRUMENTED)
    if (BOOTSTRAP_LLVM_BUILD_INSTRUMENTED STREQUAL "CSSPGO")
      add_dependencies(clang-bootstrap-deps llvm-profgen)
      list(APPEND PGO_OPT -DLLVM_PROFGEN=${LLVM_RUNTIME_OUTPUT_INTDIR}/llvm-profgen)
    endif()
  endif()

  if(LLVM_BUILD_INSTRUMENTED)
    string(TOUPPER "${LLVM_BUILD_INSTRUMENTED}" LLVM_BUILD_INSTRUMENTED)
    if (LLVM_BUILD_INSTRUMENTED STREQUAL "CSSPGO")
      set(PGO_OPT_SPROFDATA "${CMAKE_CURRENT_BINARY_DIR}/utils/perf-training/clang.sprofdata" CACHE STRING "")
      set(PGO_OPT_SPROFDATA_PROVIDER generate-sprofdata CACHE STRING "")
      add_dependencies(clang-bootstrap-deps ${PGO_OPT_SPROFDATA_PROVIDER})
      set(PGO_OPT -DLLVM_SPROFDATA_FILE=${PGO_OPT_SPROFDATA})
    else()
      set(PGO_OPT_PROFDATA "${CMAKE_CURRENT_BINARY_DIR}/utils/perf-training/clang.profdata" CACHE STRING "")
      set(PGO_OPT_PROFDATA_PROVIDER generate-profdata CACHE STRING "")
      add_dependencies(clang-bootstrap-deps ${PGO_OPT_PROFDATA_PROVIDER})
      set(PGO_OPT -DLLVM_PROFDATA_FILE=${PGO_OPT_PROFDATA})
    endif()
    # Use the current tools for LTO instead of the instrumented ones
    list(APPEND _BOOTSTRAP_DEFAULT_PASSTHROUGH
      CMAKE_CXX_COMPILER
      CMAKE_C_COMPILER
      CMAKE_ASM_COMPILER
      CMAKE_AR
      CMAKE_RANLIB
      DARWIN_LTO_LIBRARY
      DYLD_LIBRARY_PATH)

    set(COMPILER_OPTIONS)
    set(LTO_LIBRARY)
    set(LTO_AR)
    set(LTO_RANLIB)
  endif()

  # Ensure stage2-instrumented retains -funique-internal-linkage-names even if
  # the user overrides BOOTSTRAP_CMAKE_{C,CXX}_FLAGS after `-C Propeller-PGO.cmake`.
  if (BOOTSTRAP_BOOTSTRAP_CLANG_PROPELLER_INSTRUMENT AND BOOTSTRAP_LLVM_BUILD_INSTRUMENTED)
    foreach(_propeller_flag_var BOOTSTRAP_CMAKE_C_FLAGS BOOTSTRAP_CMAKE_CXX_FLAGS)
      if(DEFINED ${_propeller_flag_var} AND NOT "${${_propeller_flag_var}}" STREQUAL "")
        if(NOT "${${_propeller_flag_var}}" MATCHES "(^| )-funique-internal-linkage-names( |$)")
          set(${_propeller_flag_var}
            "${${_propeller_flag_var}} -funique-internal-linkage-names"
            CACHE STRING "" FORCE)
        endif()
      else()
        set(${_propeller_flag_var} "-funique-internal-linkage-names" CACHE STRING "" FORCE)
      endif()
    endforeach()
    unset(_propeller_flag_var)
  endif()

  # Forward user Propeller overrides through both stage1 -> stage2-instrumented
  # and stage2-instrumented -> stage2 regardless of `-C`/`-D` flag order on CLI
  # (since `-C` caches execute before trailing `-D` flags are parsed).
  if (CLANG_PROPELLER_INSTRUMENT OR
      BOOTSTRAP_CLANG_PROPELLER_INSTRUMENT OR
      BOOTSTRAP_BOOTSTRAP_CLANG_PROPELLER_INSTRUMENT)
    list(APPEND CLANG_BOOTSTRAP_PASSTHROUGH
      PATH_TO_GENERATE_PROPELLER_PROFILES
      PROPELLER_PERF_PROFILE_COLLECTION_PREFIX
      CLANG_PROPELLER_PROFILE_TYPE
      CLANG_PROPELLER_ENABLE_LTO
      CLANG_PROPELLER_INSTRUMENT_PROJECTS
      CLANG_PROPELLER_PROFILING_PROJECTS
      CLANG_PROPELLER_PROFILING_TARGETS
      CLANG_PROPELLER_TARGETS_TO_BUILD
      CLANG_PROPELLER_EXTRA_CMAKE_CC_FLAGS
      CLANG_PROPELLER_EXTRA_CMAKE_LINKER_FLAGS
      CLANG_ENABLE_CIR)
    list(REMOVE_DUPLICATES CLANG_BOOTSTRAP_PASSTHROUGH)
  endif()

  # Populate the passthrough variables
  foreach(variableName ${CLANG_BOOTSTRAP_PASSTHROUGH} ${_BOOTSTRAP_DEFAULT_PASSTHROUGH})
    if(DEFINED ${variableName})
      if(variableName STREQUAL "LLVM_ENABLE_PROJECTS")
        # Forward only requested roots; the next stage re-adds dependencies.
        set(llvm_enable_projects "${LLVM_ENABLE_PROJECTS}")
        if(DEFINED LLVM_REQUESTED_PROJECTS)
          set(llvm_enable_projects "${LLVM_REQUESTED_PROJECTS}")
        endif()
        string(REPLACE ";" "|" value "${llvm_enable_projects}")
        unset(llvm_enable_projects)
      elseif("${${variableName}}" STREQUAL "")
        set(value "")
      else()
        string(REPLACE ";" "|" value "${${variableName}}")
      endif()
      list(APPEND PASSTHROUGH_VARIABLES
        -D${variableName}=${value})
    endif()
  endforeach()

  # Find all variables that start with BOOTSTRAP_ and populate a variable with
  # them.
  get_cmake_property(variableNames VARIABLES)
  foreach(variableName ${variableNames})
    if(variableName MATCHES "^BOOTSTRAP_")
      string(SUBSTRING ${variableName} 10 -1 varName)
      string(REPLACE ";" "|" value "${${variableName}}")
      list(APPEND PASSTHROUGH_VARIABLES
        -D${varName}=${value})
    endif()
    if(${variableName} AND variableName MATCHES "LLVM_EXTERNAL_.*_SOURCE_DIR")
      list(APPEND PASSTHROUGH_VARIABLES
        -D${variableName}=${${variableName}})
    endif()
  endforeach()

  # Build arguments for native tool used in CMake.
  set(build_configuration "$<CONFIG>")
  set(build_tool_args "${LLVM_EXTERNAL_PROJECT_BUILD_TOOL_ARGS}")
  if(NOT build_tool_args STREQUAL "")
    string(PREPEND build_tool_args "-- ")
    separate_arguments(build_tool_args UNIX_COMMAND "${build_tool_args}")
  endif()

  ExternalProject_Add(${NEXT_CLANG_STAGE}
    DEPENDS clang-bootstrap-deps
    PREFIX ${NEXT_CLANG_STAGE}
    SOURCE_DIR ${CMAKE_SOURCE_DIR}
    STAMP_DIR ${STAMP_DIR}
    BINARY_DIR ${BINARY_DIR}
    EXCLUDE_FROM_ALL 1
    CMAKE_ARGS
                # We shouldn't need to set this here, but INSTALL_DIR doesn't
                # seem to work, so instead I'm passing this through
                -DCMAKE_INSTALL_PREFIX=${CMAKE_INSTALL_PREFIX}
                ${PASSTHROUGH_VARIABLES}
                ${CLANG_BOOTSTRAP_CMAKE_ARGS}
                 -DCLANG_STAGE=${NEXT_CLANG_STAGE}
                ${COMPILER_OPTIONS}
                ${${CLANG_STAGE}_TABLEGEN}
                ${${CLANG_STAGE}_LLVM_IFS}
                ${LTO_LIBRARY} ${verbose} ${PGO_OPT}
                ${${CLANG_STAGE}_LINKER}
                ${${CLANG_STAGE}_AR}
                ${${CLANG_STAGE}_RANLIB}
                ${${CLANG_STAGE}_OBJCOPY}
                ${${CLANG_STAGE}_STRIP}
                ${${CLANG_STAGE}_LIBTOOL}
    BUILD_COMMAND ${CMAKE_COMMAND} --build ${BINARY_DIR}
                                   --config ${build_configuration}
                                   ${build_tool_args}
    INSTALL_COMMAND ""
    STEP_TARGETS configure build
    USES_TERMINAL_CONFIGURE 1
    USES_TERMINAL_BUILD 1
    USES_TERMINAL_INSTALL 1
    LIST_SEPARATOR |
    )

  # exclude really-install from main target
  set_target_properties(${NEXT_CLANG_STAGE} PROPERTIES _EP_really-install_EXCLUDE_FROM_MAIN On)
  ExternalProject_Add_Step(${NEXT_CLANG_STAGE} really-install
    COMMAND ${CMAKE_COMMAND} --build <BINARY_DIR> --target install
    COMMENT "Performing install step for '${NEXT_CLANG_STAGE}'"
    DEPENDEES build
    USES_TERMINAL 1
  )
  ExternalProject_Add_StepTargets(${NEXT_CLANG_STAGE} really-install)
  add_custom_target(${NEXT_CLANG_STAGE}-install DEPENDS ${NEXT_CLANG_STAGE}-really-install)

  if(NOT CLANG_BOOTSTRAP_TARGETS)
    set(CLANG_BOOTSTRAP_TARGETS check-llvm check-clang check-all)
  endif()
  foreach(target ${CLANG_BOOTSTRAP_TARGETS})

    ExternalProject_Add_Step(${NEXT_CLANG_STAGE} ${target}
      COMMAND ${CMAKE_COMMAND} --build <BINARY_DIR> --target ${target}
      COMMENT "Performing ${target} for '${NEXT_CLANG_STAGE}'"
      DEPENDEES configure
      # We need to set ALWAYS to ON here, otherwise these targets won't be
      # built on a second invocation of ninja.  The targets have their own
      # logic to determine if they should build or not so setting ALWAYS ON
      # here does not mean the targets will always rebuild it just means that
      # they will check their dependenices and see if they need to be built.
      ALWAYS ON
      EXCLUDE_FROM_MAIN ON
      USES_TERMINAL 1
    )

    if(target MATCHES "^stage[0-9]*")
      add_custom_target(${target} DEPENDS ${NEXT_CLANG_STAGE}-${target})
    endif()

    ExternalProject_Add_StepTargets(${NEXT_CLANG_STAGE} ${target})
  endforeach()
endif()

# Set up the 3-step Propeller build pipeline (labels -> profile collection ->
# optimized) via ExternalProject. Guarded by `NOT LLVM_BUILD_INSTRUMENTED` so
# that when PGO-stage2-instrumented.cmake includes Propeller.cmake, only stage2
# (not stage2-instrumented) instantiates Propeller sub-builds.
if (CLANG_PROPELLER_INSTRUMENT AND NOT LLVM_BUILD_INSTRUMENTED)
  set(PROPELLER_ARTIFACTS_DIR ${CMAKE_CURRENT_BINARY_DIR}/propeller-artifacts)
  set(PROPELLER_PROFILES_DIR ${PROPELLER_ARTIFACTS_DIR}/profiles)
  set(PROPELLER_INSTRUMENTED_BINARY_DIR ${PROPELLER_ARTIFACTS_DIR}/propeller-instrumented-clang)
  set(PROPELLER_PROFILING_BINARY_DIR ${PROPELLER_ARTIFACTS_DIR}/propeller-profile-collection-run)
  set(PROPELLER_OPTIMIZED_BINARY_DIR ${PROPELLER_ARTIFACTS_DIR}/propeller-optimized-clang)
  set(CLANG_PROPELLER_LABELS ${PROPELLER_INSTRUMENTED_BINARY_DIR}/bin/clang${CMAKE_EXECUTABLE_SUFFIX})
  set(CLANG_PROPELLER_LABELS_BINARY ${PROPELLER_INSTRUMENTED_BINARY_DIR}/bin/clang-${CLANG_EXECUTABLE_VERSION}${CMAKE_EXECUTABLE_SUFFIX})
  set(CLANGXX_PROPELLER_LABELS ${PROPELLER_INSTRUMENTED_BINARY_DIR}/bin/clang++${CMAKE_EXECUTABLE_SUFFIX})
  set(PROPELLER_PERF_DATA ${PROPELLER_PROFILES_DIR}/propeller_perf.data)
  set(PROPELLER_CLUSTER_FILE ${PROPELLER_PROFILES_DIR}/cc_profile.txt)
  set(PROPELLER_SYMORDER_FILE ${PROPELLER_PROFILES_DIR}/ld_profile.txt)

  if (DEFINED CLANG_PROPELLER_PROFILE_TYPE AND NOT "${CLANG_PROPELLER_PROFILE_TYPE}" STREQUAL "")
    set(PROPELLER_PROFILE_TYPE "${CLANG_PROPELLER_PROFILE_TYPE}")
  else()
    set(PROPELLER_PROFILE_TYPE "PERF_LBR")
  endif()

  # Normalize project, profiling workload, and target settings with defaults
  # matching standalone Clang Propeller optimization.
  if (DEFINED CLANG_PROPELLER_INSTRUMENT_PROJECTS AND NOT "${CLANG_PROPELLER_INSTRUMENT_PROJECTS}" STREQUAL "")
    set(_propeller_instrument_projects_raw "${CLANG_PROPELLER_INSTRUMENT_PROJECTS}")
  else()
    set(_propeller_instrument_projects_raw "clang")
  endif()
  if (DEFINED CLANG_PROPELLER_PROFILING_PROJECTS AND NOT "${CLANG_PROPELLER_PROFILING_PROJECTS}" STREQUAL "")
    set(_propeller_profiling_projects_raw "${CLANG_PROPELLER_PROFILING_PROJECTS}")
  else()
    set(_propeller_profiling_projects_raw "clang")
  endif()
  if (DEFINED CLANG_PROPELLER_PROFILING_TARGETS AND NOT "${CLANG_PROPELLER_PROFILING_TARGETS}" STREQUAL "")
    set(_propeller_profiling_targets "${CLANG_PROPELLER_PROFILING_TARGETS}")
  else()
    set(_propeller_profiling_targets "${_propeller_profiling_projects_raw}")
  endif()
  if (DEFINED CLANG_PROPELLER_TARGETS_TO_BUILD AND NOT "${CLANG_PROPELLER_TARGETS_TO_BUILD}" STREQUAL "")
    set(_propeller_targets_to_build_raw "${CLANG_PROPELLER_TARGETS_TO_BUILD}")
  else()
    set(_propeller_targets_to_build_raw "${LLVM_TARGETS_TO_BUILD}")
  endif()

  # ExternalProject uses LIST_SEPARATOR `|` to pass semicolon-separated lists.
  string(REPLACE ";" "|" _propeller_instrument_projects "${_propeller_instrument_projects_raw}")
  string(REPLACE ";" "|" _propeller_profiling_projects "${_propeller_profiling_projects_raw}")
  string(REPLACE ";" "|" _propeller_targets_to_build "${_propeller_targets_to_build_raw}")

  set(PROPELLER_BUILD_TYPE "${CMAKE_BUILD_TYPE}")
  if (NOT PROPELLER_BUILD_TYPE)
    set(PROPELLER_BUILD_TYPE "Release")
  endif()

  # Inherit parent LLVM_ENABLE_LTO (e.g., THIN under Propeller-PGO stage2) if
  # enabled, otherwise use CLANG_PROPELLER_ENABLE_LTO (THIN in Propeller.cmake).
  set(PROPELLER_LTO "")
  if (LLVM_ENABLE_LTO)
    set(PROPELLER_LTO "${LLVM_ENABLE_LTO}")
  elseif (CLANG_PROPELLER_ENABLE_LTO)
    set(PROPELLER_LTO "${CLANG_PROPELLER_ENABLE_LTO}")
  endif()

  # Reuse the stage1 toolchain directly when already inside a Clang-built
  # bootstrap stage (e.g. stage2 under Propeller-PGO) to avoid building another
  # intermediate clang before clang-propeller-labels.
  if (CLANG_STAGE AND NOT CLANG_STAGE STREQUAL "stage1" AND CMAKE_CXX_COMPILER_ID MATCHES "Clang")
    set(PROPELLER_C_COMPILER ${CMAKE_C_COMPILER})
    set(PROPELLER_CXX_COMPILER ${CMAKE_CXX_COMPILER})
    set(PROPELLER_ASM_COMPILER ${CMAKE_ASM_COMPILER})
    set(PROPELLER_AR ${CMAKE_AR})
    set(PROPELLER_RANLIB ${CMAKE_RANLIB})
    set(_propeller_toolchain_deps "")
  else()
    set(PROPELLER_C_COMPILER ${LLVM_RUNTIME_OUTPUT_INTDIR}/clang${CMAKE_EXECUTABLE_SUFFIX})
    set(PROPELLER_CXX_COMPILER ${LLVM_RUNTIME_OUTPUT_INTDIR}/clang++${CMAKE_EXECUTABLE_SUFFIX})
    set(PROPELLER_ASM_COMPILER ${LLVM_RUNTIME_OUTPUT_INTDIR}/clang${CMAKE_EXECUTABLE_SUFFIX})
    set(PROPELLER_AR ${LLVM_RUNTIME_OUTPUT_INTDIR}/llvm-ar${CMAKE_EXECUTABLE_SUFFIX})
    set(PROPELLER_RANLIB ${LLVM_RUNTIME_OUTPUT_INTDIR}/llvm-ranlib${CMAKE_EXECUTABLE_SUFFIX})
    add_custom_target(clang-propeller-deps DEPENDS clang)
    if (PROPELLER_LTO)
      add_dependencies(clang-propeller-deps llvm-ar llvm-ranlib)
    endif()
    if ("lld" IN_LIST LLVM_ENABLE_PROJECTS)
      add_dependencies(clang-propeller-deps lld)
    endif()
    set(_propeller_toolchain_deps clang-propeller-deps)
  endif()

  set(_propeller_common_cmake_args
    -DCMAKE_INSTALL_PREFIX=${CMAKE_INSTALL_PREFIX}
    -DCMAKE_C_COMPILER=${PROPELLER_C_COMPILER}
    -DCMAKE_CXX_COMPILER=${PROPELLER_CXX_COMPILER}
    -DCMAKE_ASM_COMPILER=${PROPELLER_ASM_COMPILER}
    -DCMAKE_ASM_COMPILER_ID=Clang
    -DCMAKE_BUILD_TYPE=${PROPELLER_BUILD_TYPE}
    -DCLANG_EXECUTABLE_VERSION=${CLANG_EXECUTABLE_VERSION}
    -DLLVM_ENABLE_PROJECTS=${_propeller_instrument_projects}
    -DLLVM_TARGETS_TO_BUILD=${_propeller_targets_to_build}
  )
  if (PROPELLER_LTO)
    list(APPEND _propeller_common_cmake_args
      -DLLVM_ENABLE_LTO=${PROPELLER_LTO}
      -DCMAKE_AR=${PROPELLER_AR}
      -DCMAKE_RANLIB=${PROPELLER_RANLIB}
    )
  endif()
  # Pass an explicit `-fuse-ld=...` in CMAKE_*_LINKER_FLAGS in addition to
  # `-DLLVM_ENABLE_LLD=ON` / `-DLLVM_USE_LINKER=...`. HandleLLVMOptions.cmake
  # only adds `-fuse-ld=lld` after `project(LLVM)`, so CMakeTestCCompiler would
  # otherwise invoke the system default linker (e.g. ld.bfd), which rejects
  # LLD-only Propeller flags such as `--lto-basic-block-address-map`.
  set(_propeller_linker_flag "")
  if (LLVM_USE_LINKER)
    if (UNIX AND NOT APPLE)
      set(_propeller_linker_flag "-fuse-ld=${LLVM_USE_LINKER}")
    endif()
    list(APPEND _propeller_common_cmake_args -DLLVM_USE_LINKER=${LLVM_USE_LINKER})
  elseif (LLVM_ENABLE_LLD OR "lld" IN_LIST LLVM_ENABLE_PROJECTS OR PROPELLER_LTO)
    if (UNIX AND NOT APPLE)
      set(_propeller_linker_flag "-fuse-ld=lld")
    endif()
    list(APPEND _propeller_common_cmake_args -DLLVM_ENABLE_LLD=ON)
  endif()
  # Under Propeller-PGO.cmake, propagate the stage2-instrumented PGO profile
  # into both the annotated (labels) and optimized Propeller builds.
  if (LLVM_PROFDATA_FILE)
    list(APPEND _propeller_common_cmake_args -DLLVM_PROFDATA_FILE=${LLVM_PROFDATA_FILE})
  endif()
  foreach(_propeller_var
      CMAKE_MAKE_PROGRAM
      LLVM_OPTIMIZED_TABLEGEN
      LLVM_ENABLE_ASSERTIONS
      LLVM_PARALLEL_COMPILE_JOBS
      LLVM_PARALLEL_LINK_JOBS
      LLVM_RAM_PER_COMPILE_JOB
      LLVM_RAM_PER_LINK_JOB
      LLVM_USE_RELATIVE_PATHS_IN_FILES
      CLANG_ENABLE_CIR
      CLANG_VENDOR
      CLANG_REPOSITORY_STRING)
    if (DEFINED ${_propeller_var} AND NOT "${${_propeller_var}}" STREQUAL "")
      list(APPEND _propeller_common_cmake_args -D${_propeller_var}=${${_propeller_var}})
    endif()
  endforeach()

  # Step 1 target: build a Propeller-annotated binary with basic block address maps.
  add_custom_target(propeller-labels
    COMMENT "Creating Propeller Annotated Binary"
    DEPENDS clang-propeller-labels-build
  )

  # Step 2b: convert hardware LBR/SPE samples to Propeller compiler (`cc_profile`)
  # and linker (`ld_profile`) layout profiles via `generate_propeller_profiles`.
  add_custom_command(OUTPUT ${PROPELLER_CLUSTER_FILE} ${PROPELLER_SYMORDER_FILE}
    DEPENDS clang-propeller-profiles-build ${PROPELLER_PERF_DATA}
    COMMAND ${PROPELLER_PROFILE_GENERATOR}
            --binary=${CLANG_PROPELLER_LABELS_BINARY}
            --profile=${PROPELLER_PERF_DATA}
            --profile_type=${PROPELLER_PROFILE_TYPE}
            --cc_profile=${PROPELLER_CLUSTER_FILE}
            --ld_profile=${PROPELLER_SYMORDER_FILE}
    VERBATIM
  )

  # Step 2 target: generate Propeller profiles by sampling a Clang build and
  # converting the recorded samples into layout profiles.
  add_custom_target(propeller-gen-profiles
    COMMENT "Generating Propeller Profiles"
    DEPENDS ${PROPELLER_CLUSTER_FILE} ${PROPELLER_SYMORDER_FILE}
  )

  # Step 3 target: build the final Propeller-optimized Clang binary.
  add_custom_target(propeller-opt-binary
    COMMENT "Generating Propeller Optimized Clang"
    DEPENDS clang-propeller-optimized-build
  )

  set(build_configuration "$<CONFIG>")
  include(ExternalProject)

  # Annotated build flags:
  # - `-fbasic-block-address-map` (and `--lto-basic-block-address-map` for LTO)
  #   emits the `.llvm_bb_addr_map` metadata needed by generate_propeller_profiles.
  # - `-funique-internal-linkage-names` disambiguates internal-linkage functions
  #   across translation units so profile entries map back cleanly in step 3.
  # - `-Wl,--build-id` lets generate_propeller_profiles match perf.data MMAPs.
  set(CLANG_PROPELLER_INSTRUMENT_CMAKE_CC_FLAGS
    "-fbasic-block-address-map -funique-internal-linkage-names")
  if (CLANG_PROPELLER_EXTRA_CMAKE_CC_FLAGS)
    string(APPEND CLANG_PROPELLER_INSTRUMENT_CMAKE_CC_FLAGS
      " ${CLANG_PROPELLER_EXTRA_CMAKE_CC_FLAGS}")
  endif()
  set(CLANG_PROPELLER_INSTRUMENT_CMAKE_LINKER_FLAGS "-Wl,--build-id")
  if (_propeller_linker_flag)
    string(PREPEND CLANG_PROPELLER_INSTRUMENT_CMAKE_LINKER_FLAGS "${_propeller_linker_flag} ")
  endif()
  if (PROPELLER_LTO)
    string(APPEND CLANG_PROPELLER_INSTRUMENT_CMAKE_LINKER_FLAGS
      " -Wl,--lto-basic-block-address-map")
  endif()
  if (CLANG_PROPELLER_EXTRA_CMAKE_LINKER_FLAGS)
    string(APPEND CLANG_PROPELLER_INSTRUMENT_CMAKE_LINKER_FLAGS
      " ${CLANG_PROPELLER_EXTRA_CMAKE_LINKER_FLAGS}")
  endif()

  # Disable tests/examples/docs in the intermediate labels sub-build since
  # this binary is only used to collect hardware branch samples.
  ExternalProject_Add(clang-propeller-labels
    DEPENDS ${_propeller_toolchain_deps}
    PREFIX clang-propeller-labels
    SOURCE_DIR ${CMAKE_SOURCE_DIR}
    STAMP_DIR ${PROPELLER_ARTIFACTS_DIR}/stamps/propeller-instrumented-clang-stamps/
    BINARY_DIR ${PROPELLER_INSTRUMENTED_BINARY_DIR}
    EXCLUDE_FROM_ALL 1
    CMAKE_ARGS
      ${_propeller_common_cmake_args}
      -DCMAKE_C_FLAGS=${CLANG_PROPELLER_INSTRUMENT_CMAKE_CC_FLAGS}
      -DCMAKE_CXX_FLAGS=${CLANG_PROPELLER_INSTRUMENT_CMAKE_CC_FLAGS}
      -DCMAKE_EXE_LINKER_FLAGS=${CLANG_PROPELLER_INSTRUMENT_CMAKE_LINKER_FLAGS}
      -DCMAKE_SHARED_LINKER_FLAGS=${CLANG_PROPELLER_INSTRUMENT_CMAKE_LINKER_FLAGS}
      -DCMAKE_MODULE_LINKER_FLAGS=${CLANG_PROPELLER_INSTRUMENT_CMAKE_LINKER_FLAGS}
      -DLLVM_INCLUDE_TESTS=OFF
      -DLLVM_INCLUDE_EXAMPLES=OFF
      -DLLVM_INCLUDE_DOCS=OFF
    BUILD_COMMAND ${CMAKE_COMMAND} --build ${PROPELLER_INSTRUMENTED_BINARY_DIR}
                                   --config ${build_configuration}
                                   --target ${_propeller_instrument_projects_raw}
    INSTALL_COMMAND ""
    STEP_TARGETS configure build
    USES_TERMINAL_CONFIGURE 1
    USES_TERMINAL_BUILD 1
    USES_TERMINAL_INSTALL 1
    LIST_SEPARATOR |
  )

  set(_propeller_profiling_extra_args)
  foreach(_propeller_var
      CMAKE_MAKE_PROGRAM
      LLVM_PARALLEL_COMPILE_JOBS
      LLVM_PARALLEL_LINK_JOBS
      LLVM_RAM_PER_COMPILE_JOB
      LLVM_RAM_PER_LINK_JOB
      CLANG_ENABLE_CIR)
    if (DEFINED ${_propeller_var} AND NOT "${${_propeller_var}}" STREQUAL "")
      list(APPEND _propeller_profiling_extra_args -D${_propeller_var}=${${_propeller_var}})
    endif()
  endforeach()

  # Step 2a: clean and rebuild Clang under `perf` using the Propeller-annotated
  # compiler from step 1 so `propeller_perf.data` captures representative hot
  # compiler execution paths. `clean` precedes `perf` so incremental rebuilds
  # still record a full sample set.
  ExternalProject_Add(clang-propeller-profiles
    DEPENDS propeller-labels
    PREFIX clang-propeller-profiles
    SOURCE_DIR ${CMAKE_SOURCE_DIR}
    STAMP_DIR ${PROPELLER_ARTIFACTS_DIR}/stamps/propeller-profiles-clang-stamps/
    BINARY_DIR ${PROPELLER_PROFILING_BINARY_DIR}
    EXCLUDE_FROM_ALL 1
    CMAKE_ARGS
      ${_propeller_profiling_extra_args}
      -DCMAKE_C_COMPILER=${CLANG_PROPELLER_LABELS}
      -DCMAKE_CXX_COMPILER=${CLANGXX_PROPELLER_LABELS}
      -DCMAKE_ASM_COMPILER=${CLANG_PROPELLER_LABELS}
      -DCMAKE_ASM_COMPILER_ID=Clang
      -DCMAKE_BUILD_TYPE=Release
      -DLLVM_ENABLE_PROJECTS=${_propeller_profiling_projects}
      -DLLVM_TARGETS_TO_BUILD=${_propeller_targets_to_build}
      -DLLVM_INCLUDE_TESTS=OFF
      -DLLVM_INCLUDE_EXAMPLES=OFF
      -DLLVM_INCLUDE_DOCS=OFF
    BUILD_COMMAND ${CMAKE_COMMAND} -E make_directory ${PROPELLER_PROFILES_DIR}
          COMMAND ${CMAKE_COMMAND} --build ${PROPELLER_PROFILING_BINARY_DIR}
                                   --config ${build_configuration}
                                   --target clean
          COMMAND ${PERF_EXECUTABLE} ${_propeller_perf_args} -o ${PROPELLER_PERF_DATA} --
                  ${CMAKE_COMMAND} --build ${PROPELLER_PROFILING_BINARY_DIR}
                                   --config ${build_configuration}
                                   --target ${_propeller_profiling_targets}
    BUILD_BYPRODUCTS ${PROPELLER_PERF_DATA}
    INSTALL_COMMAND ""
    STEP_TARGETS configure build
    USES_TERMINAL_CONFIGURE 1
    USES_TERMINAL_BUILD 1
    LIST_SEPARATOR |
  )

  # Optimized build flags:
  # - `-fbasic-block-sections=list=...` (and `--lto-basic-block-sections=` for
  #   LTO) splits and clusters basic blocks using `cc_profile.txt`.
  # - `--symbol-ordering-file=` orders functions/sections using `ld_profile.txt`.
  # - `-Wl,-z,keep-text-section-prefix` preserves `.text.hot`/`.text.split`/
  #   `.text.unlikely` section prefixes in LLD after symbol ordering.
  # - `--no-warn-symbol-ordering` suppresses noise for symbols absent when
  #   linking helper/test binaries against profiled libraries.
  set(CLANG_PROPELLER_OPTIMIZED_CMAKE_CC_FLAGS
    "-fbasic-block-sections=list=${PROPELLER_CLUSTER_FILE} -funique-internal-linkage-names")
  if (CLANG_PROPELLER_EXTRA_CMAKE_CC_FLAGS)
    string(APPEND CLANG_PROPELLER_OPTIMIZED_CMAKE_CC_FLAGS
      " ${CLANG_PROPELLER_EXTRA_CMAKE_CC_FLAGS}")
  endif()
  set(CLANG_PROPELLER_OPTIMIZED_CMAKE_LINKER_FLAGS
    "-Wl,--symbol-ordering-file=${PROPELLER_SYMORDER_FILE} -Wl,--no-warn-symbol-ordering -Wl,-z,keep-text-section-prefix")
  if (_propeller_linker_flag)
    string(PREPEND CLANG_PROPELLER_OPTIMIZED_CMAKE_LINKER_FLAGS "${_propeller_linker_flag} ")
  endif()
  if (PROPELLER_LTO)
    string(APPEND CLANG_PROPELLER_OPTIMIZED_CMAKE_LINKER_FLAGS
      " -Wl,--lto-basic-block-sections=${PROPELLER_CLUSTER_FILE}")
  endif()
  if (CLANG_PROPELLER_EXTRA_CMAKE_LINKER_FLAGS)
    string(APPEND CLANG_PROPELLER_OPTIMIZED_CMAKE_LINKER_FLAGS
      " ${CLANG_PROPELLER_EXTRA_CMAKE_LINKER_FLAGS}")
  endif()

  set(_propeller_optimized_extra_args)
  if (DEFINED LLVM_INSTALL_TOOLCHAIN_ONLY)
    list(APPEND _propeller_optimized_extra_args
      -DLLVM_INSTALL_TOOLCHAIN_ONLY=${LLVM_INSTALL_TOOLCHAIN_ONLY})
  endif()
  if (DEFINED LLVM_DISTRIBUTION_COMPONENTS AND NOT "${LLVM_DISTRIBUTION_COMPONENTS}" STREQUAL "")
    string(REPLACE ";" "|" _propeller_dist_components "${LLVM_DISTRIBUTION_COMPONENTS}")
    list(APPEND _propeller_optimized_extra_args
      -DLLVM_DISTRIBUTION_COMPONENTS=${_propeller_dist_components})
  endif()

  # Step 3: rebuild the final Clang using the exact same stage1 compiler and PGO
  # profile as step 1, applying the generated Propeller layout profiles.
  ExternalProject_Add(clang-propeller-optimized
    DEPENDS ${_propeller_toolchain_deps} propeller-gen-profiles
    PREFIX clang-propeller-optimized
    SOURCE_DIR ${CMAKE_SOURCE_DIR}
    STAMP_DIR ${PROPELLER_ARTIFACTS_DIR}/stamps/propeller-optimized-clang-stamps/
    BINARY_DIR ${PROPELLER_OPTIMIZED_BINARY_DIR}
    EXCLUDE_FROM_ALL 1
    CMAKE_ARGS
      ${_propeller_common_cmake_args}
      ${_propeller_optimized_extra_args}
      -DCMAKE_C_FLAGS=${CLANG_PROPELLER_OPTIMIZED_CMAKE_CC_FLAGS}
      -DCMAKE_CXX_FLAGS=${CLANG_PROPELLER_OPTIMIZED_CMAKE_CC_FLAGS}
      -DCMAKE_EXE_LINKER_FLAGS=${CLANG_PROPELLER_OPTIMIZED_CMAKE_LINKER_FLAGS}
      -DCMAKE_SHARED_LINKER_FLAGS=${CLANG_PROPELLER_OPTIMIZED_CMAKE_LINKER_FLAGS}
      -DCMAKE_MODULE_LINKER_FLAGS=${CLANG_PROPELLER_OPTIMIZED_CMAKE_LINKER_FLAGS}
    BUILD_COMMAND ${CMAKE_COMMAND} --build ${PROPELLER_OPTIMIZED_BINARY_DIR}
                                   --config ${build_configuration}
                                   --target ${_propeller_instrument_projects_raw}
    INSTALL_COMMAND ""
    STEP_TARGETS configure build
    USES_TERMINAL_CONFIGURE 1
    USES_TERMINAL_BUILD 1
    USES_TERMINAL_INSTALL 1
    LIST_SEPARATOR |
  )

  # Expose install, distribution, and test-suite targets from the final
  # Propeller-optimized sub-build (mirroring CLANG_ENABLE_BOOTSTRAP).
  set_target_properties(clang-propeller-optimized PROPERTIES _EP_really-install_EXCLUDE_FROM_MAIN On)
  ExternalProject_Add_Step(clang-propeller-optimized really-install
    COMMAND ${CMAKE_COMMAND} --build <BINARY_DIR> --target install
    COMMENT "Performing install step for 'clang-propeller-optimized'"
    DEPENDEES build
    USES_TERMINAL 1
  )
  ExternalProject_Add_StepTargets(clang-propeller-optimized really-install)
  add_custom_target(propeller-opt-install DEPENDS clang-propeller-optimized-really-install)

  foreach(target distribution install-distribution check-clang check-llvm check-all)
    ExternalProject_Add_Step(clang-propeller-optimized ${target}
      COMMAND ${CMAKE_COMMAND} --build <BINARY_DIR> --target ${target}
      COMMENT "Performing ${target} for 'clang-propeller-optimized'"
      DEPENDEES configure
      ALWAYS ON
      EXCLUDE_FROM_MAIN ON
      USES_TERMINAL 1
    )
    ExternalProject_Add_StepTargets(clang-propeller-optimized ${target})
    add_custom_target(propeller-opt-${target} DEPENDS clang-propeller-optimized-${target})
  endforeach()
endif()

if (LLVM_ADD_NATIVE_VISUALIZERS_TO_SOLUTION)
  add_subdirectory(utils/ClangVisualizers)
endif()
add_subdirectory(utils/hmaptool)

if(CLANG_BUILT_STANDALONE)
  llvm_distribution_add_targets()
  process_llvm_pass_plugins()
endif()

set(CLANG_INSTALL_LIBDIR_BASENAME "lib${CLANG_LIBDIR_SUFFIX}")

configure_file(
  ${CLANG_SOURCE_DIR}/include/clang/Config/config.h.cmake
  ${CLANG_BINARY_DIR}/include/clang/Config/config.h)
configure_file(
  ${CLANG_SOURCE_DIR}/include/clang/Config/clang-config.h.cmake
  ${CLANG_BINARY_DIR}/include/clang/Config/clang-config.h)
