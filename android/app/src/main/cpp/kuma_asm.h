#ifndef KUMA_ASM_H
#define KUMA_ASM_H

#include <stdint.h>
#include <stddef.h>

long kuma_asm_getpid(void);
unsigned int kuma_asm_xor(unsigned int a, unsigned int b);
uint64_t kuma_asm_mix(uint64_t a, uint64_t b);

uint64_t kuma_asm_ct_eq(uint64_t a, uint64_t b);
void kuma_asm_secure_zero(void *p, size_t len);
uint32_t kuma_asm_hash_mix(uint32_t h, uint8_t b);
void kuma_asm_trap(void) __attribute__((noreturn));

#endif
