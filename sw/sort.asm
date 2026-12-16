; ============================================================================
; sort.asm — «Сортировка выбором» на ассемблере WAM-16 (та же программа, что
; sort_manual.bin; используются .equ, выражения и псевдоинструкции LI/MOV/INC/B)
;   Вход:  RAM[N_ADDR] = N, массив с адреса ARR (знаковые 16-битные числа)
;   Выход: массив отсортирован по возрастанию на месте
; ============================================================================
        .equ  N_ADDR, 0x00
        .equ  ARR,    N_ADDR + 1

        .text
        LW    R1, N_ADDR(R0)     ; R1 = N
        ADDI  R7, R1, -1         ; R7 = N - 1
        LI    R2, 0              ; i = 0
outer:  CMP   R2, R7             ; i < N-1 ?
        BGE   done
        MOV   R4, R2             ; min = i
        ADDI  R3, R2, 1          ; j = i + 1
inner:  CMP   R3, R1             ; j < N ?
        BGE   swap
        LW    R5, ARR(R3)        ; A[j]
        LW    R6, ARR(R4)        ; A[min]
        CMP   R5, R6
        BGE   next               ; A[j] >= A[min] — минимум не меняется
        MOV   R4, R3             ; min = j
next:   INC   R3
        B     inner
swap:   LW    R5, ARR(R2)        ; обмен A[i] <-> A[min]
        LW    R6, ARR(R4)
        SW    R6, ARR(R2)
        SW    R5, ARR(R4)
        INC   R2
        B     outer
done:   HALT

        .data
        .org  N_ADDR
        .word 10                 ; N
        .word 42, -7, 15, 0, 99, 3, -120, 15, 8, 1   ; A[0..9]
