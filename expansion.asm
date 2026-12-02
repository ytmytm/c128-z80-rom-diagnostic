; Extended-only image in C128 KERNAL ROM, entered AFTER the bank-0 tests.
; Workspace and normal CALL stack are in verified bank 0. While a test bank is mapped
; there is no stack access: the $0100 aperture selects one physical page.
        org $e400
cr equ $ff00
vdc equ $d600
saved_sp equ $3800
bankno equ $3802
page equ $3803
seed equ $3804
limit equ $3805
original equ $3806           ; four bytes
observed equ $380a           ; four bytes
vlimit equ $380e
probe_base equ $380f
passmode equ $3810
fault_at equ $3811
fault_data equ $3813
saved28 equ $3815
rowno equ $3816
upper_count equ $3817
text_mode equ $3818
vic_ptr equ $3819
march_step equ $381b
space_state equ $381c
saved24 equ $381d
bitmap_keys_held equ $381e
vic_colors equ $381f
vdc_colors equ $3820
block_fill_value equ $3821
timeout_left equ $3822
timeout_polls equ $3823
timeout_bitmap equ $3825
timeout_text equ $3840       ; 22-byte countdown string
vic_screen_copy equ $3a00    ; 1000 bytes below the extended-test stack
matrix equ $3900             ; eight active-high CIA1 row masks
        jp entry             ; boot ROM entry points $E400 and $E403
        jp optional_march
entry:
        ld (saved_sp),sp
        ld sp,$3f00
        ld bc,$d506
        xor a
        out (c),a            ; disable common RAM for page-bank selection
        ld a,2
        ld (rowno),a
        ld hl,active_msg
        call line
        ld a,5
        ld (rowno),a
        ld hl,working
        call line
        call detect_banks
        ld a,(limit)
        cp 1
        jr z,peripherals
        ld a,1
test_bank:
        ld (bankno),a
        add a,5
        ld (rowno),a
        ld hl,bank_msg
        call line
        ld a,(bankno)
        add a,'0'
        call put_char
        ld hl,marching
        call string
        ld a,13
        ld (rowno),a
        ld hl,page_msg
        call line
        xor a
        call march
        jr c,bank_fault
        ld a,$55
        call march
        jr c,bank_fault
        ld hl,passed
        jr bank_report
bank_fault:
        ld hl,failed
bank_report:
        push hl
        ld hl,erase_page
        call line
        ld a,(bankno)
        add a,5
        ld (rowno),a
        ld hl,bank_msg_end-bank_msg+marching_end-marching-1
        call row_cursor
        pop hl
        call string
        ld a,(passmode)
        or a
        call nz,details
        ld a,(bankno)
        inc a
        ld hl,limit
        cp (hl)
        jr c,test_bank
peripherals:
        ld a,9
        ld (rowno),a
        ld hl,probe_vram_msg
        call line
        call video_test
video_finished:
        ld a,10
        ld (rowno),a
        ld hl,cia_msg
        call line
        ld b,$dc
        call cia_timers
        ld b,$dd
        call cia_timers
        call sid_tones
        ld hl,sid_result
        call line
        call visual_tests
visual_finished:
        ld a,(vlimit)
        cp 1
        ld hl,done_msg
        jr z,show_done
        ld a,i
        or 7                 ; keep VIC text, latch bitmap Space, enable M in the idle scanner
        ld i,a
        ld hl,menu_msg
show_done:
        ld a,14
        ld (rowno),a
        call line
        ld sp,(saved_sp)
        ret

; Enter with A = physical bank; page/offset in memory and L respectively.
; No push/call/ret between map and unmap. KERNAL ROM stays visible.
map macro
        ld bc,$d50a
        out (c),a
        dec c
        ex af,af'
        ld a,(page)
        out (c),a
        ex af,af'
        rrca
        rrca                 ; match CR bank bits to P1H
        ld (cr),a
        endm
unmap macro
        ld bc,$d50a
        xor a
        out (c),a
        dec c
        inc a
        out (c),a
        xor a
        ld (cr),a
        endm

; Probe bank tags directly, independently of page-1 relocation.
; CR bit 1 exposes RAM under BASIC low; upper KERNAL remains visible.
direct_bank macro
        rrca
        rrca
        or 2
        ld (cr),a
        endm
probe_read:
        direct_bank
        ld a,($605a)
        ld e,a
        xor a
        ld (cr),a
        ret
probe_write:
        direct_bank
        ld a,e
        ld ($605a),a
        xor a
        ld (cr),a
        ret
check_aperture:
        map
        ld e,(hl)
        unmap
aperture_sample:
        ld a,d
        cp e
        ret
detect_banks:
        ld a,$60
        ld (page),a
        ld hl,$015a
        ld ix,original
        ld d,0
save_probes:
        ld a,d
        call probe_read
        ld (ix+0),e
        inc ix
        inc d
        bit 2,d
        jr z,save_probes
        ; Establish bank 1 independently. A decoder fault that mirrors bank 0
        ; must not let the destructive March overwrite workspace and stack.
        ld e,$69
        call base_pair
        jr nz,base_bad
        ld e,$96
        call base_pair
        jr z,base_good
base_bad:
        ld a,1
        jr topology
base_good:
        ld a,1
        call check_aperture  ; D holds the expected bank 1 tag
        ld a,5
        jr nz,topology
        ld e,$39
        call signatures
        call classify
        ld (upper_count),a
        ld e,$c6             ; inverted signatures must yield same topology
        call signatures
        call classify
        ld b,a
        ld a,(upper_count)
        cp b
        jr z,topology
        xor a
topology:
        ld (upper_count),a
        ld ix,original
        ld d,0
restore_probes:
        ld e,(ix+0)
        ld a,d
        call probe_write
        inc ix
        inc d
        bit 2,d
        jr z,restore_probes
        ld hl,unknown
        ld a,(upper_count)
        cp 1
        jr nz,check_upper
        ld hl,base_warning
        jr detected
check_upper:
        cp 5
        jr nz,upper_aperture
        ld hl,base_map_warning
        ld a,1
        jr detected
upper_aperture:
        cp 3
        jr nz,upper_topology
        ld hl,upper_map_warning
        jr two
upper_topology:
        cp 4
        jr z,four
        cp 2
        jr nz,two
        ld hl,aliased
two:    ld a,2
        jr detected
four:   ld hl,independent
detected:
        ld (limit),a
        jp string
base_pair:
        xor a
        call probe_write
        ld a,e
        cpl
        ld e,a
        ld d,a
        ld a,1
        call probe_write
        ld a,1
        call probe_read
        ld a,e
        cp d
        ret nz
        xor a
        call probe_read
        ld a,d
        cpl
        cp e
        ret
signatures:
        ld a,e
        ld (probe_base),a
        ld d,0
write_sig:
        ld a,d
        call probe_write
        inc e
        inc d
        bit 2,d
        jr z,write_sig
        ld ix,observed
        ld d,0
read_sig:
        ld a,d
        call probe_read
        ld (ix+0),e
        inc ix
        inc d
        bit 2,d
        jr z,read_sig
        ret
classify:
        ld a,(probe_base)
        ld c,a
        ld a,(observed+3)
        sub c
        cp 3
        jr nz,ambiguous
        ld a,(observed+2)
        sub c
        cp 2
        jr nz,ambiguous
        ld a,(observed)
        sub c
        ld b,a
        ld a,(observed+1)
        sub c
        dec a
        cp b
        jr nz,ambiguous
        ld a,b
        or a
        jr z,verify_upper_map
        ld a,b
        cp 2
        jr nz,ambiguous
        ld a,2
        ret
verify_upper_map:
        ld a,(observed+2)
        ld d,a
        ld a,2
        call check_aperture
        ld a,3
        ret nz
        ld a,(observed+3)
        ld d,a
        ld a,3
        call check_aperture
        ld a,3
        ret nz
        inc a
        ret
ambiguous:
        xor a
        ret

; Six full-bank elements for each seed. A later read can expose aliases
; between different pages because each write phase spans the entire bank.
sweep macro verify,writeback,down
        local pages,cells
        call next_march_step
        if down
        ld a,255
        else
        xor a
        endif
        ld (page),a
pages:
        push de
        ld hl,5
        call row_cursor
        ld a,(page)
        call hex
        pop de
        ld a,(bankno)
        map
        if down
        ld hl,$01ff
        else
        ld hl,$0100
        endif
cells:
        if verify
        ld a,(hl)
        cp d
        jp nz,mismatch
        endif
        if writeback
        ld (hl),e
        endif
        if down
        dec l
        ld a,l
        cp 255
        else
        inc l
        endif
        jr nz,cells
        unmap
        ld a,(page)
        if down
        sub 1
        else
        add a,1
        endif
        ld (page),a
        jr nc,pages
        endm
next_march_step:
        push de
        ld hl,21
        call row_cursor
        ld hl,march_step
        inc (hl)
        ld a,(hl)
        add a,'0'
        call put_char
        pop de
        ret
march:
        push af
        ld hl,8
        call row_cursor
        ld hl,seed_msg
        call string
        pop af
        push af
        call hex
        ld hl,step_msg
        call string
        xor a
        ld (march_step),a
        pop af
        ld d,a
        ld e,a
        sweep 0,1,0
bank_check_up:
        ld a,d
        cpl
        ld e,a
        sweep 1,1,0
        ld a,d
        ld d,e
        ld e,a
        sweep 1,1,0
        ld a,d
        ld d,e
        ld e,a
        sweep 1,1,1
        ld a,d
        ld d,e
        ld e,a
        sweep 1,1,1
        ld d,e
        sweep 1,0,1
        xor a
        ld (passmode),a
        ret
mismatch:
        ld e,a
        unmap
        ld a,(page)
        ld h,a
        ld (fault_at),hl
        ld (fault_data),de
        ld a,1
        ld (passmode),a
        scf
        ret

; VDC primitives. BC always returns to the index port.
select_reg:
        ld bc,vdc
        out (c),a
ready:
        ld bc,vdc
        in a,(c)
        bit 7,a
        jr z,ready
        ret
emit:
        push af
        call ready
        pop af
        inc c
        out (c),a
        dec c
        ret
fetch:
        call ready
        inc c
        in a,(c)
        dec c
        ret
address:
        ld a,18
        call select_reg
        ld a,h
        call emit
        ld a,19
        call select_reg
        ld a,l
        call emit
        ld a,31
        jp select_reg
line:
        push hl
        ld hl,0
        call row_cursor
        pop hl
        jr string
row_cursor:
        ld a,(rowno)
        push hl
        ld de,40
vic_offset:
        add hl,de
        dec a
        jr nz,vic_offset
        ld de,$2000
        add hl,de
        ld (vic_ptr),hl
        pop hl
        ld a,(rowno)
        ld de,80
line_offset:
        add hl,de
        dec a
        jr nz,line_offset
        jp address
string:
        ld a,(hl)
        inc hl
        or a
        ret z
        and $3f
        call put_char
        jr string
hex:
        push af
        rrca
        rrca
        rrca
        rrca
        call nibble
        pop af
nibble:
        and 15
        cp 10
        jr c,digit
        sub 57
digit:  add a,48
        jp put_char
details:
        ld hl,(fault_at)
        ld a,h
        call hex
        ld a,l
        call hex
        ld a,32
        call put_char
        ld de,(fault_data)
        ld a,d
        call hex
        ld a,32
        call put_char
        ld a,e
        jp hex
put_char:
        push hl
        ld hl,(vic_ptr)
        ld (hl),a
        inc hl
        ld (vic_ptr),hl
        pop hl
        jp emit

; Backup displayed screen/attributes ($0000-$0fff) and glyphs ($2000-$23ff)
; using the current address mapping. Copy them to the same logical addresses
; after selecting the detected chip geometry, before testing free pages.
copy_assets:
        ld de,$1800          ; back up VDC text below the VIC screen and RAM font
        ld hl,0
assets_page:
        call address
assets_byte:
        ld a,(passmode)
        or a
        jr nz,assets_put
        call fetch
        ld (de),a
        jr assets_next
assets_put:
        ld a,(de)
        call emit
assets_next:
        inc de
        inc l
        jr nz,assets_byte
        inc h
        ld a,h
        cp 8
        jr nz,assets_attr
        ld de,$2c00          ; attributes, then VDC font at $3400
assets_attr:
        cp $10
        jr nz,assets_end
        ld h,$20
assets_end:
        ld a,h
        cp $24
        jr nz,assets_page
        ret
set28:
        push af
        ld a,28
        call select_reg
        pop af
        jp emit

; Two saved locations with opposite tags in both orders. A0..A14 match,
; so a 16 KiB device aliases the pair when addressed in 64 KiB mode.
size_probe:
        ld hl,$1f00
        call address
        call fetch
        push af
        ld hl,$9f00
        call address
        call fetch
        push af
        ld d,$55
        ld e,$aa
        call probe_pair
        push af
        ld d,$aa
        ld e,$55
        call probe_pair
        ld d,a
        pop af
        cp d
        jr z,size_agrees
        ld a,1
size_agrees:
        ld d,a
        ld hl,$9f00
        call address
        pop af
        call emit
        ld hl,$1f00
        call address
        pop af
        call emit
        ld a,d
        ret
probe_pair:
        ld hl,$1f00
        call address
        ld a,d
        call emit
        ld hl,$9f00
        call address
        ld a,e
        call emit
        call address
        call fetch
        cp e
        jr nz,size_bad
        ld hl,$1f00
        call address
        call fetch
        cp d
        jr z,size64
        cp e
        jr nz,size_bad
        ld a,$40
        ret
size64: ld a,0              ; exclusive end page wraps at $100
        ret
size_bad:
        ld a,1
        ret

video_test:
        xor a
        ld (passmode),a
        call copy_assets
        ld a,28
        call select_reg
        call fetch
        ld (saved28),a
        or $10
        call set28
        call size_probe
        ld (vlimit),a
        or a
        jr z,geometry_ready
        ld a,(saved28)
        call set28
geometry_ready:
        ld a,1
        ld (passmode),a
        call copy_assets
        ld hl,vram_msg
        call line
        ld a,(vlimit)
        cp 1
        ld hl,unknown_vdc
        jp z,string
        or a
        ld hl,k16
        jr nz,size_text
        ld hl,k64
size_text:
        call string
        xor a
        ld (seed),a
v_pattern:
        xor a
        ld (passmode),a
v_sweep:
        ld hl,13
        call row_cursor
        ld a,(passmode)
        or a
        ld hl,write_msg
        jr z,v_stage
        ld hl,read_msg
v_stage:
        call string
        ld a,(seed)
        call hex
        ld hl,video_page_msg
        call string
        ld hl,$1000
v_page:
        push hl
        ld hl,27
        call row_cursor
        pop hl
        ld a,h
        call hex
        call address
v_byte:
        ld a,(seed)
        xor h
        xor l
        ld d,a
        ld a,(passmode)
        or a
        jr nz,v_check
        ld a,d
        call emit
        jr v_next
v_check:
        call fetch
        cp d
        jr nz,v_error
v_next:
        inc l
        jr nz,v_byte
        inc h
        ld a,h
        cp $20
        jr nz,v_end
        ld h,$24
v_end:
        ld a,(vlimit)
        cp h
        jr nz,v_page
        ld a,(passmode)
        xor 1
        ld (passmode),a
        jr nz,v_sweep
        ld a,(seed)
        cpl
        ld (seed),a
        or a
        jr nz,v_pattern
        ld hl,vram_msg
        call line
        ld a,(vlimit)
        or a
        ld hl,quick16
        jr nz,v_pass
        ld hl,quick64
v_pass:
        jp string
v_error:
        ld (fault_at),hl
        ld e,a
        ld (fault_data),de
        ld hl,vram_msg
        call line
        ld hl,failed
        call string
        call details
        ld hl,blank_tail
        jp string

optional_march:
        ld sp,$3f00          ; saved_sp still points to the boot ROM continuation
        ld bc,vdc
        ld a,2
        ld (rowno),a
        ld hl,march_plan
        call line
        ld a,3
        ld (rowno),a
        ld hl,blank_row
        call line
        ld a,14
        ld (rowno),a
        ld hl,march_running
        call line
        ld a,12
        ld (rowno),a
        ld hl,vram_msg
        call line
        ld a,(vlimit)
        or a
        ld hl,k16
        jr nz,march_size
        ld hl,k64
march_size:
        call string
        xor a
        call vram_march
        jr nz,march_failed
        ld a,$55
        call vram_march
        jr nz,march_failed
        ld hl,march_passed
        call line
        jr march_done
march_failed:
        ld (fault_at),hl
        ld e,a
        ld (fault_data),de
        ld hl,march_fail_msg
        call line
        call details
        ld hl,blank_tail
        call string
march_done:
        ld a,i
        and $fd              ; disarm M
        or 5                 ; keep VIC text; only a new Space press may restart
        ld i,a
        ld hl,done_msg
        jp show_done

; Each March element traverses BOTH free regions before the next starts.
; D is the expected byte, E its complement. A mismatch returns immediately
; with HL, D and A holding the address, expected and actual.
vram_sweep macro step,down,verify,writeback
        local pages,cells,next_page
        ld a,step
        call vram_heading
        if down
        ld a,(vlimit)
        dec a
        ld h,a
        ld l,$ff
        else
        ld hl,$1000
        endif
pages:
        call vram_page
        if down = 0
        call address
        endif
cells:
        if down
        call address         ; R31 only auto-increments
        endif
        if verify
        call fetch
        cp d
        ret nz
        endif
        if writeback
        if verify
        call address         ; the read advanced R18/R19: rewrite SAME cell
        ld a,e
        else
        ld a,d
        endif
        call emit
        endif
        if down
        dec l
        ld a,l
        cp $ff
        jr nz,cells
        dec h
        ld a,h
        cp $23
        jr nz,next_page
        ld h,$1f             ; skip the displayed character generator
next_page:
        ld a,h
        cp $0f
        else
        inc l
        jr nz,cells
        inc h
        ld a,h
        cp $20
        jr nz,next_page
        ld h,$24
next_page:
        ld a,(vlimit)
        cp h
        endif
        jr nz,pages
        if verify AND writeback
        ld a,d
        ld d,e
        ld e,a
        endif
        endm

vram_march:
        ld (seed),a
        ld d,a
        cpl
        ld e,a
        vram_sweep 1,0,0,1
        vram_sweep 2,0,1,1
        vram_sweep 3,0,1,1
        vram_sweep 4,1,1,1
        vram_sweep 5,1,1,1
        vram_sweep 6,1,1,0
        xor a
        ret

vram_page:
        push hl
        push de
        ld hl,36
        call row_cursor
        pop de
        pop hl
        ld a,h
        call hex
vram_page_shown:
        ret

vram_heading:
        push de
        push af
        ld hl,13
        call row_cursor
        ld hl,v_march_msg
        call string
        ld a,(seed)
        call hex
        ld a,32
        call put_char
        pop af
        push af
        add a,'0'
        call put_char
        pop af
        cp 4
        ld hl,v_up_msg
        jr c,v_direction
        ld hl,v_down_msg
v_direction:
        call string
        pop de
        ret

; One-shot timer underflow using phi2. Require a stopped timer and its
; own pending ICR bit. Do not enable IRQ/NMI or touch the keyboard ports.
cia_timers:
        ld e,0
cia_one:
        ld c,$0d
        ld a,$7f
        out (c),a
        ld a,e
        add a,$0e
        ld c,a
        xor a
        out (c),a
        ld c,$0d
        in a,(c)
        ld a,e
        add a,a
        add a,4
        ld c,a
        ld a,$80
        out (c),a
        inc c
        xor a
        out (c),a
        ld a,e
        add a,$0e
        ld c,a
        ld a,$19
        out (c),a
        in a,(c)
        and 1
        jr z,cia_bad
        ld d,0
cia_wait:
        in a,(c)
        bit 0,a
        jr z,cia_stopped
        dec d
        jr nz,cia_wait
cia_bad:
        ld hl,t_bad
        jr cia_result
cia_stopped:
        ld c,$0d
        in a,(c)
        ld d,a
        ld a,e
        inc a
        and d
        jr z,cia_bad
        ld hl,t_ok
cia_result:
        push bc
        push de
        ld bc,vdc
        call string
        pop de
        pop bc
        inc e
        bit 1,e
        jr z,cia_one
        ret

; Subjective three-voice audio path test, like the Commodore diagnostics.
; Do not report PASS for a tone the CPU cannot hear.
sid_tones:
        ld a,11
        ld (rowno),a
        ld hl,sid_msg
        call line
        ld bc,$d418
        ld a,15
        out (c),a
        ld c,0
        ld e,16
sid_voice:
        xor a
        out (c),a
        inc c
        out (c),e
        inc c
        inc c
        inc c
        out (c),a
        inc c
        out (c),a
        inc c
        ld a,$f0
        out (c),a
        dec c
        dec c
        ld a,$21
        out (c),a
        ld hl,24000
sid_wait:
        dec hl
        ld a,h
        or l
        jr nz,sid_wait
        ld a,$20
        out (c),a
        inc c
        inc c
        inc c
        ld a,e
        add a,8
        ld e,a
        ld a,c
        cp 21
        jr nz,sid_voice
        ld c,$18
        xor a
        out (c),a
        ret
sid_msg: db "SID: LISTEN FOR THREE RISING TONES",0
sid_result: db "SID: 3 RISING TONES (LISTENING TEST)",0
base_warning: db "BANK 1 ALIASED? SKIP BANKS",0
active_msg: db "EXTENDED TESTS RUNNING",0
seed_msg: db "SEED ",0
step_msg: db " STEP  /6",0
menu_msg: db "DONE - SPACE: REPEAT   M: VDC RAM MARCH ",0
march_plan: db "VDC MARCH: TWO PATTERNS, SIX STEPS EACH ",0
march_running: db "TESTING VDC RAM - PLEASE WAIT           ",0
march_passed: db "VDC MARCH PASS                        ",0
march_fail_msg: db "VDC MARCH FAIL ",0
done_msg: db "DONE - PRESS SPACE TO REPEAT TESTS      ",0
write_msg: db "WRITE ",0
read_msg: db "CHECK ",0
video_page_msg: db " PAGE ",0
v_march_msg: db "MARCH ",0
v_up_msg: db "/6 UP   PAGE ",0
v_down_msg: db "/6 DOWN PAGE ",0
quick16: db "16K QUICK PASS (11K TESTED)    ",0
quick64: db "64K QUICK PASS (59K TESTED)    ",0
blank_row: db "                                        ",0
blank_tail: db "                ",0
working: db "BANK PROBE: ",0
unknown: db "AMBIGUOUS - SKIP 2/3",0
base_map_warning: db "BANK 1 PAGE MAP FAIL",0
upper_map_warning: db "256K - PAGE MAP FAIL 2/3",0
aliased: db "128K - 2/3 MIRROR 0/1",0
independent: db "256K - FOUR DISTINCT BANKS",0
bank_msg: db "BANK ",0
bank_msg_end:
marching: db " MARCH 00/FF 55/AA ",0
marching_end:
page_msg: db "PAGE ",0
erase_page: db "                           ",0
passed: db "PASS",0
failed: db "FAIL ",0
probe_vram_msg: db "VDC VRAM DETECTING SIZE",0
vram_msg: db "VDC VRAM ",0
k16: db "16K ",0
k64: db "64K ",0
unknown_vdc: db "SIZE UNKNOWN - TEST SKIPPED",0
cia_msg: db "CIA1 A/B, CIA2 A/B: ",0
t_ok: db "OK ",0
t_bad: db "BAD ",0

; R25 low bits include the revision-specific horizontal scroll.
mode25:
        push af
        ld a,25
        call select_reg
        pop af
        jp emit
colors26:
        push af
        ld a,26
        call select_reg
        pop af
        jp emit

; Write D to HL consecutive bytes starting at the current R31 cursor.
fill_vdc:
        ld a,d
        call emit
        dec hl
        ld a,h
        or l
        jr nz,fill_vdc
        ret

visual_tests:
        ld hl,$2000
        ld de,vic_screen_copy
        ld bc,1000
        ldir
        call clear_vic_panel
        xor a
        ld (passmode),a
        call copy_assets
        ld a,25
        call select_reg
        call fetch
        and $3f
        ld (text_mode),a
        ld hl,0
        call address
        ld hl,2000
        ld d,32
        call fill_vdc
        ld bc,$d02f
        ld a,7
        out (c),a            ; deselect the three extra C128 rows
        ld bc,$dc00
        ld a,$7f
        out (c),a           ; CIA1 PA7 selects the row containing Space
        call sample_space
        ld (space_state),a
        ld ix,color_pairs
        ld a,1               ; packed decimal panel number
global_panel:
        push af
        ld a,12
        ld (rowno),a
        ld hl,global_label
        call line
        pop af
        push af
        call hex
        ld hl,global_hint
        call string
        ld a,(ix+0)
        call colors26
        ld a,13
        ld (rowno),a
        ld hl,text_label
        call line
        ld a,(ix+0)
        rrca
        rrca
        rrca
        rrca
        call color_name
        call string
        ld hl,bg_label
        call string
        ld a,(ix+0)
        call color_name
        call string
        call global_timeout
global_visible:
        pop af
        add a,1
        daa
        ld d,a
        inc ix
        ld a,(ix+0)
        or a
        ld a,d
        jr nz,global_panel
        ld a,$f0
        call colors26
        ld a,12
        ld (rowno),a
        ld hl,blank_row
        call line
        ld a,13
        ld (rowno),a
        ld hl,attr_expect
        call line
        ld a,14
        ld (rowno),a
        ld hl,attr_next
        call line
        ld hl,$0800
        call address
        ld hl,2000
        ld d,$0f
        call fill_vdc
        ; Four swatches per row leave 20 columns for each full name.
        ld hl,0              ; top left text cell of the swatch
        ld d,0               ; RGBI index
swatch:
        push hl
        ld bc,$0800
        add hl,bc
        call address
        push hl
        set 6,d              ; reverse spaces into solid foreground
        ld hl,20
        call fill_vdc
        pop hl
        ld bc,80
        add hl,bc
        call address
        ld hl,20
        call fill_vdc
        res 6,d
        pop hl
        push hl
        ld bc,160
        add hl,bc
        call address
        ld a,d
        call color_name
swatch_letter:
        ld a,(hl)
        inc hl
        or a
        jr z,swatch_done
        and $3f
        call emit
        jr swatch_letter
swatch_done:
        pop hl
        ld bc,20
        add hl,bc
        inc d
        ld a,d
        and 3
        jr nz,swatch
        ld bc,160            ; skip second swatch line and its caption
        add hl,bc
        bit 4,d
        jr z,swatch
        ld a,(text_mode)
        or $40
        call mode25
attributes_visible:
        call wait_for_space
attributes_accepted:
        ld a,(text_mode)
        call mode25
        ld hl,0
        call address
        ld hl,2000
        ld d,32
        call fill_vdc
        call clear_vic_panel
        ld a,6
        ld (rowno),a
        ld hl,controls_title
        call line
        ld hl,bitmap_legend
        ld a,8
legend_line:
        ld (rowno),a
        call line
        ld a,(hl)
        or a
        jr z,legend_done
        ld a,(rowno)
        inc a
        jr legend_line
legend_done:
        ld a,15
        ld (rowno),a
        ld hl,draw_hint
        call line
help_visible:
        call wait_for_space
help_accepted:
        call clear_vic_panel
        ld a,12
        ld (rowno),a
        ld hl,bitmap_label
        call line
        ld a,13
        ld (rowno),a
        ld hl,bitmap_hint
        call line
        ; Show only the drawing captions starting at $03c0. The first
        ; eight bitmap scanlines occupy $0000-$027f, clear of text and font.
        ld a,6
        call select_reg
        ld a,2
        call emit
        ld hl,12*80
        call display_start
        ld e,2
        call panel_interval
        ld hl,0
        call address
        ld hl,$6000          ; VIC bank 1 bitmap, 8 bytes per character cell
        ld d,0               ; scanline 0..199
bitmap_row:
        push hl
        ld e,0               ; byte column 0..79
bitmap_byte:
        ld a,d
        cp 199
        jr z,grid_line
        and 15
        jr z,grid_line
        ld a,e
        cp 79
        jr z,grid_line
        and 7
        jr z,grid_edge
        ld a,e
        cp 24
        ld a,$aa             ; one-pixel vertical stripes
        jr c,plot
        ld a,e
        cp 48
        ld a,d
        jr c,stripe_row      ; one-pixel horizontal stripes
        rrca
        rrca                 ; four-pixel checkerboard
        and 1
        ld a,$0f
        jr z,plot
        cpl
        jr plot
stripe_row:
        rrca
        sbc a,a
        jr plot
grid_edge:
        ld a,$80
        jr plot
grid_line:
        ld a,$ff
plot:
        call emit
        bit 0,e
        jr nz,vic_pixel_done
        ; Take one 8-pixel sample per 16 VDC pixels, preserving fine stripes.
        ld c,a
        ld a,e
        cp 78
        ld a,c
        jr nz,vic_store
        ld a,$ff
vic_store:
        ld (hl),a
        ld bc,8
        add hl,bc
vic_pixel_done:
        inc e
        ld a,e
        cp 80
        jr nz,bitmap_byte
        pop hl
        inc hl
        inc d
        ld a,d
        and 7
        jr nz,vic_next_scan
        ld bc,312
        add hl,bc
        push hl
        ld a,d
        cp 8
        jr nz,reveal_rows
        ld hl,0
        call display_start
        ld a,(text_mode)
        or $80
        call mode25
reveal_rows:
        ld a,6
        call select_reg
        ld a,d
        rrca
        rrca
        rrca
        call emit            ; reveal only completed character rows
        ld a,31
        call select_reg      ; R18/R19 still point at the next bitmap byte
bitmap_progress:
        pop hl
vic_next_scan:
        ld a,d
        cp 200
        jp nz,bitmap_row
        call bitmap_prompt
        ld a,$f0             ; both start white on black (VIC white is 1)
        ld (vdc_colors),a
        ld a,$10
        call paint_vic
        ld a,24
        call select_reg
        call fetch
        ld (saved24),a
        xor a
        ld (bitmap_keys_held),a
        ld (block_fill_value),a
        ld bc,$dd00
        in a,(c)
        and $fc
        or 2                 ; VIC bank $4000-$7fff
        out (c),a
        ld bc,$d018
        ld a,$08             ; matrix $4000, bitmap $6000 (outside charset window)
        out (c),a
        ld c,$11
        ld a,$3b
        out (c),a
bitmap_visible:
        ld a,1
        call countdown_start
        call sample_space
        ld (space_state),a
bitmap_poll:
        call poll_delay
        call bitmap_controls
        call space_edge
        jr nz,bitmap_accepted
        call countdown_step
        jr nz,bitmap_poll
bitmap_accepted:
        ld a,24
        call select_reg
        ld a,(saved24)
        call emit
        ld a,$f0
        call colors26
        ld a,i
        or 5
        ld i,a               ; keep VIC text; idle scanner must see a release before restarting
        ; The final 72 scanlines ($2800-$3e7f) survive copy_assets. Keep
        ; this part on VDC and the full VIC image until text and font are ready.
        ld a,6
        call select_reg
        ld a,9
        call emit
        ld hl,$2800
        call display_start
        ld a,1
        ld (passmode),a
        call copy_assets
        ld hl,0
        call display_start
        ld a,(text_mode)
        call mode25
        ld a,6
        call select_reg
        ld a,25
        call emit
        ld bc,$dd00
        in a,(c)
        or 3
        out (c),a
        ld bc,$d018
        ld a,$8a
        out (c),a
        ld c,$11
        ld a,$1b
        out (c),a
        ld hl,vic_screen_copy
        ld de,$2000
        ld bc,1000
        ldir
        ret

clear_vic_panel:
        ld hl,$2000
        ld de,$2001
        ld bc,999
        ld (hl),32
        ldir
        ret

paint_vic:
        ld (vic_colors),a
        ld d,a
        ld hl,$4000          ; hi-res cell colors: high nibble ink, low paper
        ld bc,1000
paint_cell:
        ld (hl),d
        inc hl
        dec bc
        ld a,b
        or c
        jr nz,paint_cell
        ret

bitmap_controls:
        ld hl,matrix
        ld d,$fe
        ld bc,$dc00
bitmap_scan_row:
        out (c),d
        inc c
        in a,(c)
        cpl
        ld (hl),a
        inc hl
        dec c
        rlc d
        jr c,bitmap_scan_row ; PA7 was selected last, ready for sample_space

bitmap_matrix_ready:
        ld a,(matrix+4)
        and $26              ; I, J and K share CIA1 row 4
        ld b,a
        ld a,(bitmap_keys_held)
        xor b
        and b
        ld e,a               ; newly pressed keys
        ld a,b
        ld (bitmap_keys_held),a
        bit 1,e
        jr z,check_block_keys
        ld a,24
        call select_reg
        call fetch
        xor $40              ; R24 bit 6 inverts the VDC video signal
        call emit
check_block_keys:
        ld a,e
        and $24
        call nz,bitmap_block
bitmap_shift:
        ld a,(matrix+1)
        and $80              ; left Shift
        ld b,a
        ld a,(matrix+6)
        and $10              ; right Shift
        or b
        ld e,0
        jr z,lookup_color
        ld e,8
lookup_color:
        ld ix,color_keys
        ld d,0
        ld h,matrix/256
find_color:
        ld l,(ix+0)
        ld a,(ix+1)
        and (hl)
        jr nz,apply_color
        inc ix
        inc ix
        inc d
        bit 4,d
        jr z,find_color
        ret
apply_color:
        ld a,d
        and 7
        or e
        ld b,$f0
        bit 3,d
        jr z,set_color
        rlca
        rlca
        rlca
        rlca
        ld b,$0f
set_color:
        ld e,a
        ld a,(vdc_colors)
        and b
        or e
        ld d,a
        ld hl,vic_colors
        ld a,(hl)
        and b
        or e
        cp (hl)
        push af
        ld hl,vdc_colors
        ld a,d
        cp (hl)
        jr z,vic_color_only
        ld (hl),a
        call colors26
vic_color_only:
        pop af
        ret z
        jp paint_vic

; J fills a 128x64 patch in the left stripe field. K copies the matching
; scanlines from the checkerboard on the right. Both use hardware R30.
bitmap_block:
        ld a,24
        call select_reg
        call fetch
        push af              ; preserve inverse, scroll and the previous mode
        set 7,a
        bit 5,e              ; K requests copy
        jr nz,block_mode
        res 7,a
        ld hl,block_fill_value
        push af
        ld a,(hl)
        cpl
        ld (hl),a
        pop af
block_mode:
        call emit
        ld hl,64*80+4        ; destination x=32, y=64 (80 bytes/scanline)
        ld d,64
block_row:
        call address
        bit 5,e
        jr nz,block_copy
        ld a,(block_fill_value)
        call emit            ; R31 writes the first byte and advances R18/R19
        ld a,15              ; fill the remaining 15 bytes with that value
        jr block_start
block_copy:
        push hl
        ld bc,48             ; source x=416 on this scanline
        add hl,bc
        ld a,32
        call select_reg
        ld a,h
        call emit
        ld a,33
        call select_reg
        ld a,l
        call emit
        pop hl
        ld a,16
block_start:
        push af
        ld a,30
        call select_reg
        pop af
        call emit
        call ready           ; block engine owns VRAM until READY returns
        ld bc,80
        add hl,bc
        dec d
        jr nz,block_row
        ld a,24
        call select_reg
        pop af
        jp emit

; CIA1 row and column mask, in numeric index order: 1..8, then A..H.
color_keys:
        db 7,1, 7,8, 1,1, 1,8, 2,1, 2,8, 3,1, 3,8
        db 1,4, 3,16, 2,16, 2,4, 1,64, 2,32, 3,4, 3,32

display_start:
        ld a,12
        call select_reg
        ld a,h
        call emit
        ld a,13
        call select_reg
        ld a,l
        jp emit

color_name:
        and 15
        ld l,a
        ld h,0
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl
        ld bc,color_names
        add hl,bc
        ret
; CIA1 PB4 reads low when Space is pressed. Return NZ on a new press only.
sample_space:
        ld bc,$dc01
        in a,(c)
        cpl
        and $10
        ret
space_edge:
        call sample_space
        ld b,a
        ld a,(space_state)
        xor b
        and b
        ld a,b
        ld (space_state),a
        ret

wait_for_space:
        xor a
        call countdown_start
        call sample_space
        ld (space_state),a   ; ignore a key already held when the panel opens
wait_panel:
        call poll_delay
        call space_edge
        ret nz
        call countdown_step
        jr nz,wait_panel
        ret

 ; Software timing keeps panels usable with a missing or faulty CIA.
countdown_start:
        ld (timeout_bitmap),a
        ld a,20
        ld (timeout_left),a
        ld hl,countdown_message
        ld de,timeout_text
        ld bc,22
        ldir
        call countdown_reload
        jp countdown_show
countdown_reload:
        ld a,(timeout_bitmap)
        or a
        ld hl,137
        jr z,countdown_reload_store
        ld hl,115
countdown_reload_store:
        ld (timeout_polls),hl
        ret
countdown_step:
        ld hl,512
countdown_delay:
        dec hl
        ld a,h
        or l
        jr nz,countdown_delay
        ld hl,(timeout_polls)
        dec hl
        ld (timeout_polls),hl
        ld a,h
        or l
        ret nz
        call countdown_reload
        ld hl,timeout_left
        dec (hl)
        call countdown_show
        ld a,(timeout_left)
        or a
        ret nz
countdown_expired:
        ret
countdown_show:
        ld a,(timeout_left)
        ld b,'0'
countdown_tens:
        cp 10
        jr c,countdown_units
        sub 10
        inc b
        jr countdown_tens
countdown_units:
        add a,'0'
        ld (timeout_text+18),a
        ld a,b
        ld (timeout_text+17),a
        ld a,(timeout_bitmap)
        or a
        jr nz,countdown_draw
        ld a,16
        ld (rowno),a
        ld hl,timeout_text
        jp line
countdown_draw:
        ld ix,timeout_text
        ld iy,$6000+21*320+8*8
        ld de,168*80+28
        ld a,(timeout_left)
        cp 20
        jp z,prompt_char
        ld ix,timeout_text+17
        ld iy,$6000+21*320+25*8
        ld de,168*80+45
        jp prompt_char
countdown_message: db "AUTO CONTINUE IN 20 S",0

global_timeout:
        ; CIA1 timer A counts Phi2 independently of the Z80/Z280 clock.
        ; Its interrupt mask is already clear after the CIA diagnostic.
        ld bc,$dc0e
        xor a
        out (c),a
        ld c,4
        dec a
        out (c),a
        inc c
        out (c),a            ; reload $ffff every 65536 clocks
        ld c,$0d
        in a,(c)             ; discard any previous underflow
        inc c
        ld a,$11
        out (c),a            ; force load and start in continuous mode
        ld d,75
global_underflow:
        ld hl,1024           ; keep advancing if a faulty timer stalls
global_poll:
        call space_edge
        jr z,global_timer_poll
global_skipped:
        jr global_stop
global_timer_poll:
        call poll_delay
        ld bc,$dc0d
        in a,(c)
        bit 0,a
        jr nz,global_tick
        dec hl
        ld a,h
        or l
        jr nz,global_poll
        jr global_expired
global_tick:
        dec d
        jr nz,global_underflow
global_expired:
global_stop:
        ld bc,$dc0e
        xor a
        out (c),a
        ret

poll_delay:
        ld b,0
poll_tick:
        djnz poll_tick
        ret

; Burn the instruction into both bitmaps using the saved 16-byte VDC glyphs.
bitmap_prompt:
        ld ix,results_hint
        ld iy,$6000+22*320+8*8
        ld de,176*80+28
        call prompt_char
        ld ix,bitmap_shortcuts
        ld iy,$6000+23*320
        ld de,184*80+20
prompt_char:
        ld a,(ix+0)
        or a
        ret z
        and $3f
        ld l,a
        ld h,0
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl
        ld bc,$3400
        add hl,bc
        push de
prompt_row:
        push hl
        ex de,hl
        call address
        ld bc,80
        add hl,bc
        ex de,hl
        pop hl
        ld a,(hl)
        call emit
        ld (iy+0),a
        inc iy
        inc hl
        bit 3,l
        jr z,prompt_row
        pop de
        inc de
        inc ix
        jr prompt_char

panel_interval:
        ld hl,0
panel_tick:
        dec hl
        ld a,h
        or l
        jr nz,panel_tick
        dec e
        jr nz,panel_interval
        ret

global_label: db "VDC COLORS ",0
global_hint: db "/16  5 SEC OR SPACE: NEXT",0
controls_title: db "BITMAP TEST CONTROLS",0
draw_hint: db "PRESS SPACE TO DRAW BOTH BITMAPS",0
bitmap_shortcuts: db "1-8/A-H+SHIFT:COL I:INV J:FILL0/1 K:COPY",0
results_hint: db " PRESS SPACE FOR RESULTS ",0
text_label: db "TEXT: ",0
bg_label: db " BG: ",0
; Each nibble is tested once as foreground and once as background.
color_pairs: db $f0,$0f,$e2,$1e,$2d,$3c,$4b,$5a,$69,$78,$87,$96,$a5,$b4,$c3,$d1,0
; Fixed 16-byte slots. Padding before NUL erases the previous name on screen.
color_names:
        db "BLACK        ",0,0,0
        db "DARK GRAY    ",0,0,0
        db "BLUE         ",0,0,0
        db "LIGHT BLUE   ",0,0,0
        db "GREEN        ",0,0,0
        db "LIGHT GREEN  ",0,0,0
        db "CYAN         ",0,0,0
        db "LIGHT CYAN   ",0,0,0
        db "RED          ",0,0,0
        db "LIGHT RED    ",0,0,0
        db "MAGENTA      ",0,0,0
        db "LIGHT MAGENTA",0,0,0
        db "BROWN        ",0,0,0
        db "YELLOW       ",0,0,0
        db "LIGHT GRAY   ",0,0,0
        db "WHITE        ",0,0,0
attr_expect: db "EXPECT 16 LABELED COLOR SWATCHES ON VDC ",0
attr_next: db "PRESS SPACE FOR BITMAP TEST INSTRUCTIONS",0
bitmap_label: db "DRAWING BOTH BITMAPS - PLEASE WAIT      ",0
bitmap_hint: db "EXPECT GRID, STRIPES AND CHECKERBOARD   ",0
bitmap_legend:
        db "BITMAP: 1-8 BACKGROUND, A-H FOREGROUND",0
        db "INDEX 0-7 OR HOLD EITHER SHIFT FOR 8-15",0
        db "I: INVERT VDC DISPLAY",0
        db "J: FILL LEFT VDC PATCH WITH INK/PAPER",0
        db "K: COPY RIGHT VDC CHECKERBOARD TO LEFT",0
        db "ON BITMAP: SPACE RETURNS TO RESULTS",0,0
