cmake_minimum_required(VERSION 3.20)
project(iot_sensor_system C)
set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED ON)

# ─── Firmware simulation (host build using mock HAL) ───────────────────────
add_executable(sensor_sim
    firmware/hal/hal_mock.c
    firmware/drivers/adc.c
    firmware/core/sensor_manager.c
    firmware/protocol/protocol.c
    firmware/core/main.c
)

target_include_directories(sensor_sim PRIVATE
    firmware/hal
    firmware/drivers
    firmware/core
    firmware/protocol
)

if(UNIX)
    target_link_libraries(sensor_sim m)
endif()

if(MSVC)
    target_compile_options(sensor_sim PRIVATE /W4)
else()
    target_compile_options(sensor_sim PRIVATE -Wall -Wextra)
endif()

# ─── Cross-compile target (ARM Cortex-M, requires arm-none-eabi-gcc) ───────
# Uncomment and adjust to target a real MCU.
#
# set(CMAKE_C_COMPILER arm-none-eabi-gcc)
# add_executable(sensor_fw
#     firmware/hal/hal_stm32.c      # provide a real HAL for your MCU
#     firmware/drivers/adc.c
#     firmware/core/sensor_manager.c
#     firmware/protocol/protocol.c
#     firmware/core/main.c
# )
# target_include_directories(sensor_fw PRIVATE
#     firmware/hal firmware/drivers firmware/core firmware/protocol
# )
# target_compile_options(sensor_fw PRIVATE
#     -mcpu=cortex-m4 -mthumb -mfpu=fpv4-sp-d16 -mfloat-abi=hard
#     -Os -ffunction-sections -fdata-sections -Wall
# )
# target_link_options(sensor_fw PRIVATE
#     -Wl,--gc-sections -T${CMAKE_SOURCE_DIR}/firmware/linker.ld
# )
