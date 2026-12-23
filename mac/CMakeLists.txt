# Port macOS (Apple Silicon) : jeu recompilé + runtime, SDL3 et FFmpeg de Homebrew.
cmake_minimum_required(VERSION 3.22)
project(DMC3Mac C CXX OBJCXX)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_EXTENSIONS ON)
set(CMAKE_OBJCXX_STANDARD 20)
set(ROOT ${CMAKE_CURRENT_SOURCE_DIR}/..)
set(XENONRECOMP_DIR ${ROOT}/tools/XenonRecomp)
find_package(SDL3 REQUIRED CONFIG)
set(FFMPEG_DIR /opt/homebrew/opt/ffmpeg CACHE PATH "FFmpeg (include/ et lib/)")

file(GLOB PPC ${ROOT}/recomp/ppc/ppc_recomp.*.cpp)
add_library(DMC3Ppc OBJECT ${PPC} ${ROOT}/recomp/ppc/ppc_func_mapping.cpp)
target_include_directories(DMC3Ppc PRIVATE ${ROOT}/recomp/ppc ${XENONRECOMP_DIR}/thirdparty/simde)
target_compile_options(DMC3Ppc PRIVATE -O2 -g0 -w -fno-strict-aliasing -ffp-contract=off)

file(GLOB RT ${ROOT}/runtime/*.cpp ${ROOT}/runtime/*.mm)
set_source_files_properties(${ROOT}/runtime/renderer_metal.mm ${ROOT}/runtime/remaster.mm ${ROOT}/runtime/hdtextures.mm PROPERTIES COMPILE_OPTIONS "-fobjc-arc")
add_executable(DMC3 ${RT} $<TARGET_OBJECTS:DMC3Ppc> ${XENONRECOMP_DIR}/thirdparty/tiny-AES-c/aes.c)
target_include_directories(DMC3 PRIVATE ${ROOT}/recomp/ppc ${ROOT}/runtime ${XENONRECOMP_DIR}/thirdparty/simde)
target_compile_options(DMC3 PRIVATE -O2 -g -w -fno-strict-aliasing -ffp-contract=off)
target_compile_definitions(DMC3 PRIVATE GL_SILENCE_DEPRECATION)
target_link_libraries(DMC3 PRIVATE SDL3::SDL3 "-framework OpenGL"
    "-framework Metal" "-framework QuartzCore" "-weak_framework MetalFX" "-framework Foundation" "-framework AppKit"
    -L${FFMPEG_DIR}/lib -lavformat -lavcodec -lavutil -lswscale -lswresample)
target_include_directories(DMC3 PRIVATE ${FFMPEG_DIR}/include)
# le code recompilé imbrique un appel hôte par appel du jeu : 256 Mo de pile
target_link_options(DMC3 PRIVATE -Wl,-stack_size,0x10000000)
