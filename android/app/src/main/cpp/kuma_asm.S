#if defined(__aarch64__)

    .arch armv8-a
    .text
    .align 2

    .global kuma_asm_getpid
    .type kuma_asm_getpid, %function
kuma_asm_getpid:
    hint #34 // bti c
    .cfi_startproc
    mov x9, #0xDEAD
    movk x9, #0xBEEF, lsl #16
    movk x9, #0xCAFE, lsl #32
    movk x9, #0xBABE, lsl #48
    mov x10, x9
    mov x11, x9
    mov x12, x9
    eor x13, x9, x10
    cbnz x13, .Lgetpid_trap_a64
    eor x9, x9, x13
    eor x10, x10, x13
    mov x8, #43
    lsl x8, x8, #2
    eor x8, x8, x13
    mov x14, x9
    ror x14, x14, #17
    eor x8, x8, x13
    dsb sy
    isb
    svc #0
    dsb sy
    isb
    mov x9, #0
    mov x10, #0
    mov x11, #0
    mov x12, #0
    mov x13, #0
    mov x14, #0
    ret
.Lgetpid_trap_a64:
    brk #0xC003
    .cfi_endproc
    .size kuma_asm_getpid, .-kuma_asm_getpid

    .global kuma_asm_xor
    .type kuma_asm_xor, %function
kuma_asm_xor:
    hint #34
    .cfi_startproc
    and w0, w0, #0xFF
    and w1, w1, #0xFF
    eor w2, w0, w1
    mov w3, w2
    ror w3, w3, #4
    ror w3, w3, #28
    eor w3, w3, w2
    cbnz w3, .Lxor_trap_a64
    mov w0, w2
    mov w2, #0
    mov w3, #0
    ret
.Lxor_trap_a64:
    brk #0xC004
    .cfi_endproc
    .size kuma_asm_xor, .-kuma_asm_xor

    .global kuma_asm_mix
    .type kuma_asm_mix, %function
kuma_asm_mix:
    hint #34
    .cfi_startproc
    orr x2, x0, x1
    cbz x2, .Lmix_zero_a64
    movz x3, #0x7C15
    movk x3, #0x7F4A, lsl #16
    movk x3, #0x79B9, lsl #32
    movk x3, #0x9E37, lsl #48
    mov x2, x3
    eor x0, x0, x1
    mul x0, x0, x2
    ror x0, x0, #17
    eor x0, x0, x2
    ror x0, x0, #31
    mul x0, x0, x2
    eor x0, x0, x2, lsr #27
    mov x2, #0
    mov x3, #0
    ret
.Lmix_zero_a64:
    mov x0, #1
    movk x0, #0x9E37, lsl #16
    movk x0, #0x79B9, lsl #32
    ret
    .cfi_endproc
    .size kuma_asm_mix, .-kuma_asm_mix

    .global kuma_asm_ct_eq
    .type kuma_asm_ct_eq, %function
kuma_asm_ct_eq:
    hint #34
    .cfi_startproc
    eor x0, x0, x1
    orr x1, x0, x0, lsr #32
    orr x1, x1, x1, lsr #16
    orr x1, x1, x1, lsr #8
    orr x1, x1, x1, lsr #4
    orr x1, x1, x1, lsr #2
    orr x1, x1, x1, lsr #1
    and x1, x1, #1
    eor x0, x1, #1
    mov x1, #0
    ret
    .cfi_endproc
    .size kuma_asm_ct_eq, .-kuma_asm_ct_eq

    .global kuma_asm_secure_zero
    .type kuma_asm_secure_zero, %function
kuma_asm_secure_zero:
    hint #34
    .cfi_startproc
    cbz x0, .Lsz_ret_a64
    cbz x1, .Lsz_ret_a64
    mov x2, x0
    mov x3, x1
.Lsz_loop_a64:
    strb wzr, [x2], #1
    subs x3, x3, #1
    b.ne .Lsz_loop_a64
    dsb sy
    isb
    mov x2, x0
    mov x3, x1
.Lsz_verify_a64:
    ldrb w4, [x2], #1
    cbnz w4, .Lsz_rewipe_a64
    subs x3, x3, #1
    b.ne .Lsz_verify_a64
    b .Lsz_ret_a64
.Lsz_rewipe_a64:
    sub x2, x2, #1
    add x3, x3, #1
.Lsz_reloop_a64:
    strb wzr, [x2], #1
    subs x3, x3, #1
    b.ne .Lsz_reloop_a64
    dsb sy
    isb
.Lsz_ret_a64:
    mov x2, #0
    mov x3, #0
    mov x4, #0
    ret
    .cfi_endproc
    .size kuma_asm_secure_zero, .-kuma_asm_secure_zero

    .global kuma_asm_hash_mix
    .type kuma_asm_hash_mix, %function
kuma_asm_hash_mix:
    hint #34
    .cfi_startproc
    and w1, w1, #0xFF
    eor w0, w0, w1
    movz w2, #0x0193
    movk w2, #0x0100, lsl #16
    mul w0, w0, w2
    mov w2, #0
    ret
    .cfi_endproc
    .size kuma_asm_hash_mix, .-kuma_asm_hash_mix

    .global kuma_asm_trap
    .type kuma_asm_trap, %function
kuma_asm_trap:
    hint #34
    .cfi_startproc
    brk #0xCAFE
    ret
    .cfi_endproc
    .size kuma_asm_trap, .-kuma_asm_trap

#elif defined(__arm__)

    .arch armv7-a
    .text
    .syntax unified
    .thumb
    .thumb_func

    .global kuma_asm_getpid
    .type kuma_asm_getpid, %function
kuma_asm_getpid:
    movw r4, #0xDEAD
    movt r4, #0xBEEF
    movw r5, #0xCAFE
    movt r5, #0xBABE
    eor r6, r4, r4
    cbz r6, .Lok_pid_a32
    bkpt #0xAB
.Lok_pid_a32:
    movs r7, #5
    lsls r7, r7, #2
    eor r7, r7, r6
    dsb sy
    isb
    svc #0
    dsb sy
    isb
    movs r4, #0
    movs r5, #0
    movs r6, #0
    bx lr

    .thumb_func
    .global kuma_asm_xor
    .type kuma_asm_xor, %function
kuma_asm_xor:
    and r0, r0, #0xFF
    and r1, r1, #0xFF
    eors r2, r0, r1
    mov r3, r2
    rors r3, r3, #4
    rors r3, r3, #28
    eors r3, r3, r2
    cbz r3, .Lok_xor_a32
    bkpt #0xAC
.Lok_xor_a32:
    mov r0, r2
    movs r2, #0
    movs r3, #0
    bx lr

    .thumb_func
    .global kuma_asm_mix
    .type kuma_asm_mix, %function
kuma_asm_mix:
    orrs r12, r0, r1
    orrs r12, r12, r2
    orrs r12, r12, r3
    beq .Lmix_zero_a32
    eors r0, r0, r2
    eors r1, r1, r3
    adds r0, r0, r1
    eors r1, r1, r0
    mov r12, #13
    rors r1, r1, r12
    mov r12, #0
    bx lr
.Lmix_zero_a32:
    movw r0, #0x0001
    movt r0, #0x9E37
    movw r1, #0x7C15
    movt r1, #0x9E37
    bx lr

    .thumb_func
    .global kuma_asm_ct_eq
    .type kuma_asm_ct_eq, %function
kuma_asm_ct_eq:
    eors r0, r0, r1
    eors r0, r0, r2
    eors r0, r0, r3
    orrs r1, r0, r0, lsr #16
    orrs r1, r1, r1, lsr #8
    orrs r1, r1, r1, lsr #4
    orrs r1, r1, r1, lsr #2
    orrs r1, r1, r1, lsr #1
    and r1, r1, #1
    eor r0, r1, #1
    movs r1, #0
    bx lr

    .thumb_func
    .global kuma_asm_secure_zero
    .type kuma_asm_secure_zero, %function
kuma_asm_secure_zero:
    cbz r0, .Lsz_ret_a32
    cbz r1, .Lsz_ret_a32
    movs r2, #0
    mov r3, r0
.Lsz_loop_a32:
    strb r2, [r3], #1
    subs r1, r1, #1
    bne .Lsz_loop_a32
    dsb sy
    isb
.Lsz_ret_a32:
    movs r2, #0
    movs r3, #0
    bx lr

    .thumb_func
    .global kuma_asm_hash_mix
    .type kuma_asm_hash_mix, %function
kuma_asm_hash_mix:
    and r1, r1, #0xFF
    eor r0, r0, r1
    movw r2, #0x0193
    movt r2, #0x0100
    mul r0, r0, r2
    movs r2, #0
    bx lr

    .thumb_func
    .global kuma_asm_trap
    .type kuma_asm_trap, %function
kuma_asm_trap:
    bkpt #0xCA
    bx lr

#elif defined(__x86_64__)

    .text
    .intel_syntax noprefix

    .global kuma_asm_getpid
    .type kuma_asm_getpid, @function
kuma_asm_getpid:
    .cfi_startproc
    endbr64
    mov r10, 0xDEADBEEFCAFEBABE
    mov r11, r10
    xor r10, r11
    test r10, r10
    jz .Lok_pid_x64
    ud2
.Lok_pid_x64:
    mov eax, 39
    xor eax, r10d
    lfence
    syscall
    lfence
    xor r10, r10
    xor r11, r11
    xor r8, r8
    xor r9, r9
    ret
    .cfi_endproc
    .size kuma_asm_getpid, .-kuma_asm_getpid

    .global kuma_asm_xor
    .type kuma_asm_xor, @function
kuma_asm_xor:
    .cfi_startproc
    endbr64
    and edi, 0xFF
    and esi, 0xFF
    mov eax, edi
    xor eax, esi
    mov edx, eax
    rol edx, 4
    ror edx, 4
    xor edx, eax
    test edx, edx
    jz .Lok_xor_x64
    ud2
.Lok_xor_x64:
    xor edx, edx
    ret
    .cfi_endproc
    .size kuma_asm_xor, .-kuma_asm_xor

    .global kuma_asm_mix
    .type kuma_asm_mix, @function
kuma_asm_mix:
    .cfi_startproc
    endbr64
    mov rax, rdi
    or rax, rsi
    jz .Lmix_zero_x64
    mov rax, rdi
    xor rax, rsi
    mov rdx, 0x9E3779B97F4A7C15
    imul rax, rdx
    rol rax, 17
    xor rax, rdx
    ror rax, 31
    imul rax, rdx
    xor rdx, rdx
    ret
.Lmix_zero_x64:
    mov rax, 0x9E3779B900010001
    ret
    .cfi_endproc
    .size kuma_asm_mix, .-kuma_asm_mix

    .global kuma_asm_ct_eq
    .type kuma_asm_ct_eq, @function
kuma_asm_ct_eq:
    .cfi_startproc
    endbr64
    mov rax, rdi
    xor rax, rsi
    mov rdx, rax
    shr rdx, 32
    or rax, rdx
    mov rdx, rax
    shr rdx, 16
    or rax, rdx
    mov rdx, rax
    shr rdx, 8
    or rax, rdx
    mov rdx, rax
    shr rdx, 4
    or rax, rdx
    mov rdx, rax
    shr rdx, 2
    or rax, rdx
    mov rdx, rax
    shr rdx, 1
    or rax, rdx
    and eax, 1
    xor eax, 1
    ret
    .cfi_endproc
    .size kuma_asm_ct_eq, .-kuma_asm_ct_eq

    .global kuma_asm_secure_zero
    .type kuma_asm_secure_zero, @function
kuma_asm_secure_zero:
    .cfi_startproc
    endbr64
    test rdi, rdi
    jz .Lsz_ret_x64
    test rsi, rsi
    jz .Lsz_ret_x64
.Lsz_loop_x64:
    mov BYTE PTR [rdi], 0
    inc rdi
    dec rsi
    jnz .Lsz_loop_x64
    mfence
    lfence
.Lsz_ret_x64:
    ret
    .cfi_endproc
    .size kuma_asm_secure_zero, .-kuma_asm_secure_zero

    .global kuma_asm_hash_mix
    .type kuma_asm_hash_mix, @function
kuma_asm_hash_mix:
    .cfi_startproc
    endbr64
    and esi, 0xFF
    xor edi, esi
    mov eax, edi
    mov edx, eax
    shl edx, 24
    lea ecx, [rax + rax*2]
    shl ecx, 7
    imul eax, 16777619
    xor edx, edx
    xor ecx, ecx
    ret
    .cfi_endproc
    .size kuma_asm_hash_mix, .-kuma_asm_hash_mix

    .global kuma_asm_trap
    .type kuma_asm_trap, @function
kuma_asm_trap:
    .cfi_startproc
    endbr64
    ud2
    ret
    .cfi_endproc
    .size kuma_asm_trap, .-kuma_asm_trap

    .att_syntax

#elif defined(__i386__)

    .text
    .intel_syntax noprefix

    .global kuma_asm_getpid
    .type kuma_asm_getpid, @function
kuma_asm_getpid:
    .cfi_startproc
    endbr32
    mov eax, 20
    int 0x80
    ret
    .cfi_endproc
    .size kuma_asm_getpid, .-kuma_asm_getpid

    .global kuma_asm_xor
    .type kuma_asm_xor, @function
kuma_asm_xor:
    .cfi_startproc
    endbr32
    mov eax, DWORD PTR [esp+4]
    xor eax, DWORD PTR [esp+8]
    and eax, 0xFF
    ret
    .cfi_endproc
    .size kuma_asm_xor, .-kuma_asm_xor

    .global kuma_asm_mix
    .type kuma_asm_mix, @function
kuma_asm_mix:
    .cfi_startproc
    endbr32
    mov eax, DWORD PTR [esp+4]
    xor eax, DWORD PTR [esp+12]
    mov edx, DWORD PTR [esp+8]
    xor edx, DWORD PTR [esp+16]
    add eax, edx
    xor edx, eax
    ret
    .cfi_endproc
    .size kuma_asm_mix, .-kuma_asm_mix

    .global kuma_asm_ct_eq
    .type kuma_asm_ct_eq, @function
kuma_asm_ct_eq:
    .cfi_startproc
    endbr32
    mov eax, DWORD PTR [esp+4]
    xor eax, DWORD PTR [esp+8]
    or eax, DWORD PTR [esp+12]
    or eax, DWORD PTR [esp+16]
    sete al
    movzx eax, al
    ret
    .cfi_endproc
    .size kuma_asm_ct_eq, .-kuma_asm_ct_eq

    .global kuma_asm_secure_zero
    .type kuma_asm_secure_zero, @function
kuma_asm_secure_zero:
    .cfi_startproc
    endbr32
    push edi
    mov edi, DWORD PTR [esp+8]
    mov ecx, DWORD PTR [esp+12]
    test edi, edi
    jz .Lsz_ret_x86
    test ecx, ecx
    jz .Lsz_ret_x86
    xor eax, eax
    rep stosb
.Lsz_ret_x86:
    pop edi
    ret
    .cfi_endproc
    .size kuma_asm_secure_zero, .-kuma_asm_secure_zero

    .global kuma_asm_hash_mix
    .type kuma_asm_hash_mix, @function
kuma_asm_hash_mix:
    .cfi_startproc
    endbr32
    mov eax, DWORD PTR [esp+4]
    xor eax, DWORD PTR [esp+8]
    imul eax, 16777619
    ret
    .cfi_endproc
    .size kuma_asm_hash_mix, .-kuma_asm_hash_mix

    .global kuma_asm_trap
    .type kuma_asm_trap, @function
kuma_asm_trap:
    .cfi_startproc
    ud2
    ret
    .cfi_endproc
    .size kuma_asm_trap, .-kuma_asm_trap

#else
    #error "kuma_asm.S: unsupported arch"
#endif
