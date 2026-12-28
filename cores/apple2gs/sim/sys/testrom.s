; The system bench's own ROM (no Apple code): a ROM 03 sized image whose bank FF holds this. It runs in place of the firmware and leaves its results in bank 00:
;   0300 stage reached    0301.. one byte per test: 1 = pass, 80+ = fail    0310.. measured values
; Built by run.sh with cc65 (ca65 / ld65).
        .p816
        .smart off
RES     = $0300
VAL     = $0310
.macro  stage n
        lda #n
        sta f:$000000 + RES
.endmacro
.macro  result n                ; A = 0: pass
        beq :+
        ora #$80
        bra :++
:       lda #1
:       sta f:$000000 + RES + n
.endmacro
        .segment "CODE"
reset:  sei
        cld
        clc
        xce                     ; native
        rep #$30
        .a16
        .i16
        ldx #$01FF
        txs
        lda #0
        tcd
        sep #$20
        .a8
        phk
        plb
        lda #0
        sta f:$000300
        ldx #15
:       sta f:$000300,x
        dex
        bpl :-
        lda #$00
        sta f:$E0C035           ; shadow everything
        lda #$80
        sta f:$E0C036           ; fast
        sta f:$E0C00F           ; alternate characters
        sta f:$E0C051           ; text
        sta f:$E0C054
        sta f:$E0C00C           ; 40 columns
        lda #$F0
        sta f:$E0C022
        lda #$06
        sta f:$E0C034           ; border blue
        jsr cls
        stage 1

; ---- 1: memory: eleven places that must all be different cells
        ldx #0
        ldy #0
t1w:    jsr setp
        txa
        asl a
        eor #$5A
        sta [$10]
        inx
        cpx #11
        bne t1w
        ldx #0
        stz $20
t1r:    jsr setp
        txa
        asl a
        eor #$5A
        cmp [$10]
        beq :+
        inc $20
:       inx
        cpx #11
        bne t1r
        lda $20
        result 1
        stage 2

; ---- 2: shadowing: 00:0400 -> E0:0400, 01:2000 -> E1:2000, 00:6000 is not shadowed
        lda #$C1
        sta f:$000400
        lda #$3C
        sta f:$012345
        lda #$77
        sta f:$E06000
        lda #$11
        sta f:$006000
        stz $20
        lda f:$E00400
        cmp #$C1
        beq :+
        inc $20
:       lda f:$E12345
        cmp #$3C
        beq :+
        inc $20
:       lda f:$E06000
        cmp #$77
        beq :+
        inc $20
:       lda $20
        result 2
        stage 3

; ---- 3: speed: a copy loop in bank 02 between two VBLs (count in VAL+0..1)
        ldx #0
:       lda f:loop,x
        sta f:$021000,x
        inx
        cpx #loopend-loop
        bne :-
        jsl $021000
        rep #$20
        .a16
        tya
        sta f:$000000+VAL
        sep #$20
        .a8
        lda #0
        result 3
        stage 4

; ---- 4: block moves: MVN 32 KB from bank FF to bank 03, compare
        phb
        rep #$30
        .a16
        ldx #$8000
        ldy #$1000
        lda #$1FFF
        mvn #$FF,#$03
        ldx #$1FFE
:       lda f:$FF8000,x
        cmp f:$031000,x
        bne :+
        dex
        dex
        bpl :-
        lda #0
:       sep #$20
        .a8
        bmi mvok
        beq mvok
        lda #1
        bra mvd
mvok:   lda #0
mvd:    plb
        ora #0
        result 4
        stage 5

; ---- 5: hard disk: block 2 through the slot 7 firmware (ProDOS entry), then write it to block 9
        sec
        xce                     ; emulation mode, as ProDOS
        .i8
        lda #$80
        sta f:$E0C02D           ; slot 7: the card (hard disk), the others internal
        lda f:$00C7FF
        sta $30
        lda #$C7
        sta $31
        stz $20
        lda f:$00C701
        sta f:$000000+VAL+3
        cmp #$20
        beq :+
        inc $20
        jmp hdend
:       lda #1
        sta $42
        lda #$70
        sta $43
        stz $44
        lda #$20
        sta $45
        lda #2
        sta $46
        stz $47
        jsr calldrv
        sta f:$000000+VAL+2
        bcc :+
        inc $20
:       lda #2                  ; write to block 9
        sta $42
        lda #9
        sta $46
        jsr calldrv
        bcc :+
        inc $20
:       lda #1                  ; and back to $2200
        sta $42
        lda #$22
        sta $45
        jsr calldrv
        ldx #0
:       lda $2000,x
        cmp $2200,x
        bne :+
        lda $2100,x
        cmp $2300,x
        bne :+
        inx
        bne :-
        bra :++
:       inc $20
:       lda $2001
        sta f:$000000+VAL+3
hdend:  lda $20
        result 5
        stage 6

; ---- 6: 5.25": the first address field that goes by on track 0 (volume, track, sector as 4-and-4)
        lda #$0F                ; mode: fast, asynchronous, latched as the 3.5" driver has it (the motor must be off for that; with it on or running down the write goes nowhere)
        jsr iwmode
        lda f:$00C0E9           ; motor on
        lda f:$00C0EA           ; drive 1
        lda f:$00C0EC
        lda f:$00C0EE           ; read
        ldy #0
        ldx #0
        jsr findaddr
        sta f:$000000+VAL+4     ; volume
        stx $20
        lda $51
        sta f:$000000+VAL+5     ; track
        lda $52
        sta f:$000000+VAL+6     ; sector
        lda f:$00C0E8
        lda $20
        result 6
        stage 7

; ---- 7: 3.5": select, motor on, address field
        lda #$40
        sta f:$00C031           ; 3.5" drives
        lda f:$00C0EA
        lda f:$00C0E9
        lda #$08                ; CA1 CA0 SEL CA2 = 2 (motor on): CA1 = 1
        jsr sony
        ldy #0
        ldx #0
wait35: inx
        bne wait35
        iny
        cpy #250
        bne wait35
        lda f:$00C0EC
        lda f:$00C0EE
        jsr find35
        stx $20
        ldy #0                  ; and write: the 64 disk bytes over and over, 1536 of them, with the handshake; the bench looks at the track
        ldx #0
        lda f:$00C0ED
        lda f:$00C0EE
        lda #$96
        sta f:$00C0EF
w35:    lda f:$00C0EC           ; the handshake
        bpl w35
        lda f:nib62,x           ; a byte is due every 46 cycles
        sta f:$00C0ED
        inx
        bne w35
        iny
        cpy #6
        bne w35
        lda f:$00C0EE
        lda f:$00C0EC
        lda $51
        sta f:$000000+VAL+7
        lda $52
        sta f:$000000+VAL+8
        lda f:$00C0E8
        lda f:$00C0E2           ; phases off, or the 5.25" head would follow them
        lda f:$00C0E0
        stz $C031
        lda #0
        jsr iwmode              ; the 5.25" way again
        lda $20
        result 7

; ---- 10: the first stick (the bench holds it right and up): the usual loop of 11 cycles at 1 MHz
        lda #$04                ; $C036 b7 = 0
        sta f:$E0C036
        ldx #0
        jsr pread
        sty $53
        ldy #0
:       iny                     ; let both run out
        bne :-
        ldy #0
:       pha
        pla
        pha
        pla
        iny
        bne :-
        ldx #1
        jsr pread
        sty $54
        lda #$80
        sta f:$E0C036
        lda $53
        sta f:$000300+13
        cmp #250                ; right: 255
        bcc :+
        lda $54
        sta f:$000300+14
        cmp #6                  ; up: 0
        bcs :+
        lda #0
        bra :++
:       lda #1
:       result 10

; ---- 11: starting from a hard disk without a boot block (block 0 begins with 0): on to the ROM's slot scan at $FABA
        stz $00
        lda #$C7
        sta $01
        lda #1
        sta $20
        lda f:$00C082           ; bank 0 D000-FFFF: ROM
        jml $00C700
scanned: lda #0
        result 11
        lda #$80
        sta f:$E0C036
        stage 8

; ---- 9: write a made-up field on the 5.25" disk (32 clock loop, motor detect slows the machine down) and read it back
        lda #$84
        sta f:$E0C036
        ldx #0
bw:     lda #$FF
        cpx #100
        bcc :+
        txa
        and #7
        phx
        tax
        lda f:fldr,x
        plx
:       sta $5000,x
        inx
        bne bw
        lda $C0E9
        lda $C0EA
        ldy #0
:       inx                     ; spin up
        bne :-
        iny
        bne :-
        ldx #0
        lda $C0ED               ; write protect sense, then write
        lda $C0EE
        lda #$FF
        sta $C0EF
        cmp $C0EC
        jmp wl
        .align 256
wl:     lda $5000,x             ; 4
        sta $C0ED               ; 4
        cmp $C0EC               ; 4
        jsr wrts                ; 12
        sta $55                 ; 3
        inx                     ; 2
        bne wl                  ; 3 = 32
        lda $C0EE               ; read again, at full speed (the loop is too long for 1 MHz)
        lda #$80
        sta f:$E0C036
        lda $C0EC
        ldy #0
        sty $53
fc1:    dex
        bne fc2
        iny
        bne fc2
        dec $53
        beq fcno
fc2:    jsr db
fc3:    cmp #$D5
        bne fc1
        jsr db
        cmp #$AA
        bne fc3
        jsr db
        cmp #$B5
        bne fc3
        ldx #3
fc4:    jsr db
        cmp f:fld0,x
        bne fcno
        inx
        cpx #40
        bne fc4
        lda #0
        bra fcok
fcno:   lda #1
fcok:   sta $20
        lda $C0E8
        lda #$80
        sta f:$E0C036
        lda $20
        result 9

; ---- 8: DOC: a 256 byte square wave on oscillator 0
        clc
        xce
        lda #$6F                ; RAM, auto increment, volume 15
        sta f:$E0C03C
        lda #0
        sta f:$E0C03E
        sta f:$E0C03F
        .i16
        rep #$10
        ldx #256
wv:     lda #$C0
        cpx #129
        bcs :+
        lda #$40
:       sta f:$E0C03D
        dex
        bne wv
        lda #$0F                ; DOC registers
        sta f:$E0C03C
        ldx #0
dr:     lda f:doctab,x
        sta f:$E0C03E
        lda f:doctab+1,x
        sta f:$E0C03D
        inx
        inx
        cpx #doctabe-doctab
        bne dr
        lda #0
        result 8
        stage 9

; ---- pictures: 40 columns, 80 columns, hires, Super Hi-Res; each stands for a few frames
        jsr txt
        jsr hold8
        stage 10
        sta f:$E0C001           ; 80STORE
        sta f:$E0C00D           ; 80 columns
        jsr txt80
        jsr hold8
        stage 11
        sta f:$E0C000
        sta f:$E0C00C
        jsr hires
        jsr hold8
        stage 12
        jsr shr
        jsr hold8
        stage 13
        lda #$01
        sta f:$E0C029
        sta f:$E0C051
        jsr cls
; ---- echo the keyboard, count the mouse
        ldx #0
key:    lda f:$E0C000
        bpl key
        sta f:$E0C010
        sta f:$000400,x
        and #$7F
        sta f:$000380,x
        inx
        cpx #40
        bne key
        ldx #0
        bra key

; ------------------------------------------------------------------ subroutines
        .i8
calldrv:
        jmp ($30)
        .i16
tab:    .byte $00,$20,$00, $00,$20,$01, $00,$20,$02, $00,$20,$40, $FF,$FF,$7F
        .byte $00,$10,$E0, $00,$80,$E0, $FF,$9F,$E1, $00,$A0,$E1, $00,$10,$E1, $00,$60,$E1
setp:   phx
        rep #$20
        .a16
        txa
        sta $16
        asl a
        clc
        adc $16
        tax
        lda f:tab,x
        sta $10
        sep #$20
        .a8
        lda f:tab+2,x
        sta $12
        plx
        rts
; copied to 02:1000. Y = loops of a VBL to VBL time
loop:   ldy #0
:       lda f:$E0C019
        bpl :-
:       lda f:$E0C019
        bmi :-
l1:     ldx #60
:       lda $6000,x
        sta $6100,x
        dex
        bpl :-
        iny
        lda f:$E0C019
        bpl l1
        rtl
loopend:
cls:    ldx #$3FF
        lda #$A0
:       sta f:$000400,x
        sta f:$010400,x
        dex
        bpl :-
        rts
txt:    ldx #0
:       lda f:msg,x
        beq :+
        ora #$80
        sta f:$000428,x
        inx
        bra :-
:       ldx #0
:       txa
        sta f:$000500,x
        sta f:$000580,x
        inx
        cpx #40
        bne :-
        rts
txt80:  jsr cls
        ldx #0
t80:    lda f:msg80,x
        beq t80e
        ora #$80
        pha
        txa
        lsr a
        pla
        phx
        php
        pha
        rep #$20
        .a16
        txa
        lsr a
        tax
        sep #$20
        .a8
        pla
        plp
        bcs odd
        sta f:$010628,x
        bra t80n
odd:    sta f:$000628,x
t80n:   plx
        inx
        bra t80
t80e:   rts
hires:  ldx #$1FFF
:       txa
        sta f:$002000,x
        dex
        bpl :-
        sta f:$E0C050
        sta f:$E0C052
        sta f:$E0C057
        rts
shr:    lda #$C1
        sta f:$E0C029
        ldx #199
        lda #0
:       txa
        and #$80                ; lower part 640
        sta f:$E19D00,x
        dex
        bpl :-
        ldx #31                 ; palette 0
:       lda f:pal,x
        sta f:$E19E00,x
        dex
        bpl :-
        rep #$20
        .a16
        ldx #$7CFE
:       txa
        and #$00FF
        sta $10
        txa
        xba
        and #$00F0
        eor $10
        sta f:$E12000,x
        dex
        dex
        bpl :-
        sep #$20
        .a8
        rts
hold8:  ldy #4
:       lda f:$E0C019
        bpl :-
:       lda f:$E0C019
        bmi :-
        dey
        bne :--
        rts
        .i8
; next disk byte
db:     lda f:$00C0EC
        bpl db
        rts
; address field D5 AA 96 of a 16 sector 5.25" disk. X = 0 found
findaddr:
        ldy #0
        sty $53
        ldx #0
fa1:    dex
        bne :+
        dec $53
        beq fano
:       jsr db
fa2:    cmp #$D5
        bne fa1
        jsr db
        cmp #$AA
        bne fa2
        jsr db
        cmp #$96
        bne fa2
        ldy #0
:       jsr db
        rol a
        ora #1
        sta $54
        jsr db
        and $54
        sta $50,y
        iny
        cpy #4
        bne :-
        lda $50
        eor $51
        eor $52
        eor $53
        tax
        lda $50
        rts
fano:   ldx #$7F
        lda #0
        rts
; the same for 3.5": D5 AA 96, then track, sector as 6-and-2 nibbles
find35: ldy #0
        sty $53
        ldx #0
fb1:    dex
        bne :+
        dec $53
        beq fano
:       jsr db
fb2:    cmp #$D5
        bne fb1
        jsr db
        cmp #$AA
        bne fb2
        jsr db
        cmp #$96
        bne fb2
        jsr db
        sta $51
        jsr db
        sta $52
        ldx #0
        rts
; Sony command: A = CA1 CA0 SEL CA2; phases 0-3 = CA0 CA1 CA2 LSTRB
sony:   sta $55
        lda f:$00C0E0           ; CA0 = 0
        lda $55
        and #4
        beq :+
        lda f:$00C0E1
:       lda f:$00C0E2
        lda $55
        and #8
        beq :+
        lda f:$00C0E3
:       lda f:$00C0E4
        lda $55
        and #1
        beq :+
        lda f:$00C0E5
:       lda f:$00C0E7           ; LSTRB
        lda f:$00C0E6
        rts
doctab: .byte $E1,$02, $00,$00, $20,$02, $40,$FF, $80,$00, $C0,$00, $A0,$00
doctabe:
nib62:  .repeat 4
        .byte $96,$97,$9A,$9B,$9D,$9E,$9F,$A6,$A7,$AB,$AC,$AD,$AE,$AF,$B2,$B3,$B4,$B5,$B6,$B7,$B9,$BA,$BB,$BC,$BD,$BE,$BF,$CB,$CD,$CE,$CF,$D3,$D6,$D7,$D9,$DA,$DB,$DC,$DD,$DE,$DF,$E5,$E6,$E7,$E9,$EA,$EB,$EC,$ED,$EE,$EF,$F2,$F3,$F4,$F5,$F6,$F7,$F9,$FA,$FB,$FC,$FD,$FE,$FF
        .endrepeat
wrts:   rts
iwmode: pha
        ldx #0
        ldy #0
:       inx                     ; the motor's delay in latch mode is half a millisecond
        bne :-
        iny
        cpy #4
        bne :-
        lda f:$00C0E8
        lda f:$00C0ED
        lda f:$00C0EF
        pla
        sta f:$00C0EF
        lda f:$00C0EE
        lda f:$00C0EC
        rts
pread:  lda $C070
        ldy #0
        nop
        nop
pr1:    lda $C064,x
        bpl pr2
        iny
        bne pr1
        dey
pr2:    rts
fldr:   .byte $DE,$F3,$9D,$EB, $D5,$AA,$B5,$96
fld0:   .repeat 6
        .byte $D5,$AA,$B5,$96,$DE,$F3,$9D,$EB
        .endrepeat
pal:    .word $000,$00F,$0F0,$F00,$FF0,$F0F,$0FF,$FFF,$888,$48C,$8C4,$C84,$C48,$84C,$4C8,$CCC
msg:    .byte "APPLE IIGS CORE ON TRX64U  test rom",0
msg80:  .byte "Eighty columns: The quick brown fox jumps over the lazy dog, 0123456789 (IIgs)",0
        .segment "SCAN"          ; $FABA
        jml $FF0000+scanned
        .segment "DATA8"
        .repeat 128, i
        .byte i, 255-i
        .endrepeat
irq:    rti
        .segment "VECT"
        .word irq,irq,irq,irq,irq,irq,irq,irq
        .word irq,irq,irq,irq,irq,irq,reset,irq
