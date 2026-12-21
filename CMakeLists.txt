cmake_minimum_required(VERSION 3.25)
# Set the target before CMake probes any compilers, including on incremental builds.
file(STRINGS "${CMAKE_CURRENT_SOURCE_DIR}/.macos-version" ORBIT_MINIMUM_MACOS LIMIT_COUNT 1)
option(ORBIT_TEST_HOST "Build a throwaway UI test host, restricted to isolated smoke tests" OFF)
set(ORBIT_IDENTIFIER com.numtag.orbit)
if(ORBIT_TEST_HOST)
  if(NOT ORBIT_SCREENSHOTS OR NOT CMAKE_BINARY_DIR MATCHES "/UITests$")
    message(FATAL_ERROR "Use Tests/build_host.sh in its own build directory")
  endif()
  execute_process(COMMAND sw_vers -productVersion OUTPUT_VARIABLE host_version OUTPUT_STRIP_TRAILING_WHITESPACE)
  string(REGEX MATCH "^[0-9]+[.][0-9]+" ORBIT_MINIMUM_MACOS "${host_version}")
  set(ORBIT_IDENTIFIER com.numtag.orbit.uitests)
endif()
set(CMAKE_OSX_DEPLOYMENT_TARGET "${ORBIT_MINIMUM_MACOS}" CACHE STRING "Orbit minimum macOS" FORCE)
set(CMAKE_OSX_ARCHITECTURES arm64 CACHE STRING "Orbit architecture" FORCE)
project(Orbit VERSION 0.4.1 LANGUAGES C CXX Swift)
if(NOT APPLE OR NOT CMAKE_GENERATOR STREQUAL "Xcode")
  message(FATAL_ERROR "Use Scripts/build.sh on macOS")
endif()

set(PROJECT_ARCH arm64)
list(APPEND CMAKE_MODULE_PATH "${CEF_ROOT}/cmake")
find_package(CEF REQUIRED)
if(NOT USE_SANDBOX)
  message(FATAL_ERROR "Orbit requires CEF sandbox support")
endif()
set(CMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED NO)
set(CMAKE_XCODE_ATTRIBUTE_ENABLE_USER_SCRIPT_SANDBOXING NO)
set(CMAKE_XCODE_ATTRIBUTE_CLANG_CXX_LANGUAGE_STANDARD "c++20")
# FindCEF sets its own minimum. Use Orbit's target for the wrapper and every executable.
set(CMAKE_OSX_DEPLOYMENT_TARGET "${ORBIT_MINIMUM_MACOS}")
list(REMOVE_ITEM CEF_COMPILER_FLAGS -Werror "-mmacosx-version-min=${CEF_TARGET_SDK}")
add_subdirectory("${CEF_LIBCEF_DLL_WRAPPER_PATH}" libcef_dll_wrapper)
set_target_properties(libcef_dll_wrapper PROPERTIES
  XCODE_ATTRIBUTE_CLANG_CXX_LANGUAGE_STANDARD "c++20"
  XCODE_ATTRIBUTE_GCC_TREAT_WARNINGS_AS_ERRORS NO)

# Keep CEF's C++ flags out of the Swift target.
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED YES)
add_library(OrbitEngine STATIC Engine/OrbitEngine.mm Engine/OrbitEngine.h)
target_include_directories(OrbitEngine PRIVATE "${CEF_ROOT}")
target_compile_options(OrbitEngine PRIVATE -fobjc-arc -fno-rtti -fno-exceptions)
target_link_libraries(OrbitEngine PUBLIC libcef_dll_wrapper ${CEF_STANDARD_LIBS})

function(orbit_bundle target name identifier agent)
  set(plist "${CMAKE_CURRENT_BINARY_DIR}/${target}.plist")
  configure_file(Engine/Info.plist.in "${plist}" @ONLY)
  set_target_properties(${target} PROPERTIES OUTPUT_NAME "${name}"
    MACOSX_BUNDLE_INFO_PLIST "${plist}" XCODE_ATTRIBUTE_PRODUCT_BUNDLE_IDENTIFIER "${identifier}")
endfunction()

add_executable(Orbit MACOSX_BUNDLE Orbit/main.swift Orbit/Address.swift Orbit/Library.swift
  Orbit/Application.swift Orbit/Browser.swift Orbit/Chrome.swift Orbit/Design.swift Orbit/Menus.swift
  Orbit/Commands.swift Orbit/CommandBar.swift Orbit/Settings.swift Orbit/Tabs.swift Tests/BrowserSmoke.swift)
orbit_bundle(Orbit Orbit "${ORBIT_IDENTIFIER}" false)
# Xcode compiles the original Icon Composer package and merges icon metadata
# into the application plist before the post-build ad hoc signature.
set(orbit_icon "${CMAKE_CURRENT_SOURCE_DIR}/Resources/Orbit.icon")
if(EXISTS "${orbit_icon}")
  if(NOT EXISTS "${orbit_icon}/icon.json")
    message(FATAL_ERROR "Supply the complete Icon Composer package at Resources/Orbit.icon")
  endif()
  target_sources(Orbit PRIVATE "${orbit_icon}")
  set_source_files_properties("${orbit_icon}" PROPERTIES
    MACOSX_PACKAGE_LOCATION Resources XCODE_EXPLICIT_FILE_TYPE "folder.iconcomposer.icon")
  set_target_properties(Orbit PROPERTIES XCODE_ATTRIBUTE_ASSETCATALOG_COMPILER_APPICON_NAME Orbit)
endif()
target_link_libraries(Orbit PRIVATE OrbitEngine "-framework UniformTypeIdentifiers")
set_target_properties(Orbit PROPERTIES
  XCODE_GENERATE_SCHEME YES
  XCODE_ATTRIBUTE_SWIFT_VERSION 6.0
  XCODE_ATTRIBUTE_SWIFT_OBJC_BRIDGING_HEADER "${CMAKE_CURRENT_SOURCE_DIR}/Engine/OrbitEngine.h")

set(app "$<TARGET_BUNDLE_DIR:Orbit>")
# The minimal SDK ships only the Release framework, also used when debugging.
COPY_MAC_FRAMEWORK(Orbit "${CEF_ROOT}/Release" "${app}")
foreach(entry IN LISTS CEF_HELPER_APP_SUFFIXES)
  string(REPLACE ":" ";" parts "${entry}")
  list(GET parts 0 label)
  list(GET parts 1 suffix)
  list(GET parts 2 id_suffix)
  set(helper "OrbitHelper${suffix}")
  add_executable(${helper} MACOSX_BUNDLE Engine/Helper.cc)
  orbit_bundle(${helper} "Orbit Helper${label}" "${ORBIT_IDENTIFIER}.helper${id_suffix}" true)
  target_include_directories(${helper} PRIVATE "${CEF_ROOT}")
  target_compile_options(${helper} PRIVATE -fno-rtti -fno-exceptions)
  target_link_libraries(${helper} PRIVATE libcef_dll_wrapper ${CEF_STANDARD_LIBS})
  add_dependencies(Orbit ${helper})
  add_custom_command(TARGET Orbit POST_BUILD COMMAND "${CMAKE_COMMAND}" -E copy_directory
    "$<TARGET_BUNDLE_DIR:${helper}>" "${app}/Contents/Frameworks/Orbit Helper${label}.app"
    COMMAND "${CMAKE_COMMAND}" -E make_directory
    "${app}/Contents/Frameworks/Orbit Helper${label}.app/Contents/Resources" VERBATIM)
endforeach()
add_custom_command(TARGET Orbit POST_BUILD
  COMMAND "${CMAKE_COMMAND}" -E make_directory "${app}/Contents/Resources"
  COMMAND "${CMAKE_COMMAND}" -E copy "${CEF_ROOT}/LICENSE.txt" "${app}/Contents/Resources/CEF-LICENSE.txt"
  COMMAND "${CMAKE_COMMAND}" -E copy "${CEF_ROOT}/CREDITS.html" "${app}/Contents/Resources/CEF-CREDITS.html"
  COMMAND "${CMAKE_CURRENT_SOURCE_DIR}/Scripts/sign.sh" "${app}" VERBATIM)

# Only the screenshot runner needs ScreenCaptureKit. Ordinary builds exclude it.
option(ORBIT_SCREENSHOTS "Enable Orbit window capture for CI tests" OFF)
if(ORBIT_SCREENSHOTS)
  target_sources(Orbit PRIVATE Tests/WindowCapture.swift)
  set(conditions "ORBIT_SCREENSHOTS")
  if(ORBIT_TEST_HOST)
    string(APPEND conditions " ORBIT_TEST_HOST")
    target_link_libraries(Orbit PRIVATE "-framework UserNotifications")
  endif()
  set_property(TARGET Orbit PROPERTY XCODE_ATTRIBUTE_SWIFT_ACTIVE_COMPILATION_CONDITIONS "${conditions}")
  target_link_libraries(Orbit PRIVATE "-framework ScreenCaptureKit")
endif()
