cmake_minimum_required(VERSION 3.20)
set(CMAKE_OSX_DEPLOYMENT_TARGET "11.0" CACHE STRING "Minimum macOS version")
set(CMAKE_OSX_ARCHITECTURES "arm64;x86_64" CACHE STRING "Universal binary")

project(NppQrCode VERSION 1.0.0 LANGUAGES CXX OBJCXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_OBJCXX_STANDARD 17)

set(NPP_MACOS_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../../notepad-plus-plus-macos"
    CACHE PATH "Path to the notepad-plus-plus-macos checkout")

add_library(NppQrCode SHARED
    src/QrEngine.mm
    src/QrPanel.mm
    src/QrPlugin.mm
)
set_target_properties(NppQrCode PROPERTIES PREFIX "" SUFFIX ".dylib")

target_compile_options(NppQrCode PRIVATE -fobjc-arc)
target_include_directories(NppQrCode PRIVATE
    src
    "${NPP_MACOS_ROOT}/src"
    "${NPP_MACOS_ROOT}/scintilla/include"
)

find_library(COCOA_FRAMEWORK Cocoa REQUIRED)
find_library(COREIMAGE_FRAMEWORK CoreImage REQUIRED)
find_library(UTI_FRAMEWORK UniformTypeIdentifiers REQUIRED)
find_library(QUARTZCORE_FRAMEWORK QuartzCore REQUIRED)
target_link_libraries(NppQrCode PRIVATE
    ${COCOA_FRAMEWORK} ${COREIMAGE_FRAMEWORK} ${UTI_FRAMEWORK}
    ${QUARTZCORE_FRAMEWORK})
target_link_options(NppQrCode PRIVATE "-Wl,-current_version,${PROJECT_VERSION}")

if(NOT DEFINED NPP_PLUGIN_INSTALL_DIR)
    set(NPP_PLUGIN_INSTALL_DIR
        "$ENV{HOME}/Library/Application Support/Nextpad++/plugins/NppQrCode")
endif()
install(TARGETS NppQrCode DESTINATION "${NPP_PLUGIN_INSTALL_DIR}")
install(FILES resources/toolbar.png resources/toolbar_dark.png
        DESTINATION "${NPP_PLUGIN_INSTALL_DIR}")
