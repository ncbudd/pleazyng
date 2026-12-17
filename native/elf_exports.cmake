# Limit the final ELF dynamic interface, including symbols pulled in from
# static dependencies. Keep debug builds and other consumers of the same
# objects unchanged. The anonymous map adds no runtime symbol versions.
function(plezy_elf_exports target)
  if(NOT ANDROID AND NOT CMAKE_SYSTEM_NAME STREQUAL "Linux")
    return()
  endif()
  if(NOT ARGN)
    message(FATAL_ERROR "Missing public ABI for ${target}")
  endif()
  set(map "${CMAKE_CURRENT_BINARY_DIR}/${target}.exports.map")
  string(JOIN "; " symbols ${ARGN})
  file(CONFIGURE OUTPUT "${map}" CONTENT "{ global: @symbols@; local: *; };\n" @ONLY)
  set_property(TARGET ${target} APPEND PROPERTY LINK_DEPENDS "${map}")
  set(optimized "$<CONFIG:Release,RelWithDebInfo,MinSizeRel>")
  target_compile_options(${target} PRIVATE
    "$<${optimized}:-ffunction-sections>" "$<${optimized}:-fdata-sections>")
  target_link_options(${target} PRIVATE
    "$<${optimized}:LINKER:--version-script=${map}>" "$<${optimized}:LINKER:--gc-sections>")
endfunction()
