; Resides in the diagnostic C128 editor ROM in both halves.
; IX/IY are success/error continuations in the boot ROM AFTER restoring CR.
        org $cf19
        ld a,$40             ; high system ROM, bank 1, bottom 4 KiB common (bank 0)
        ld ($ff00),a
        ld de,$00ff
; CR=$40 leaves VIC I/O enabled. Preserve the March registers without RAM.
page_border macro
        exx
        ld bc,$d020
        inc e                ; alternate E counts pages without RAM or VIC reads
        out (c),e
        exx
        endm
low_pattern:
        ld hl,0
low_fill_page:
        page_border
low_fill:
        ld (hl),d
        inc l
        jr nz,low_fill
        inc h
        bit 4,h
        jr z,low_fill_page
        ld b,2
low_up:
        ld hl,0
low_up_cell_page:
        page_border
low_up_cell:
        ld a,(hl)
        cp d
        jr nz,low_fail
        ld (hl),e
        inc l
        jr nz,low_up_cell
        inc h
        bit 4,h
        jr z,low_up_cell_page
        ld a,d
        ld d,e
        ld e,a
        djnz low_up
        ld b,2
low_down:
        ld hl,$0fff
low_down_cell_page:
        page_border
low_down_cell:
        ld a,(hl)
        cp d
        jr nz,low_fail
        ld (hl),e
        dec hl
        ld a,l
        cp $ff
        jr nz,low_down_cell
        bit 7,h
        jr z,low_down_cell_page
        ld a,d
        ld d,e
        ld e,a
        djnz low_down
        ld hl,0
low_verify_page:
        page_border
low_verify:
        ld a,(hl)
        cp d
        jr nz,low_fail
        inc l
        jr nz,low_verify
        inc h
        bit 4,h
        jr z,low_verify_page
        ld a,d
        or a
        ld de,$55aa
        jr z,low_pattern
        xor a
        ld ($ff00),a
        jp (ix)
low_fail:
        ld e,a
        xor a
        ld ($ff00),a
        jp (iy)
