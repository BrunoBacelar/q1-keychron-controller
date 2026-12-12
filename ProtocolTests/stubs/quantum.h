#pragma once
#include <stdint.h>
#include <stdbool.h>
#include <string.h>
#define MATRIX_ROWS 6
#define MATRIX_COLS 16
#define DF(n) (0x5240+(n))
extern uint32_t default_layer_state;
uint32_t timer_read32(void);uint32_t timer_elapsed32(uint32_t);
bool matrix_is_on(uint8_t,uint8_t);void clear_keyboard(void);
uint8_t rgb_matrix_is_enabled(void);uint8_t rgb_matrix_get_mode(void);uint8_t rgb_matrix_get_val(void);uint8_t rgb_matrix_get_speed(void);uint8_t rgb_matrix_get_hue(void);uint8_t rgb_matrix_get_sat(void);
void rgb_matrix_enable_noeeprom(void);void rgb_matrix_disable_noeeprom(void);void rgb_matrix_mode_noeeprom(uint8_t);void rgb_matrix_sethsv_noeeprom(uint16_t,uint8_t,uint8_t);void rgb_matrix_set_speed_noeeprom(uint8_t);void eeconfig_update_rgb_matrix(void);
