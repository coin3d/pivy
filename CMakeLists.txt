cmake_minimum_required(VERSION 3.18...3.30)
project(pivy_cmake_setup CXX)

if (NOT DEFINED CMAKE_POLICY_VERSION_MINIMUM)
    set(CMAKE_POLICY_VERSION_MINIMUM 3.5)
endif()

option(DISABLE_SWIG_WARNINGS "if on no swig warnings are shown" OFF)
option(PIVY_USE_QT6 "Prefer Qt6 over Qt5 if available" OFF)
option(PIVY_GENERATE_PYI "Generate .pyi stubs with mypy.stubgen when available" ON)

find_package(SWIG 4.0.0 REQUIRED)
include(${SWIG_USE_FILE})

if (NOT TARGET Coin)
    find_package(Coin CONFIG REQUIRED)
else()
    set(Coin_FOUND 1)
    get_target_property(Coin_LIB_DIR Coin LIBRARY_OUTPUT_DIRECTORY)
    # This seems to return the SOVERSION on linux so didn't use it to avoid confusion
    # get_target_property(Coin_VERSION Coin VERSION)
    set(Coin_VERSION "Check target Coin!")

    set(Coin_INCLUDE_DIR ${Coin_SOURCE_DIR}/include)
    set(Coin_GENERATED_INCLUDE_DIR ${Coin_BINARY_DIR}/include)

    add_library(Coin::Coin ALIAS Coin)
endif()
find_package(SoQt CONFIG)

if (SoQt_FOUND)
    if (PIVY_USE_QT6)
        find_package(Qt6 COMPONENTS Core Widgets Gui REQUIRED)
    else (PIVY_USE_QT6)
        find_package(Qt5 COMPONENTS Core Widgets Gui REQUIRED)
    endif (PIVY_USE_QT6)
endif()

find_package(Python REQUIRED COMPONENTS Interpreter Development.Module)

if (NOT PIVY_Python_SITEARCH)
    SET(PIVY_Python_SITEARCH ${Python_SITEARCH})
endif()

file(TO_CMAKE_PATH "${PIVY_Python_SITEARCH}" PIVY_Python_SITEARCH)

if (Python_FOUND)
	MESSAGE(STATUS "Python_FOUND: TRUE")
	MESSAGE(STATUS "PIVY_Python_SITEARCH: ${PIVY_Python_SITEARCH}")
endif()

if (Coin_FOUND)
	MESSAGE(STATUS "COIN_FOUND: TRUE")
	MESSAGE(STATUS "COIN_INCLUDE_DIR: ${Coin_INCLUDE_DIR}")
	MESSAGE(STATUS "COIN_LIB_DIR: ${Coin_LIB_DIR}")
	MESSAGE(STATUS "COIN_VERSION: ${Coin_VERSION}")
endif()

if (SoQt_FOUND)
	MESSAGE(STATUS "SOQT_FOUND: True")
	MESSAGE(STATUS "SOQT_INCLUDE_DIRS: ${SoQt_INCLUDE_DIRS}")
	MESSAGE(STATUS "SOQT_LIB_DIRS: ${SoQt_LIBRARY_DIRS}")
	MESSAGE(STATUS "SOQT_VERSION: ${SoQt_VERSION}")
endif()

# SWIGIFY HEADERS
# doing this with the origin python functions

execute_process(COMMAND ${Python_EXECUTABLE} ${PROJECT_SOURCE_DIR}/install_helpers.py ${PROJECT_SOURCE_DIR} ${Coin_INCLUDE_DIR})


# Determine generated stub outputs up front so the package copy rule does not
# emit duplicate Ninja/Make rules for files produced as pivy_stubs BYPRODUCTS.
set(PIVY_STUB_OUTPUTS)
if(PIVY_GENERATE_PYI)
    find_program(PIVY_STUBGEN_EXECUTABLE NAMES stubgen)

    if(PIVY_STUBGEN_EXECUTABLE)
        set(PIVY_STUB_MODULES pivy.coin)
        set(PIVY_STUB_TARGETS pivy coin)

        if(SoQt_FOUND)
            list(APPEND PIVY_STUB_MODULES pivy.gui.soqt)
            list(APPEND PIVY_STUB_TARGETS soqt)
        endif()

        get_filename_component(_pivy_py_typed "${CMAKE_BINARY_DIR}/pivy/py.typed" ABSOLUTE)
        set(PIVY_STUB_OUTPUTS "${_pivy_py_typed}")
        foreach(PIVY_STUB_MODULE IN LISTS PIVY_STUB_MODULES)
            string(REPLACE "." "/" PIVY_STUB_MODULE_PATH ${PIVY_STUB_MODULE})
            get_filename_component(PIVY_STUB_MODULE_DIR
                ${PIVY_STUB_MODULE_PATH} DIRECTORY
            )
            get_filename_component(PIVY_STUB_MODULE_NAME
                ${PIVY_STUB_MODULE_PATH} NAME
            )
            get_filename_component(_pivy_stub_public
                "${CMAKE_BINARY_DIR}/${PIVY_STUB_MODULE_PATH}.pyi" ABSOLUTE
            )
            get_filename_component(_pivy_stub_private
                "${CMAKE_BINARY_DIR}/${PIVY_STUB_MODULE_DIR}/_${PIVY_STUB_MODULE_NAME}.pyi" ABSOLUTE
            )
            list(APPEND PIVY_STUB_OUTPUTS
                "${_pivy_stub_public}"
                "${_pivy_stub_private}"
            )
        endforeach()
    endif()
endif()

# Copy the Python package files into the build tree using a single
# output-tracked custom command instead of per-file PRE_BUILD commands.
set(_pivy_source_rel_files
    __init__.py
    _coin.pyi
    coin.pyi
    graphics.py
    gui/__init__.py
    gui/_soqt.pyi
    gui/qt.py
    gui/soqt.pyi
    interactive/__init__.py
    interactive/colors.py
    interactive/mesh.py
    interactive/plot.py
    interactive/viewer.py
    pivy_meta.py
    py.typed
    qt/__init__.py
    qt/QtCore/__init__.py
    qt/QtGui/__init__.py
    qt/QtOpenGL/__init__.py
    qt/QtWidgets/__init__.py
    quarter/__init__.py
    quarter/ContextMenu.py
    quarter/ImageReader.py
    quarter/QuarterWidget.py
    quarter/SensorManager.py
    quarter/SignalThread.py
    quarter/devices/__init__.py
    quarter/devices/DeviceHandler.py
    quarter/devices/DeviceManager.py
    quarter/devices/KeyboardHandler.py
    quarter/devices/MouseHandler.py
    quarter/eventhandlers/__init__.py
    quarter/eventhandlers/DragDropHandler.py
    quarter/eventhandlers/EventHandler.py
    quarter/eventhandlers/EventManager.py
    quarter/plugins/designer/python/PyQuarterWidgetPlugin.py
    sogui.py
    utils.py
)

set(_pivy_copy_inputs)
set(_pivy_copy_outputs)
set(_pivy_copy_dirs)
set(_pivy_copy_commands)

foreach(_rel_file IN LISTS _pivy_source_rel_files)
    get_filename_component(_in_file "${PROJECT_SOURCE_DIR}/pivy/${_rel_file}" ABSOLUTE)
    get_filename_component(_out_file "${CMAKE_BINARY_DIR}/pivy/${_rel_file}" ABSOLUTE)

    if(_in_file STREQUAL _out_file)
        continue()
    endif()

    if(_out_file IN_LIST PIVY_STUB_OUTPUTS)
        continue()
    endif()

    list(APPEND _pivy_copy_inputs "${_in_file}")
    list(APPEND _pivy_copy_outputs "${_out_file}")

    get_filename_component(_out_dir "${_out_file}" DIRECTORY)
    list(APPEND _pivy_copy_dirs "${_out_dir}")

    if(CMAKE_VERSION VERSION_GREATER_EQUAL 3.21)
        string(APPEND _pivy_copy_commands
            "file(COPY_FILE \"${_in_file}\" \"${_out_file}\")\n"
        )
    else()
        string(APPEND _pivy_copy_commands
            "configure_file(\"${_in_file}\" \"${_out_file}\" COPYONLY)\n"
            "file(TOUCH \"${_out_file}\")\n"
        )
    endif()
endforeach()

if(_pivy_copy_outputs)
    list(REMOVE_DUPLICATES _pivy_copy_dirs)

    set(_pivy_copy_script_content "# Auto-generated by CMake; do not edit.\n")
    foreach(_out_dir IN LISTS _pivy_copy_dirs)
        string(APPEND _pivy_copy_script_content
            "file(MAKE_DIRECTORY \"${_out_dir}\")\n"
        )
    endforeach()
    string(APPEND _pivy_copy_script_content "${_pivy_copy_commands}")

    set(_pivy_copy_script "${CMAKE_CURRENT_BINARY_DIR}/copy_pivy_files.cmake")
    set(_pivy_copy_script_existing "")
    if(EXISTS "${_pivy_copy_script}")
        file(READ "${_pivy_copy_script}" _pivy_copy_script_existing)
    endif()
    if(NOT EXISTS "${_pivy_copy_script}" OR NOT _pivy_copy_script_existing STREQUAL _pivy_copy_script_content)
        file(WRITE "${_pivy_copy_script}" "${_pivy_copy_script_content}")
    endif()

    add_custom_command(
        OUTPUT ${_pivy_copy_outputs}
        COMMAND "${CMAKE_COMMAND}" -P "${_pivy_copy_script}"
        DEPENDS ${_pivy_copy_inputs} "${_pivy_copy_script}"
        COMMENT "Copying Pivy Python package files"
        VERBATIM
    )
    add_custom_target(pivy ALL DEPENDS ${_pivy_copy_outputs})
else()
    add_custom_target(pivy ALL)
endif()

add_subdirectory(interfaces)

if(PIVY_GENERATE_PYI)
    if(PIVY_STUBGEN_EXECUTABLE)
        set(PIVY_STUBGEN_ARGS)
        foreach(PIVY_STUB_MODULE IN LISTS PIVY_STUB_MODULES)
            list(APPEND PIVY_STUBGEN_ARGS --module ${PIVY_STUB_MODULE})
        endforeach()

        set(PIVY_STUB_PREPARE_COMMANDS
            COMMAND ${CMAKE_COMMAND} -E make_directory ${CMAKE_BINARY_DIR}/pivy
            COMMAND ${CMAKE_COMMAND} -E copy_if_different
                $<TARGET_FILE:coin>
                ${CMAKE_BINARY_DIR}/pivy/$<TARGET_FILE_NAME:coin>
        )
        set(PIVY_STUB_CLEANUP_COMMANDS
            COMMAND ${CMAKE_COMMAND} -E rm -f
                ${CMAKE_BINARY_DIR}/pivy/$<TARGET_FILE_NAME:coin>
        )

        if(SoQt_FOUND)
            list(APPEND PIVY_STUB_PREPARE_COMMANDS
                COMMAND ${CMAKE_COMMAND} -E make_directory ${CMAKE_BINARY_DIR}/pivy/gui
                COMMAND ${CMAKE_COMMAND} -E copy_if_different
                    $<TARGET_FILE:soqt>
                    ${CMAKE_BINARY_DIR}/pivy/gui/$<TARGET_FILE_NAME:soqt>
            )
            list(APPEND PIVY_STUB_CLEANUP_COMMANDS
                COMMAND ${CMAKE_COMMAND} -E rm -f
                    ${CMAKE_BINARY_DIR}/pivy/gui/$<TARGET_FILE_NAME:soqt>
            )
        endif()

        set(PIVY_STUBGEN_DLL_ARGS)
        if(WIN32)
            list(APPEND PIVY_STUBGEN_DLL_ARGS
                --dll-dir $<TARGET_FILE_DIR:Coin::Coin>
            )
            if(SoQt_FOUND)
                list(APPEND PIVY_STUBGEN_DLL_ARGS
                    --dll-dir $<TARGET_FILE_DIR:SoQt::SoQt>
                )
                if(PIVY_USE_QT6)
                    list(APPEND PIVY_STUBGEN_DLL_ARGS
                        --dll-dir $<TARGET_FILE_DIR:Qt6::Core>
                    )
                else()
                    list(APPEND PIVY_STUBGEN_DLL_ARGS
                        --dll-dir $<TARGET_FILE_DIR:Qt5::Core>
                    )
                endif()
            endif()
        endif()

        add_custom_command(
            OUTPUT ${CMAKE_BINARY_DIR}/pivy/.pyi-stamp
            BYPRODUCTS ${PIVY_STUB_OUTPUTS}
            ${PIVY_STUB_PREPARE_COMMANDS}
            COMMAND ${Python_EXECUTABLE}
                ${CMAKE_SOURCE_DIR}/tools/generate_pivy_stubs.py
                --stubgen ${PIVY_STUBGEN_EXECUTABLE}
                --output ${CMAKE_BINARY_DIR}
                --stamp ${CMAKE_BINARY_DIR}/pivy/.pyi-stamp
                ${PIVY_STUBGEN_DLL_ARGS}
                ${PIVY_STUBGEN_ARGS}
            ${PIVY_STUB_CLEANUP_COMMANDS}
            DEPENDS ${CMAKE_SOURCE_DIR}/tools/generate_pivy_stubs.py
            WORKING_DIRECTORY ${CMAKE_BINARY_DIR}
            COMMENT "Generating Pivy .pyi stubs"
            VERBATIM
            COMMAND_EXPAND_LISTS
        )

        add_custom_target(pivy_stubs ALL
            DEPENDS ${CMAKE_BINARY_DIR}/pivy/.pyi-stamp
        )
        add_dependencies(pivy_stubs ${PIVY_STUB_TARGETS})
    else()
        message(WARNING "stubgen is not available; Pivy .pyi stubs will not be generated")
    endif()
endif()

install(DIRECTORY
    ${CMAKE_BINARY_DIR}/pivy
    DESTINATION ${PIVY_Python_SITEARCH}
    FILES_MATCHING
    PATTERN "*.py"
    PATTERN "*.so"
    PATTERN "*.dylib"
    PATTERN "*.dll"
    PATTERN "*.pyd"
    PATTERN "*.pyi"
    PATTERN "py.typed"
    )
