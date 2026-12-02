; Z80 reset ROM, entirely register-based. DRAM holds test patterns and VIC display data only.
        org 0
vic_screen equ $2000
mmu_cr     equ $ff00
vdc_port   equ $d600

; BC = VDC index port. Wait after selecting a register and before EVERY
; data access, including successive R31 writes. Preserve all but AF.
vdc_data macro value
        local wait_ready
wait_ready:
        in a,(c)
        bit 7,a
        jr z,wait_ready
        inc c
        ld a,value
        out (c),a
        dec c
        endm

vdc_select macro regnum
        ld a,regnum
        out (c),a
        endm

start:
        di
        ld c,$12
        ld hl,$0060
        db $ed,$6e           ; Z280: disable instruction/data caches for DRAM diagnostics
        ld bc,$d020
        ld d,16
blink:
        ld a,d
        out (c),a
        ld hl,10600
blink_delay:
        dec hl
        ld a,h
        or l
        jr nz,blink_delay
        dec d
        jr nz,blink

init_video:
        xor a
        ld (mmu_cr),a        ; RAM bank 0, system ROM high, I/O enabled
        ld bc,$dd00
        ld a,7
        out (c),a
        ld c,2
        ld a,$3f
        out (c),a            ; CIA2 PA0/1 select VIC bank $0000

        ld bc,$d030          ; KERNAL $E170, descending register order
        ld hl,vic_table+$30
vic_init:
        ld a,(hl)
        out (c),a
        dec hl
        dec c
        jp p,vic_init
        ld c,$1a
        xor a
        out (c),a            ; IRQs unused
        ld c,$21
        xor a
        out (c),a            ; black background

        ld bc,vdc_port
        ld hl,vdc_table
vdc_init:
        ld a,(hl)
        inc hl
        bit 7,a
        jr nz,vdc_version
        cp 25                ; set R25 once we know the VDC revision
        jr z,vdc_next
        out (c),a
        vdc_data (hl)
vdc_next:
        inc hl
        jr vdc_init
vdc_version:
        in a,(c)
        and 7
        jr z,vdc_global
        ld a,7               ; horizontal scroll from $E333 for later VDCs
vdc_global:
        ld d,a
        vdc_select 25
        vdc_data d           ; global text colors from R26 ($F0)

; KERNAL $E142 distinguishes PAL by raster >= $109. Bound the scan so a
; stuck VIC cannot prevent an independent VDC from displaying its result.
detect_pal:
        xor a
        ld i,a               ; bits 3/4: PAL/NTSC. Neither means unknown.
        ld h,a               ; bit 0: sampled low raster, bit 1: then sampled high
        ld de,4096
        ld bc,$d011
raster_scan:
        in a,(c)
        bit 7,a
        jr nz,raster_high
        bit 1,h
        jr nz,ntsc
        set 0,h
        jr raster_next
raster_high:
        bit 0,h
        jr z,raster_next
        set 1,h
        inc c
        in a,(c)
        dec c
        cp 9
        jr c,raster_next
        in a,(c)             ; exclude the wrap to line 0 between reads
        bit 7,a
        jr nz,pal
raster_next:
        dec de
        ld a,d
        or e
        jr nz,raster_scan
        jr vdc_font          ; timeout: keep default timing, report UNKNOWN
ntsc:
        ld a,16              ; high raster wrapped without reaching $109
        ld i,a
        jr vdc_font
pal:
        ld a,8
        ld i,a
        ld bc,vdc_port
        vdc_select 0
        vdc_data $7f         ; additional horizontal timing in $FC67
        ld hl,vdc_table+$3f  ; upper reference half PAL R4/R7
        vdc_select 4
        vdc_data (hl)
        inc hl
        inc hl
        vdc_select 7
        vdc_data (hl)

vdc_font:
        ld bc,vdc_port
        vdc_select 18
        vdc_data $20
        vdc_select 19
        vdc_data 0
        vdc_select 31
        ld hl,glyphs
        ld d,64
next_glyph:
        ld e,8
glyph_row:
        vdc_data (hl)
        inc hl
        dec e
        jr nz,glyph_row
        ld e,8               ; VDC advances 16 bytes per character slot
glyph_pad:
        vdc_data 0
        dec e
        jr nz,glyph_pad
        dec d
        jr nz,next_glyph

vdc_screen:
        vdc_select 18
        vdc_data 0
        vdc_select 19
        vdc_data 0
        vdc_select 31
        ld hl,$0800
vdc_clear:
        vdc_data $20
        dec hl
        ld a,h
        or l
        jr nz,vdc_clear
; SP walks a read-only stream of addresses inside the boot ROM.
; RET consumes the next operation; POP consumes its inline parameter.
        ld a,i
        or $20               ; reserve three banner rows during bank 0 tests
        ld i,a
        ld sp,program
        ret
program:
        dw print_absolute,credits,print_absolute,startup_info,print_line,title,video_label,print_line,running
        dw test_ram,$00ff,install_vic_font,partial
extended_program:
        dw clear_extended,print_absolute,credits,print_absolute,startup_info,print_line,title,video_label,print_line,extended,absent,test_ram,$00ff,print_line,extended_second,test_ram,$55aa,install_vic_font,print_line,low_status,probe_editor
; Discard previous results/prompt when SPACE starts a fresh run.
clear_extended:
        ld bc,vdc_port
        vdc_select 18
        vdc_data 0
        vdc_select 19
        vdc_data 0
        vdc_select 31
        ld hl,15*80
clear_old_results:
        vdc_data 32
        dec hl
        ld a,h
        or l
        jr nz,clear_old_results
        ret
after_result:
        dw print_line,live_keys,print_line,key_help,keyboard

; I bit 2 enables the text mirror only after the screen and glyph RAM pass.
vic_store macro
        local skip,done
        ex af,af'
        ld a,i
        bit 2,a
        jr z,skip
        ex af,af'
        ld (de),a
        jr done
skip:   ex af,af'
done:
        endm

; Append to the title using the display cursors left by print_line.
video_label:
        ld a,i
        ld hl,pal_label
        bit 3,a
        jp nz,print_char
        ld hl,ntsc_label
        bit 4,a
        jp nz,print_char
        ld hl,unknown_label
        jp print_char

; DE holds a compact-layout VIC offset. At startup, reserve the first
; three rows for the two-line banner and its separator.
below_banner macro
        local ready
        ld a,i
        bit 5,a
        jr z,ready
        ld a,e
        add a,3*40
        ld e,a
        jr nc,ready
        inc d
ready:
        endm

; The VDC has twice the row stride. Translate the row start first,
; then add the column on each display.
screen_cursor macro column
        ld bc,vdc_port
        sla e
        rl d
        vdc_select 18
        vdc_data d
        vdc_select 19
        if column
        ld a,e
        add a,column         ; fields at columns 8 and 30 fit in this VDC page
        ld e,a
        endif
        vdc_data e
        if column
        ld a,e
        sub column
        ld e,a
        endif
        srl d
        rr e
        if column
        ld a,e
        add a,column
        ld e,a
        endif
        set 5,d              ; VIC screen at $2000
        vdc_select 31
        endm

print_line:
        pop hl
        ld e,(hl)
        ld d,0
        below_banner
        jr print_at
print_absolute:
        pop hl
        ld e,(hl)
        ld d,0
print_at:
        inc hl
        screen_cursor 0
print_char:
        ld a,(hl)
        or a
        ret z
        and $3f
        vic_store
        ex af,af'
wait_char:
        in a,(c)
        bit 7,a
        jr z,wait_char
        inc c
        ex af,af'
        out (c),a
        dec c
        inc de
        inc hl
        jr print_char

; Ascending/descending March C- elements. A complete element spans both
; intervals before changing direction. HL wraps after $ffff.
advance macro
        local keep
        inc hl
        ld a,h
        cp $ff
        jr nz,keep
        ld a,l
        or a
        jr nz,keep
        ld l,5
keep:
        endm
retreat macro
        local keep
        dec hl
        ld a,h
        cp $ff
        jr nz,keep
        ld a,l
        cp 4
        jr nz,keep
        ld hl,$feff
keep:
        endm
absent:
        ld a,$3f
        ld (mmu_cr),a
        ld hl,$1000
        ld de,$00ff
        ld b,2
presence_pair:
        ld (hl),d
        inc hl
        ld (hl),e
        dec hl
        ld a,(hl)
        cp d
        jp nz,failed
        ld a,d
        ld d,e
        ld e,a
        djnz presence_pair
        ret

; Both indicators use I/O only while the VIC screen RAM is under test.
page_check macro
        local same
        ld a,h
        cp c
        jr z,same
        ld c,a
        ld ix,same
        jp display_page
same:
        endm
display_page:
        exx
        ld h,a
        xor a
        ld (mmu_cr),a
        ld bc,$d020
        inc e                ; alternate E counts pages without RAM or VIC reads
        out (c),e
page_border_written:
        ld l,e               ; keep the page counter across cursor positioning
        ld de,1*40
        below_banner
        screen_cursor 30
        ld e,l
        ld a,h
        rrca
        rrca
        rrca
        rrca
        and 15
        ld l,a
        ld a,h
        and 15
        ld h,a
        ld a,l
        cp 10
        jr c,page_high
        sub 57
page_high:
        add a,48
        ld l,a
        vdc_data l
        ld a,h
        cp 10
        jr c,page_low
        sub 57
page_low:
        add a,48
        ld l,a
        vdc_data l
        ld a,$3f
        ld (mmu_cr),a
        exx
        jp (ix)
test_ram:
        exx
        ld e,0
        exx
        pop de
        ld c,0
        ld a,$3f
        ld (mmu_cr),a
        ld hl,$1000
fill_zero:
        page_check
        ld (hl),d
        advance
        ld a,h
        or l
        jr nz,fill_zero
        ld b,2
march_up:
        ld c,0
        ld hl,$1000
up_cell:
        page_check
        ld a,(hl)
        cp d
        jp nz,failed
        ld (hl),e
        advance
        ld a,h
        or l
        jr nz,up_cell
        ld a,d
        cpl
        ld d,a
        cpl
        ld e,a
        djnz march_up
        ld b,2
march_down:
        ld c,0
        ld hl,$ffff
down_cell:
        page_check
        ld a,(hl)
        cp d
        jp nz,failed
        ld (hl),e
        retreat
        ld a,h
        cp $0f
        jr nz,down_cell
        ld a,d
        cpl
        ld d,a
        cpl
        ld e,a
        djnz march_down
        ld c,0
        ld hl,$1000
verify_zero:
        page_check
        ld a,(hl)
        cp d
        jp nz,failed
        advance
        ld a,h
        or l
        jr nz,verify_zero
        xor a
        ld (mmu_cr),a
        ret
failed:
        ld e,a                ; HL address, D expected, E observed
        xor a
        ld (mmu_cr),a
fault_regs:
        exx
        ld sp,error_thread
        ret
error_thread:
        dw clear_vic,print_absolute,credits,print_absolute,startup_info,print_line,title,video_label,print_line,bad,show_error
probe_editor:
        ld hl,$cf19
        ld de,editor_copy
        ld b,editor_end-editor_copy
editor_compare:
        ld a,(de)
        cp (hl)
        jr nz,no_editor
        inc hl
        inc de
        djnz editor_compare
        ld bc,$d506
        ld a,5
        out (c),a
        ld ix,test_hidden_mmu
        ld iy,fault_regs
        jp $cf19
test_hidden_mmu:
        ; Relocate page 1 to physical page FF of bank 0. The CPU uses
        ; $0100-$0104, so no access is decoded as a preset switch at $FF00.
        ld bc,$d50a
        xor a
        out (c),a
        dec c
        dec a
        out (c),a
        ld ix,alias_ok
        ld iy,alias_failed
        jp $cf19
alias_failed:
        ld a,h
        cp 1
        jr nz,restore_fail
        ld h,$ff              ; display physical bank-0 address
restore_fail:
        ld ix,fault_regs
        jr restore_page
alias_ok:
        ld ix,report_ok
restore_page:
        ld bc,$d509
        ld a,1
        out (c),a
        jp (ix)
no_editor:
        ld sp,no_editor_thread
        ret
no_editor_thread:
        dw clear_vic,print_absolute,credits,print_absolute,startup_info,print_line,title,video_label,print_line,unavailable,print_line,live_keys,print_line,retry_help,keyboard
partial:
        ld sp,partial_thread
        ret
partial_thread:
        dw clear_vic,print_line,title,video_label,print_line,limited,print_absolute,credits,print_absolute,startup_info,continue_keys
install_vic_font:
        ld hl,glyphs
        ld de,$2800
        ld bc,64*8
        ldir
        ld a,$3e             ; bank 0, Z80 color RAM window at $1000-$13ff
        ld (mmu_cr),a
        ld hl,$1000
vic_color_clear:
        ld (hl),1            ; white foreground for all 1024 VIC color cells
        inc hl
        ld a,h
        cp $14
        jr nz,vic_color_clear
        xor a
        ld (mmu_cr),a        ; restore boot/Editor configuration
        ld bc,$d018
        ld a,$8a             ; bank 0: screen $2000, RAM character base $2800
        out (c),a
        ld a,i
        or 4
        ld i,a
        ret
clear_vic:
        ld a,i
        bit 2,a
        ret z
        ld hl,vic_screen
        ld bc,1000
clear_cell:
        ld (hl),32
        inc hl
        dec bc
        ld a,b
        or c
        jr nz,clear_cell
        ret
report_ok:
        ld a,i
        and $df              ; switch to compact extended results layout
        ld i,a
        ld sp,ok_thread
        ret
ok_thread:
        dw clear_extended,clear_vic,print_absolute,credits,print_line,results_video,video_label,print_line,good,$e400,print_line,live_keys,keyboard
continue_keys:
        ld sp,after_result
        ret

; Preserve the first fault across printing via the alternative register set.
show_error:

        ld de,1*40
        below_banner
        screen_cursor 8
        exx
        ld sp,hex_thread
        ret
hex_thread:
        dw hex_h,hex_l,hex_space,hex_d,hex_space,hex_e,print_line,live_keys,print_line,retry_help,keyboard
hex_h:  ld a,h
        jr hex_byte
hex_l:  ld a,l
        jr hex_byte
hex_d:  ld a,d
        jr hex_byte
hex_e:  ld a,e
hex_byte:
        exx
        ld h,a
        rrca
        rrca
        rrca
        rrca
        and 15
        ld l,a
        ld a,h
        and 15
        ld h,a
        ld a,l
        cp 10
        jr c,hi_digit
        sub 57
hi_digit:
        add a,48
        vic_store
        ld l,a
        vdc_data l
        inc de
        ld a,h
        cp 10
        jr c,lo_digit
        sub 57
lo_digit:
        add a,48
        jr hex_emit
hex_space:
        exx
        ld a,32
hex_emit:
        vic_store
        ld l,a
        vdc_data l
        inc de
        exx
        ret

; Show the 8 CIA rows and the 3 VIC-IIe extension rows as live hex masks.
keyboard:
        ld ix,211
        ld iy,wait_digits
        ld sp,wait_thread
        ret
wait_thread:
        dw wait_label,wait_display,keyboard_ports
wait_cursor macro column
        local ready
        ld de,16*40
        ld a,i
        bit 5,a
        jr z,ready
        ld de,9*40
ready:
        screen_cursor column
        endm
wait_label:
        wait_cursor 0
        ld hl,auto_help+1
        jp print_char
wait_display:
        wait_cursor 17
        ld a,(iy+0)
        vic_store
        vdc_data (iy+0)
        inc de
        ld a,(iy+1)
        vic_store
        vdc_data (iy+1)
        ret
keyboard_ports:
        ld bc,$dc03
        xor a
        out (c),a
        dec c
        ld a,$ff
        out (c),a
scan_start:
        ld bc,$d020
        in a,(c)
        inc a
        out (c),a
        ld de,3*40
        below_banner
        screen_cursor 0
        exx
        ld h,$fe
        ld l,0
scan_row:
        ld bc,$d02f
        ld a,7
        out (c),a
        ld bc,$dc00
        ld a,l
        cp 8
        ld a,h
        jr c,cia_row
        ld a,$ff
        out (c),a
        ld bc,$d02f
        ld a,h
cia_row:
        out (c),a
        ld bc,$dc01
        in a,(c)
        cpl
        ld d,a
        ld a,l
        cp 4
        jr nz,scan_space
check_m:
        bit 4,d              ; CIA1 PA4/PB4: M
        jr z,show_keys
        ld a,i
        bit 1,a              ; armed only after the worker measured VRAM
        jp nz,$e403
        jr show_keys
scan_space:
        cp 7
        jr nz,show_keys
        bit 4,d
        jr nz,space_down
        ld a,i
        and $fe
        ld i,a
        jr show_keys
space_down:
        ld a,i
        bit 0,a
        jr nz,show_keys
start_extended:
        ld a,i
        and $18
        or $21               ; latch Space, show bank 0 banner, disarm M
        ld i,a
        ld sp,extended_program
        ret
show_keys:
        ld a,d
        ld sp,key_thread
        jp hex_byte
key_thread:
        dw hex_space,next_row
next_row:
        rlc h
        inc l
        ld a,l
        cp 11
        jr nz,scan_row
        exx
        dec ix
        ld a,ixh
        or ixl
        jp nz,scan_start
        inc iy
        inc iy
        ld ix,211
        ld sp,wait_tick_thread
        ret
wait_tick_thread:
        dw wait_display,wait_continue
wait_continue:
        ld a,(iy+0)
        cp '0'
        jp nz,scan_start
        ld a,(iy+1)
        cp '0'
        jp nz,scan_start
wait_expired:
        jp start_extended

auto_help: db 240,"AUTO CONTINUE IN 20 S",0
wait_digits: db "201918171615141312111009080706050403020100"
credits: db 0,"C128 Z80 DIAGNOSTIC ROM BY YTM/ELYSIUM",0
startup_info: db 40,"STARTS WITHOUT WORKING RAM, CIA OR 8502",0
title:   db 0,"C128 Z80 RAM DIAGNOSTIC",0
results_video: db 160,"VIDEO STANDARD:",0
pal_label: db "  VIC PAL",0
ntsc_label: db "  VIC NTSC",0
unknown_label: db "  VIC UNKNOWN",0
running: db 40,"BANK 0 STARTUP RAM TEST  PAGE   ",0
low_status: db 40,"BANK 0: TESTING RAM HIDDEN BY ROM/MMU   ",0
unavailable: db 40,"PASS 61435 EXTENDED - EDITOR UNAVAILABLE",0
extended: db 40,"BANK 0 RAM PASS 1/2      PAGE           ",0
extended_second: db 40,"BANK 0 RAM PASS 2/2      PAGE           ",0
good:    db 40,"PASS 65536 BYTES  BANK 0                ",0
limited: db 40,"PASS 61435 BYTES  BANK 0 STARTUP TEST",0
bad:     db 40,"FAIL                   (ADDR EXP GOT)   ",0
key_help: db 200,"SPACE: START EXTENDED TEST",0
retry_help: db 200,"SPACE: RETRY EXTENDED TEST",0
live_keys: db 80,"CIA1 KEY MATRIX - LIVE ROWS 0-10        ",0
editor_copy:
        incbin "build/low.bin"
editor_end:
vic_table:
        include "video_tables.inc"
vdc_table equ vic_table+$31
glyphs:
        include "glyphs.inc"
rom_used:
        defs $1000-$,$ff
