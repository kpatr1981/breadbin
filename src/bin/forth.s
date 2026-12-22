; forth.s
; Breadbin Forth – dictionary + colon definitions

.include "../../include/breadbin.inc"

.import print
.import argn
.import parse_dec
.import newline
.import open_or_die
.import perr

; ------------------------------------------------------------
; Zero-page
; ------------------------------------------------------------

DSP     = $27
RSP     = $29
IP      = $23
TMP0    = $2B
TMP1    = $2C
TMP2    = $2D
TMP3    = $2E
TMP4    = $2F
here    = $25                   ; dictionary pointer lives in zero page (uses $25/$26)

; Header flags live in the high bits of the name-length byte
F_IMM      = $80                ; immediate
F_HIDDEN   = $40                ; smudged: invisible to find until ';'
F_COMPONLY = $20                ; compile-only (error if used in interpret state)
F_LENMASK  = $1F                ; name length bits
F_CMPMASK  = $5F                ; mask for length compare (keeps HIDDEN so hidden never matches)

; CFA field values with high byte $FF select a special word kind
K_COLON = $FF
K_VAR   = $FE
K_CONST = $FD

STACK_CHECK = 1                 ; 1 = check data stack bounds before every primitive

; ------------------------------------------------------------
; Constants
; ------------------------------------------------------------

DSTACK_SIZE = 256
RSTACK_SIZE = 256
DICT_SIZE   = 8192

;FIX;
;TIB_SIZE    = 128
;FBUF_SIZE   = 128
TIB_SIZE    = 255
FBUF_SIZE   = 255

; ------------------------------------------------------------
; Helper Macro for Dictionary Registration
; ------------------------------------------------------------

.macro REG_WORD str_label, len, cfa_label
        lda #<str_label
        ldx #>str_label
        ldy #len
        jsr create_header
        lda #<cfa_label
        ldx #>cfa_label
        jsr comma_cfa
.endmacro

; REGW "name", label : register a word, name length computed by the assembler
.macro REGW name, cfa_label
        .local str
        .pushseg
        .segment "RODATA"
str:    .byte name
        .popseg
        lda #<str
        ldx #>str
        ldy #.strlen(name)
        jsr create_header
        lda #<cfa_label
        ldx #>cfa_label
        jsr comma_cfa
.endmacro

.macro REGW_IMM name, cfa_label
        REGW name, cfa_label
        lda #F_IMM
        jsr hdr_setflags
.endmacro

.macro REGW_CIMM name, cfa_label
        REGW name, cfa_label
        lda #(F_IMM|F_COMPONLY)
        jsr hdr_setflags
.endmacro

; ------------------------------------------------------------
; BSS
; ------------------------------------------------------------

.segment "BSS"

in_fd:          .res 1
is_tty:         .res 1
tib_len:        .res 1
tibptr:         .res 1
fbuf_len:       .res 1
fbuf_ptr:       .res 1
in_comment:     .res 1
line_trunc:     .res 1
colon_dsp:      .res 2
latest:         .res 2
saved_latest:   .res 2
saved_here:     .res 2
state:          .res 1
foundflags:     .res 1          ; IMM/COMPONLY flags of the word find just matched
exec_sp:        .res 1          ; hardware SP saved at interpret entry (for throw)
cur_body:       .res 2          ; body address of the definition being compiled
rem_hi:         .res 1          ; scratch: remainder high byte
sd_flags:       .res 1          ; scratch: signs for signed division
mv_cnt:         .res 2          ; scratch: byte count for fill/move
s_ptr:          .res 2          ; scratch: .s cell pointer
w_ptr:          .res 2          ; scratch: words entry pointer
w_len:          .res 1
w_idx:          .res 1
kbuf:           .res 255        ; console line buffer for key / accept
kbuf_len:       .res 1
kbuf_pos:       .res 1
acc_ptr:        .res 2          ; accept: destination pointer
acc_max:        .res 2          ;         capacity
acc_cnt:        .res 2          ;         characters stored
ty_ptr:         .res 2          ; type: source pointer
ty_cnt:         .res 2          ;       remaining count
padbuf:         .res 128        ; the scratch area returned by pad
numbuf:         .res 9          ; number? works on a NUL-terminated copy
con_flag:       .res 1          ; nonzero while the console is in raw mode
acc_ch:         .res 1          ; accept: character being echoed
clock_buf:      .res 4
dictionary:     .res DICT_SIZE
dstack:         .res DSTACK_SIZE
rstack:         .res RSTACK_SIZE
tib:            .res TIB_SIZE
fbuf:           .res FBUF_SIZE
wordbuf:        .res 32

; ------------------------------------------------------------
; CODE
; ------------------------------------------------------------

.segment "CODE"

start:
        jsr forth_init

        lda argc
        cmp #2
        bcc @use_stdin

        lda #1
        jsr argn
        bcs @use_stdin

        sta r0
        stx r0+1
        ldy #O_RDONLY
	jsr open_or_die         ; A/X = path, Y = flags -> A = fd (or prints errno & exits)
        sta in_fd
        lda #0
        sta is_tty              ; a file named on the command line is never a terminal
        jmp @ready

@use_stdin:
        lda #0
        sta in_fd
        ; SYS_ISATTY: carry clear = terminal, carry set = not a terminal.
        ; (On carry set A holds an errno, so A must NOT be used as the flag.)
        jsr SYS_ISATTY          ; A = fd = 0
        lda #0
        bcs @set_tty
        lda #1
@set_tty:
        sta is_tty

@ready:
        jsr quit

@open_fail:
        lda #<msg_open_fail
        ldx #>msg_open_fail
        jsr print
        lda #1
        jmp SYS_EXIT

forth_init:
        lda #<(dstack + DSTACK_SIZE)
        sta DSP
        lda #>(dstack + DSTACK_SIZE)
        sta DSP+1

        lda #<(rstack + RSTACK_SIZE)
        sta RSP
        lda #>(rstack + RSTACK_SIZE)
        sta RSP+1

        lda #0
        sta latest
        sta latest+1
        sta saved_latest
        sta saved_latest+1
        sta state
        sta fbuf_len
        sta fbuf_ptr
        sta in_comment
        sta line_trunc
        sta kbuf_len
        sta kbuf_pos
        sta con_flag
        lda #<dictionary
        sta here
        sta saved_here
        lda #>dictionary
        sta here+1
        sta saved_here+1

        ; Arithmetic
        REGW "+",      plus
        REGW "-",      minus
        REGW "*",      star
        REGW "/mod",   smod_prim        ; signed, floored: ( n1 n2 -- rem quot )
        REGW "/",      slash
        REGW "mod",    mod_prim
        REGW "u/mod",  slashmod         ; unsigned
        REGW "um/mod", umslashmod
        REGW "negate", negate

        ; Logic
        REGW "and",    and_prim
        REGW "or",     or_prim
        REGW "xor",    xor_prim
        REGW "invert", invert

        ; Comparisons
        REGW "=",      eq_prim
        REGW "<>",     neq_prim
        REGW "<",      lt_prim
        REGW ">",      gt_prim
        REGW "0=",     zeq_prim

        ; Stack manipulation
        REGW ".",      dot
        REGW "dup",    dup
        REGW "drop",   drop
        REGW "swap",   swap
        REGW "over",   over
        REGW "rot",    rot
        REGW "nip",    nip
        REGW "tuck",   tuck
        REGW "2dup",   twodup

        ; Return stack
        REGW ">r",     to_r
        REGW "r>",     r_from
        REGW "r@",     i_prim

        ; Memory
        REGW "@",      fetch
        REGW "!",      store
        REGW "c@",     peek
        REGW "c!",     poke
        REGW "peek",   peek
        REGW "poke",   poke
        REGW "+!",     plusstore
        REGW "2@",     twofetch
        REGW "2!",     twostore
        REGW "fill",   fill_prim
        REGW "cmove",  cmove_prim
        REGW "move",   move_prim
        REGW "cells",  cells_prim
        REGW "cell+",  cellplus

        ; Dictionary space
        REGW "here",   here_prim
        REGW ",",      comma_prim
        REGW "c,",     ccomma_prim
        REGW "allot",  allot_prim

        ; Compiling, comments, defining words
        REGW     ":",         colon
        REGW_IMM ";",         semicolon
        REGW_IMM "\",        backslash_comment
        REGW_IMM "(",         paren_comment
        REG_WORD str_dotq, 2, dotquote
        lda #F_IMM
        jsr hdr_setflags
        REGW     "immediate", immediate_prim
        REGW     "variable",  variable_prim
        REGW     "constant",  constant_prim
        REGW_CIMM "recurse",  recurse_comp

        ; Control flow
        REGW_CIMM "do",     do_comp
        REGW_CIMM "loop",   loop_comp
        REGW_CIMM "+loop",  plusloop_comp
        REGW      "i",      i_prim
        REGW_CIMM "begin",  begin_comp
        REGW_CIMM "until",  until_comp
        REGW_CIMM "while",  while_comp
        REGW_CIMM "repeat", repeat_comp
        REGW_CIMM "if",     if_comp
        REGW_CIMM "else",   else_comp
        REGW_CIMM "then",   then_comp

        ; I/O & Breadbin OS syscalls
        REGW "emit",  emit
        REGW "space", space
        REGW "cr",    cr
        REGW "clock", clock_prim
        REGW "sleep", sleep_prim

        ; More standard words
        REGW "1+",     oneplus
        REGW "1-",     oneminus
        REGW "2*",     cells_prim
        REGW "2/",     twoslash
        REGW "abs",    abs_prim
        REGW "min",    min_prim
        REGW "max",    max_prim
        REGW "u<",     uless_prim
        REGW "0<",     zlt_prim
        REGW "0>",     zgt_prim
        REGW "?dup",   qdup
        REGW "depth",  depth_prim
        REGW ".s",     dots_prim
        REGW "words",  words_prim
        REGW "exit",   exit
        REGW "j",      j_prim
        REGW "unloop", unloop_prim

        ; Interactive input
        REGW "key",      key_prim
        REGW "accept",   accept_prim
        REGW "type",     type_prim
        REGW "pad",      pad_prim
        REGW "bl",       bl_prim
        REGW "char",     char_prim
        REGW_CIMM "[char]", bchar_comp
        REGW "number?",  numq_prim
        REGW "conmode",  conmode_prim
        REGW "raw",      raw_prim
        REGW "cooked",   cooked_prim
        REGW "key?",     keyq_prim

        rts

; ------------------------------------------------------------
; Outer interpreter
; ------------------------------------------------------------

quit:
;@loop:
;        lda in_fd
;        jsr SYS_ISATTY
;        bcs @no_prompt
;        lda #<prompt
;        ldx #>prompt
;        jsr print
@loop:
        lda is_tty
        beq @no_prompt
        lda con_flag            ; at the prompt the console is always cooked
        beq @cooked
        lda #0
        jsr set_conmode
@cooked:
        lda #<prompt
        ldx #>prompt
        jsr print
@no_prompt:
        jsr refill
        bcs @eof
        jsr interpret
        jmp @loop

@eof:
        lda state               ; input ended inside a definition?
        beq @noopen
        lda #<msg_unfinished
        ldx #>msg_unfinished
        jsr print
        jsr abort_compile       ; discard the half-built word
@noopen:
        lda in_fd
        beq @exit
        jsr SYS_CLOSE
@exit:
        lda #0
        jmp SYS_EXIT

; ------------------------------------------------------------
; Interpret one line (with table-driven immediate word dispatch)
; ------------------------------------------------------------

interpret:
        tsx
        stx exec_sp             ; throw unwinds the hardware stack to here
        lda #0
        sta tibptr
        lda in_comment
        beq interp_loop
        jsr paren_comment
interp_loop:
        jsr word
        bcc @have_token
        rts
@have_token:
        lda wordbuf             ; "-<digits>": handle the sign here, so negative
        cmp #'-'                ; literals work even if parse_dec is unsigned-only
        bne @plain
        lda wordbuf+1
        beq @plain              ; a lone "-" is the subtract word
        lda #<(wordbuf+1)
        ldx #>(wordbuf+1)
        jsr parse_dec
        bcs @plain              ; not "-<digits>": fall back to the generic parse
        sta TMP0
        stx TMP1
        sec                     ; negate
        lda #0
        sbc TMP0
        sta TMP0
        lda #0
        sbc TMP1
        sta TMP1
        jmp @got_number
@plain:
        lda #<wordbuf
        ldx #>wordbuf
        jsr parse_dec
        bcs @not_number
        sta TMP0
        stx TMP1
@got_number:
        lda state
        bne @compile_lit
        jsr push_cell
        jmp interp_resume      ; bounds-check numbers typed at the prompt too
@compile_lit:
        lda TMP1
        pha
        lda TMP0
        pha
        lda #<lit
        ldx #>lit
        jsr comma_cfa
        pla
        sta TMP0
        pla
        tax
        lda TMP0
        jsr comma_cfa
        jmp interp_loop

@not_number:
        ldy #0
@len:   lda wordbuf,y
        beq @gotlen
        iny
        bne @len
@gotlen:
        lda #<wordbuf
        ldx #>wordbuf

        jsr find
        bcc @found
        jmp @unknown
@found:
        sta TMP0
        stx TMP1
        lda foundflags
        and #F_IMM
        bne @execute            ; immediate words run in either state
        lda state
        beq @execute

        ; ---- compiling an ordinary word ----
        lda TMP1
        cmp #$FF
        bne @comp_prim
        lda TMP0
        cmp #K_COLON
        beq @comp_colon
        cmp #K_VAR
        beq @comp_var
        cmp #K_CONST
        beq @comp_const
@comp_prim:
        lda TMP0
        ldx TMP1
        jsr comma_cfa
        jmp interp_loop
@comp_colon:
        jsr body_addr
        jsr comma_cfa
        jmp interp_loop
@comp_var:
        lda #<lit
        ldx #>lit
        jsr comma_cfa
        jsr body_addr
        jsr comma_cfa
        jmp interp_loop
@comp_const:
        lda #<lit
        ldx #>lit
        jsr comma_cfa
        ldy #2
        lda (TMP3),y
        pha
        iny
        lda (TMP3),y
        tax
        pla
        jsr comma_cfa
        jmp interp_loop

        ; ---- executing ----
@execute:
        lda foundflags
        and #F_COMPONLY
        beq @exec_ok
        lda state
        bne @exec_ok
        lda #<msg_compile_only
        ldx #>msg_compile_only
        jmp throw
@exec_ok:
        lda TMP1
        cmp #$FF
        bne @prim
        lda TMP0
        cmp #K_COLON
        beq @colon_exec
        cmp #K_VAR
        beq @var_exec
        cmp #K_CONST
        beq @const_exec
        jmp @prim
@var_exec:
        jsr body_addr
        sta TMP0
        stx TMP1
        jsr push_cell
        jmp interp_resume
@const_exec:
        ldy #2
        lda (TMP3),y
        sta TMP0
        iny
        lda (TMP3),y
        sta TMP1
        jsr push_cell
        jmp interp_resume
@colon_exec:
        lda #0
        tax
        jsr rpush               ; sentinel: outermost exit returns here
        clc
        lda TMP3
        adc #2
        sta IP
        lda TMP4
        adc #0
        sta IP+1
        jsr next
        jmp interp_resume
@prim:
        lda TMP0
        sta call_cfa+1
        lda TMP1
        sta call_cfa+2
        jsr call_cfa
        jmp interp_resume

@unknown:
        lda #<msg_unknown
        ldx #>msg_unknown
        jsr print
        lda #<wordbuf
        ldx #>wordbuf
        jsr print
        jsr newline
        jsr abort_line
        jmp interp_loop

; Post-token checks. throw resumes here after unwinding the hardware stack.
interp_resume:
        jsr dstack_check
        lda state               ; dictionary headroom only matters while compiling
        beq @tok_done
        lda here+1
        cmp #>(dictionary+DICT_SIZE-512)
        bcc @tok_done
        lda #<msg_dictfull
        ldx #>msg_dictfull
        jmp throw
@tok_done:
        jmp interp_loop

abort_compile:
        lda state
        beq @done
        lda saved_here
        sta here
        lda saved_here+1
        sta here+1
        lda saved_latest
        sta latest
        lda saved_latest+1
        sta latest+1
        lda #0
        sta state
@done:  rts

; abort_line: ANS-style abort. Roll back any definition in progress, empty
; both stacks, leave comment mode and discard the rest of the input line.
; Returns with the tokenizer at end-of-line, so the caller can just continue.
abort_line:
        jsr abort_compile
        lda #<(dstack + DSTACK_SIZE)
        sta DSP
        lda #>(dstack + DSTACK_SIZE)
        sta DSP+1
        lda #<(rstack + RSTACK_SIZE)
        sta RSP
        lda #>(rstack + RSTACK_SIZE)
        sta RSP+1
        lda #0
        sta in_comment
        lda tib_len
        sta tibptr
        rts

; ------------------------------------------------------------
; WORD (Skips spaces, tabs, CR, LF)
; ------------------------------------------------------------

word:
        ldy tibptr
@skip:
        lda tib,y
        beq @empty
        cmp #' '
        beq @next
        cmp #9                  ; TAB
        beq @next
        cmp #10                 ; LF
        beq @next
        cmp #13                 ; CR
        beq @next
        jmp @start
@next:
        iny
        jmp @skip
@start:
        ldx #0
@copy:
        lda tib,y
        beq @end
        cmp #' '
        beq @end
        cmp #9
        beq @end
        cmp #10
        beq @end
        cmp #13
        beq @end
        sta wordbuf,x
        inx
        iny
        cpx #31
        bne @copy
@drop_rest:                     ; token longer than 31: discard the excess
        lda tib,y
        beq @end
        cmp #' '
        beq @end
        cmp #9
        beq @end
        cmp #10
        beq @end
        cmp #13
        beq @end
        iny
        jmp @drop_rest
@end:
        lda #0
        sta wordbuf,x
        sty tibptr
        clc
        rts
@empty:
        sec
        rts

; ------------------------------------------------------------
; Push cell
; ------------------------------------------------------------

push_cell:
        sec
        lda DSP
        sbc #2
        sta DSP
        bcs @store
        dec DSP+1
@store:
        ldy #0
        lda TMP0
        sta (DSP),y
        iny
        lda TMP1
        sta (DSP),y
        rts

; ------------------------------------------------------------
; REFILL (Line-buffered for files with safe long-line splitting)
; ------------------------------------------------------------

;refill:
;        lda in_fd
;        jsr SYS_ISATTY
;        bcc @tty_read           ; Carry Clear = interactive TTY
;
;        ; --- Buffered File Line Reader ---
;        ldx #0                  ; X = write index into tib

refill:
        lda is_tty
        beq @file_read
        jmp @tty_read

@file_read:
        ; --- Buffered File Line Reader ---
        ldx #0
        stx line_trunc


@next_char:
        ldy fbuf_ptr
        cpy fbuf_len
        bcc @have_byte

        ; Refill fbuf from file
        lda #<fbuf
        sta r0
        lda #>fbuf
        sta r0+1
        lda #FBUF_SIZE
        sta r1
        lda #0
        sta r1+1

        stx tib_len             ; SYS_READ may clobber X (tib write index)
        lda in_fd
        jsr SYS_READ
        bcc @fbuf_ok
        ldx tib_len             ; error/EOF: still deliver a partial last line
        jmp @check_partial
;@fbuf_ok:
;        lda r1
;        beq @check_partial
;        sta fbuf_len
;        ldy #0
;        sty fbuf_ptr
@fbuf_ok:
        ldx tib_len
        lda r1
        ora r1+1
        beq @check_partial
        lda r1
        sta fbuf_len
        ldy #0
        sty fbuf_ptr


@have_byte:
        lda fbuf,y
        inc fbuf_ptr
        cmp #10                 ; LF
        beq @line_done
        cmp #13                 ; CR
        beq @line_done

        ; If line >= 96/224 chars, split cleanly at whitespace so no word is cut
        ;cpx #96
        cpx #224
        bcc @store_char
        cmp #' '
        beq @split
        cmp #9                  ; TAB
        beq @split
        cpx #TIB_SIZE-1
        bcc @store_char
        dec fbuf_ptr            ; buffer full mid-token: push the char back
@split:
        lda #1
        sta line_trunc          ; rest of the source line is still unread
        jmp @line_done

@store_char:
        sta tib,x
        inx
        jmp @next_char

@check_partial:
        cpx #0
        beq @eof

@line_done:
        stx tib_len
        jmp @strip_setup

        ; --- Interactive TTY Reader ---
@tty_read:
        lda #<tib
        sta r0
        lda #>tib
        sta r0+1
        lda #TIB_SIZE-1
        sta r1
        lda #0
        sta r1+1

        lda in_fd
        jsr SYS_READ
        bcs @eof

        lda r1
        beq @eof
        sta tib_len

@strip_setup:
        ldy tib_len
        beq @go_term
@strip:
        beq @blank
        dey
        lda tib,y
        cmp #10
        beq @strip
        cmp #13
        beq @strip
        cmp #' '
        beq @strip
        cmp #9
        beq @strip
        iny
        tya
        sta tib_len
        jmp @go_term
@blank:
        sty tib_len
@go_term:
        ldy tib_len
        lda #0
        sta tib,y
        clc
        rts

@eof:
        sec
        rts

; ------------------------------------------------------------
; Inner interpreter
; ------------------------------------------------------------

rpush:                          ; A = lo, X = hi. Throws if the return stack is full
        pha
        lda RSP+1
        cmp #>(rstack+2)
        bcc @over
        bne @room
        lda RSP
        cmp #<(rstack+2)
        bcc @over
@room:
        sec
        lda RSP
        sbc #2
        sta RSP
        bcs @ok
        dec RSP+1
@ok:
        ldy #0
        pla
        sta (RSP),y
        iny
        txa
        sta (RSP),y
        rts
@over:
        lda #<msg_rstack
        ldx #>msg_rstack
        jmp throw

rpop_tmp:                       ; pop return stack into TMP0/TMP1, throws on underflow
        lda RSP+1
        cmp #>(rstack+RSTACK_SIZE)
        bcc @have
        bne @under
        lda RSP
        cmp #<(rstack+RSTACK_SIZE)
        bcs @under
@have:
        ldy #0
        lda (RSP),y
        sta TMP0
        iny
        lda (RSP),y
        sta TMP1
        clc
        lda RSP
        adc #2
        sta RSP
        bcc @ret
        inc RSP+1
@ret:   rts
@under:
        lda #<msg_rsunder
        ldx #>msg_rsunder
        jmp throw

rpop:                           ; pop into IP; Z set if it was the 0 sentinel
        jsr rpop_tmp
        lda TMP0
        sta IP
        lda TMP1
        sta IP+1
        ora TMP0
        rts

next:
        ldy #0
        lda (IP),y
        sta TMP0
        iny
        lda (IP),y
        sta TMP1

        ora TMP0
        beq @null_cfa           ; guard against $0000 CFA crash

        clc
        lda IP
        adc #2
        sta IP
        bcc @adv
        inc IP+1
@adv:
        lda TMP1
        cmp #>dictionary
        bcc @prim
        bne @ge
        lda TMP0
        cmp #<dictionary
        bcc @prim
@ge:
        lda TMP1
        cmp #>(dictionary+DICT_SIZE)
        bcc @docol
        bne @prim
        lda TMP0
        cmp #<(dictionary+DICT_SIZE)
        bcc @docol

@prim:
.if STACK_CHECK
        jsr dstack_check        ; keeps TMP0/TMP1; throws on over/underflow
.endif
        lda TMP0
        sta call_cfa+1
        lda TMP1
        sta call_cfa+2
        jsr call_cfa
        jmp next

@docol:
        lda IP
        ldx IP+1
        jsr rpush               ; throws "return stack overflow" when full
        lda TMP0
        sta IP
        lda TMP1
        sta IP+1
        jmp next

@null_cfa:
        lda #<msg_nullcfa
        ldx #>msg_nullcfa
        jmp throw

lit:
        ldy #0
        lda (IP),y
        sta TMP0
        iny
        lda (IP),y
        sta TMP1
        jsr push_cell
        clc
        lda IP
        adc #2
        sta IP
        bcc @r
        inc IP+1
@r:     rts

do_dotq:
        ldy #0
        lda (IP),y
        sta TMP2
        clc
        lda IP
        adc #2
        sta IP
        bcc @pr
        inc IP+1
@pr:
        ldx #0
@loop:
        cpx TMP2
        beq @pad
        ldy #0
        lda (IP),y
        sta TMP0
        txa
        pha
        lda TMP0
        jsr SYS_PUTC
        pla
        tax
        inc IP
        bne @n
        inc IP+1
@n:
        inx
        jmp @loop
@pad:
        lda TMP2
        lsr
        bcc @done
        inc IP
        bne @done
        inc IP+1
@done:  rts

exit:
        jsr rpop
        beq @leave
        rts
@leave:
        pla
        pla
        rts

; ------------------------------------------------------------
; Runtime Control Flow Primitives
; ------------------------------------------------------------

branch_runtime:
        ldy #0
        lda (IP),y
        tax
        iny
        lda (IP),y
        stx IP
        sta IP+1
        rts

zbranch_runtime:
        ldy #0
        lda (DSP),y
        iny
        ora (DSP),y
        pha                     ; save zero-test result
        clc
        lda DSP
        adc #2
        sta DSP
        bcc @pop_ok
        inc DSP+1
@pop_ok:
        pla
        beq @take_branch
        ; non-zero (true): skip inline target address
        clc
        lda IP
        adc #2
        sta IP
        bcc @done
        inc IP+1
@done:  rts
@take_branch:
        ldy #0
        lda (IP),y
        tax
        iny
        lda (IP),y
        stx IP
        sta IP+1
        rts

do_runtime:                     ; ( limit index -- ) (R: -- limit index )
        ldy #2
        lda (DSP),y
        pha
        iny
        lda (DSP),y
        tax
        pla
        jsr rpush               ; push limit first

        ldy #0
        lda (DSP),y
        pha
        iny
        lda (DSP),y
        tax
        pla
        jsr rpush               ; push index on top

        clc
        lda DSP
        adc #4
        sta DSP
        bcc @done
        inc DSP+1
@done:  rts

loop_runtime:
        ldy #0
        lda (RSP),y
        clc
        adc #1
        sta (RSP),y
        sta TMP0
        iny
        lda (RSP),y
        adc #0
        sta (RSP),y
        sta TMP1

        ldy #2
        lda (RSP),y
        cmp TMP0
        bne @repeat
        iny
        lda (RSP),y
        cmp TMP1
        bne @repeat

        ; index == limit -> exit loop
        clc
        lda RSP
        adc #4
        sta RSP
        bcc @adv_ip
        inc RSP+1
@adv_ip:
        clc
        lda IP
        adc #2
        sta IP
        bcc @done
        inc IP+1
@done:  rts

@repeat:
        ldy #0
        lda (IP),y
        tax
        iny
        lda (IP),y
        stx IP
        sta IP+1
        rts

plusloop_runtime:               ; ( n -- )
        ldy #0
        lda (DSP),y
        sta TMP2                ; step low
        iny
        lda (DSP),y
        sta TMP3                ; step high
        clc
        lda DSP
        adc #2
        sta DSP
        bcc @step
        inc DSP+1
@step:
        ldy #0
        lda (RSP),y
        sec
        ldy #2
        sbc (RSP),y
        sta TMP0                ; old_diff = index - limit (low)
        ldy #1
        lda (RSP),y
        ldy #3
        sbc (RSP),y
        sta TMP1                ; old_diff high

        ; index += step
        ldy #0
        lda (RSP),y
        clc
        adc TMP2
        sta (RSP),y
        iny
        lda (RSP),y
        adc TMP3
        sta (RSP),y

        ; new_diff = new_index - limit
        ldy #0
        lda (RSP),y
        sec
        ldy #2
        sbc (RSP),y
        sta TMP2
        ldy #1
        lda (RSP),y
        ldy #3
        sbc (RSP),y
        sta TMP3

        ; If sign bit of (old_diff ^ new_diff) is 1, crossed limit
        lda TMP1
        eor TMP3
        bmi @exit_loop

        ldy #0
        lda (IP),y
        tax
        iny
        lda (IP),y
        stx IP
        sta IP+1
        rts

@exit_loop:
        clc
        lda RSP
        adc #4
        sta RSP
        bcc @adv
        inc RSP+1
@adv:
        clc
        lda IP
        adc #2
        sta IP
        bcc @done
        inc IP+1
@done:  rts

i_prim:                         ; ( -- index )
        ldy #0
        lda (RSP),y
        sta TMP0
        iny
        lda (RSP),y
        sta TMP1
        jmp push_cell

; ------------------------------------------------------------
; Immediate Compiling & Comment Words
; ------------------------------------------------------------

backslash_comment:
        ldy tibptr
@loop:
        lda tib,y
        beq @check_trunc
        iny
        jmp @loop
@check_trunc:
        sty tibptr
        lda line_trunc
        beq @done
        lda #0
        sta line_trunc
@drain_fbuf:
        ldy fbuf_ptr
        cpy fbuf_len
        bcc @drain_byte
        lda #<fbuf
        sta r0
        lda #>fbuf
        sta r0+1
        lda #<FBUF_SIZE
        sta r1
        lda #>FBUF_SIZE
        sta r1+1
        lda in_fd
        jsr SYS_READ
        bcs @done
        lda r1
        ora r1+1
        beq @done
        lda r1
        sta fbuf_len
        ldy #0
        sty fbuf_ptr
@drain_byte:
        lda fbuf,y
        inc fbuf_ptr
        cmp #10                 ; stop once LF is consumed
        beq @done
        cmp #13
        beq @done
        jmp @drain_fbuf
@done:
        rts

paren_comment:
        lda #1
        sta in_comment
@loop:
        ldy tibptr
        lda tib,y
        beq @done               ; end of line, stay in_comment=1
        inc tibptr
        cmp #')'
        beq @closed
        jmp @loop
@closed:
        lda #0
        sta in_comment
@done:  rts

;backslash_comment:
;        ldy tibptr
;@loop:
;        lda tib,y
;        beq @done
;        iny
;        jmp @loop
;@done:
;        sty tibptr
;        rts
;
;paren_comment:
;        lda #1
;        sta in_comment
;@loop:
;        ldy tibptr
;        lda tib,y
;        beq @done               ; end of line, stay in_comment=1
;        inc tibptr
;        cmp #')'
;        beq @closed
;        jmp @loop
;@closed:
;        lda #0
;        sta in_comment
;@done:  rts

do_comp:
        lda #<do_runtime
        ldx #>do_runtime
        jsr comma_cfa
        lda here
        sta TMP0
        lda here+1
        sta TMP1
        jmp push_cell

loop_comp:
        lda #<loop_runtime
        ldx #>loop_runtime
        jsr comma_cfa
        jmp pop_and_comma

plusloop_comp:
        lda #<plusloop_runtime
        ldx #>plusloop_runtime
        jsr comma_cfa
        jmp pop_and_comma

begin_comp:
        lda here
        sta TMP0
        lda here+1
        sta TMP1
        jmp push_cell

until_comp:
        lda #<zbranch_runtime
        ldx #>zbranch_runtime
        jsr comma_cfa
        jmp pop_and_comma

while_comp:
        lda #<zbranch_runtime
        ldx #>zbranch_runtime
        jsr comma_cfa
        lda here
        sta TMP0
        lda here+1
        sta TMP1
        jsr push_cell
        lda #0
        tax
        jmp comma_cfa

repeat_comp:
        ; Stack has: ( begin_addr while_patch_addr )
        lda #4
        jsr ctl_check
        bcs @ok
        jmp ctl_error
@ok:
        lda #<branch_runtime
        ldx #>branch_runtime
        jsr comma_cfa
        ; Pop while_patch_addr into TMP2/TMP3
        ldy #0
        lda (DSP),y
        sta TMP2
        iny
        lda (DSP),y
        sta TMP3
        ; Pop begin_addr into TMP0/TMP1
        iny
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        sta TMP1
        clc
        lda DSP
        adc #4
        sta DSP
        bcc @patch
        inc DSP+1
@patch:
        ; Patch with here+2 (just past the cell compiled next). This must
        ; happen BEFORE comma_cfa, which clobbers TMP3/TMP4.
        clc
        lda here
        adc #2
        ldy #0
        sta (TMP2),y
        lda here+1
        adc #0
        iny
        sta (TMP2),y
        lda TMP0
        ldx TMP1
        jmp comma_cfa

if_comp:
        lda #<zbranch_runtime
        ldx #>zbranch_runtime
        jsr comma_cfa
        lda here
        sta TMP0
        lda here+1
        sta TMP1
        jsr push_cell
        lda #0
        tax
        jmp comma_cfa

else_comp:
        lda #2
        jsr ctl_check
        bcs @ok
        jmp ctl_error
@ok:
        lda #<branch_runtime
        ldx #>branch_runtime
        jsr comma_cfa
        ; swap TOS (the if's patch addr, kept in TMP2/TMP3) for the address
        ; of the new placeholder cell (here)
        ldy #0
        lda (DSP),y
        sta TMP2
        lda here
        sta (DSP),y
        iny
        lda (DSP),y
        sta TMP3
        lda here+1
        sta (DSP),y
        ; patch the if with here+2, BEFORE comma_cfa (it clobbers TMP3/TMP4)
        clc
        lda here
        adc #2
        ldy #0
        sta (TMP2),y
        lda here+1
        adc #0
        iny
        sta (TMP2),y
        lda #0
        tax
        jmp comma_cfa           ; reserve the placeholder cell

then_comp:
        lda #2
        jsr ctl_check
        bcs @ok
        jmp ctl_error
@ok:
        ldy #0
        lda (DSP),y
        sta TMP2
        iny
        lda (DSP),y
        sta TMP3
        clc
        lda DSP
        adc #2
        sta DSP
        bcc @patch
        inc DSP+1
@patch:
        ldy #0
        lda here
        sta (TMP2),y
        iny
        lda here+1
        sta (TMP2),y
        rts

pop_and_comma:
        lda #2
        jsr ctl_check
        bcs @chk
        jmp ctl_error
@chk:
        ldy #0
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        sta TMP1
        clc
        lda DSP
        adc #2
        sta DSP
        bcc @ok
        inc DSP+1
@ok:
        lda TMP0
        ldx TMP1
        jmp comma_cfa

; ctl_check: A = bytes of control-flow data that must be on the data stack
; above the stack depth recorded by ':'. Returns C set if present.
ctl_check:
        sta TMP2
        sec
        lda colon_dsp
        sbc DSP
        tax
        lda colon_dsp+1
        sbc DSP+1
        bmi @bad
        bne @ok
        cpx TMP2
        bcs @ok
@bad:
        clc
        rts
@ok:
        sec
        rts

ctl_error:
        lda #<msg_ctl
        ldx #>msg_ctl
        jsr print
        jmp abort_line

; ------------------------------------------------------------
; : and ;
; ------------------------------------------------------------

colon:
        lda state
        bne interp_only_err
        lda here
        sta saved_here
        lda here+1
        sta saved_here+1
        lda latest
        sta saved_latest
        lda latest+1
        sta saved_latest+1
        jsr make_header
        lda #K_COLON            ; special CFA = colon word
        ldx #$FF
        jsr comma_cfa
        lda here                ; body address, for recurse
        sta cur_body
        lda here+1
        sta cur_body+1
        lda #F_HIDDEN           ; smudge: invisible until ';'
        jsr hdr_setflags
        lda DSP
        sta colon_dsp
        lda DSP+1
        sta colon_dsp+1
        lda #1
        sta state
        rts

interp_only_err:
        lda #<msg_interp_only
        ldx #>msg_interp_only
        jmp throw

semicolon:
        lda state
        beq @done
        lda DSP                 ; control stack must be balanced
        cmp colon_dsp
        bne @bad
        lda DSP+1
        cmp colon_dsp+1
        bne @bad
        lda #<exit
        ldx #>exit
        jsr comma_cfa
        lda #F_HIDDEN           ; reveal the finished word
        jsr hdr_clrflags
        lda #0
        sta state
@done:  rts
@bad:
        lda #<msg_unbalanced
        ldx #>msg_unbalanced
        jsr print
        jmp abort_line

; ------------------------------------------------------------
; Primitives
; ------------------------------------------------------------

call_cfa:
        jmp $FFFF

plus:
        ldy #0
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        sta TMP1
        clc
        lda DSP
        adc #2
        sta DSP
        bcc @add
        inc DSP+1
@add:
        ldy #0
        lda (DSP),y
        clc
        adc TMP0
        sta (DSP),y
        iny
        lda (DSP),y
        adc TMP1
        sta (DSP),y
        rts

minus:                          ; ( a b -- a-b )
        ldy #0
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        sta TMP1
        clc
        lda DSP
        adc #2
        sta DSP
        bcc @sub
        inc DSP+1
@sub:
        ldy #0
        lda (DSP),y
        sec
        sbc TMP0
        sta (DSP),y
        iny
        lda (DSP),y
        sbc TMP1
        sta (DSP),y
        rts

star:                           ; ( a b -- a*b )
        ldy #0
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        sta TMP1
        iny
        lda (DSP),y
        sta TMP2
        iny
        lda (DSP),y
        sta TMP3

        lda #0
        sta TMP4
        tax

        ldy #16
@loop:
        lsr TMP1
        ror TMP0
        bcc @no_add
        clc
        lda TMP4
        adc TMP2
        sta TMP4
        txa
        adc TMP3
        tax
@no_add:
        asl TMP2
        rol TMP3
        dey
        bne @loop

        clc
        lda DSP
        adc #2
        sta DSP
        bcc @store
        inc DSP+1
@store:
        ldy #0
        lda TMP4
        sta (DSP),y
        iny
        txa
        sta (DSP),y
        rts

; udivmod: TMP0/1 = dividend, TMP2/3 = divisor
;      ->  TMP0/1 = quotient, TMP4 = remainder low, X = remainder high
; Throws "division by zero". Leaves TMP2/3 untouched.
udivmod:
        lda TMP2
        ora TMP3
        bne @go
        lda #<msg_divzero
        ldx #>msg_divzero
        jmp throw
@go:
        lda #0
        sta TMP4
        tax
        ldy #16
@loop:
        asl TMP0
        rol TMP1
        rol TMP4
        txa
        rol a
        tax
        lda TMP4
        sec
        sbc TMP2
        pha
        txa
        sbc TMP3
        bcc @skip
        tax
        pla
        sta TMP4
        inc TMP0
        jmp @next
@skip:
        pla
@next:
        dey
        bne @loop
        rts

; load ( n1 n2 ) from the stack: TMP2/3 = n2 (top), TMP0/1 = n1
load_div_args:
        ldy #0
        lda (DSP),y
        sta TMP2
        iny
        lda (DSP),y
        sta TMP3
        iny
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        sta TMP1
        rts

; store TMP0/1 (quotient) at TOS and TMP4/rem_hi (remainder) below it
store_qr:
        ldy #0
        lda TMP0
        sta (DSP),y
        iny
        lda TMP1
        sta (DSP),y
        iny
        lda TMP4
        sta (DSP),y
        iny
        lda rem_hi
        sta (DSP),y
        rts

slashmod:                       ; ( u1 u2 -- urem uquot )   unsigned
        jsr load_div_args
        jsr udivmod
        stx rem_hi
        jmp store_qr

; sdivmod: floored signed division of the two cells on the stack.
; Result in TMP0/1 = quotient, TMP4/rem_hi = remainder (sign of the divisor).
sdivmod:
        jsr load_div_args
        ldx #0                  ; X = flags: bit7 n1<0, bit6 n2<0
        lda TMP3
        bpl @dpos
        sec
        lda #0
        sbc TMP2
        sta TMP2
        lda #0
        sbc TMP3
        sta TMP3
        ldx #$40
@dpos:
        lda TMP1
        bpl @npos
        sec
        lda #0
        sbc TMP0
        sta TMP0
        lda #0
        sbc TMP1
        sta TMP1
        txa
        ora #$80
        tax
@npos:
        stx sd_flags
        jsr udivmod             ; unsigned on the magnitudes
        stx rem_hi
        lda sd_flags
        and #$C0
        beq @fix_rem            ; both non-negative
        cmp #$C0
        beq @fix_rem            ; both negative: quotient stays positive
        ; signs differ: quotient is negative, rounded toward -infinity
        lda TMP4
        ora rem_hi
        beq @negq               ; exact: no adjustment
        inc TMP0                ; q = q + 1
        bne @q1
        inc TMP1
@q1:
        sec                     ; r = |divisor| - r
        lda TMP2
        sbc TMP4
        sta TMP4
        lda TMP3
        sbc rem_hi
        sta rem_hi
@negq:
        sec
        lda #0
        sbc TMP0
        sta TMP0
        lda #0
        sbc TMP1
        sta TMP1
@fix_rem:
        lda sd_flags
        and #$40
        beq @done               ; divisor positive: remainder positive
        sec
        lda #0
        sbc TMP4
        sta TMP4
        lda #0
        sbc rem_hi
        sta rem_hi
@done:  rts

smod_prim:                      ; /mod ( n1 n2 -- rem quot )  floored
        jsr sdivmod
        jmp store_qr

slash:                          ; / ( n1 n2 -- quot )
        jsr sdivmod
        jsr drop
        ldy #0
        lda TMP0
        sta (DSP),y
        iny
        lda TMP1
        sta (DSP),y
        rts

mod_prim:                       ; mod ( n1 n2 -- rem )
        jsr sdivmod
        jsr drop
        ldy #0
        lda TMP4
        sta (DSP),y
        iny
        lda rem_hi
        sta (DSP),y
        rts

umslashmod:                     ; ( ud_low ud_high u -- rem quot )
        ldy #0
        lda (DSP),y
        sta TMP2
        iny
        lda (DSP),y
        sta TMP3
        ora TMP2
        bne @nz
        lda #<msg_divzero
        ldx #>msg_divzero
        jmp throw
@nz:
        iny
        lda (DSP),y
        sta TMP1
        iny
        lda (DSP),y
        sta TMP4
        iny
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        pha

        clc
        lda DSP
        adc #2
        sta DSP
        bcc @prep
        inc DSP+1
@prep:
        lda #0
        ldy #2
        sta (DSP),y
        ldx #0
        pla

        ldy #32
@loop:
        asl TMP0
        rol a
        rol TMP1
        rol TMP4
        pha
        tya
        pha

        ldy #2
        lda (DSP),y
        rol a
        sta (DSP),y
        txa
        rol a
        tax
        php                     ; C = bit 16 of the shifted remainder
        lda (DSP),y
        sec
        sbc TMP2
        pha                     ; low byte of difference
        txa
        sbc TMP3                ; A = high byte of difference
        bcs @sub_ok             ; 16-bit remainder >= divisor
        tay                     ; borrow: stash high diff in Y
        pla                     ; A = low diff
        plp                     ; C = bit 16
        bcc @iter               ; remainder < divisor: leave it alone
        pha                     ; bit 16 set => 17-bit value >= divisor
        tya
        tax                     ; X = high diff
        pla                     ; A = low diff
        ldy #2
        sta (DSP),y
        inc TMP0
        jmp @iter
@sub_ok:
        tax                     ; X = high diff
        pla                     ; A = low diff
        plp                     ; drop saved flags
        ldy #2
        sta (DSP),y
        inc TMP0
@iter:
        pla
        tay
        pla
        dey
        bne @loop

        ldy #0
        pha
        lda TMP0
        sta (DSP),y
        iny
        pla
        sta (DSP),y
        ldy #3
        txa
        sta (DSP),y
        rts

; ------------------------------------------------------------
; Comparison Primitives (Return -1 for true, 0 for false)
; ------------------------------------------------------------

eq_prim:                        ; ( a b -- flag )
        ldy #0
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        sta TMP1
        clc
        lda DSP
        adc #2
        sta DSP
        bcc @cmp
        inc DSP+1
@cmp:
        ldy #0
        lda (DSP),y
        cmp TMP0
        bne @false
        iny
        lda (DSP),y
        cmp TMP1
        bne @false
@true:
        ldy #0
        lda #$FF
        sta (DSP),y
        iny
        sta (DSP),y
        rts
@false:
        ldy #0
        lda #0
        sta (DSP),y
        iny
        sta (DSP),y
        rts

neq_prim:                       ; ( a b -- flag )
        jsr eq_prim
        ldy #0
        lda (DSP),y
        eor #$FF
        sta (DSP),y
        iny
        lda (DSP),y
        eor #$FF
        sta (DSP),y
        rts

lt_prim:                        ; ( a b -- flag ) signed 16-bit a < b
        ldy #0
        lda (DSP),y
        sta TMP0                ; b low
        iny
        lda (DSP),y
        sta TMP1                ; b high
        clc
        lda DSP
        adc #2
        sta DSP
        bcc @cmp
        inc DSP+1
@cmp:
        ldy #0
        lda (DSP),y
        sec
        sbc TMP0
        iny
        lda (DSP),y
        sbc TMP1
        bvc @no_ovf
        eor #$80
@no_ovf:
        bmi @true
        lda #0
        beq @store
@true:
        lda #$FF
@store:
        ldy #0
        sta (DSP),y
        iny
        sta (DSP),y
        rts

gt_prim:                        ; ( a b -- flag ) signed 16-bit a > b
        jsr swap
        jmp lt_prim

zeq_prim:                       ; ( n -- flag )
        ldy #0
        lda (DSP),y
        iny
        ora (DSP),y
        beq @true
        lda #0
        beq @store
@true:
        lda #$FF
@store:
        ldy #0
        sta (DSP),y
        iny
        sta (DSP),y
        rts

; ------------------------------------------------------------
; Stack, I/O, Memory & Breadbin Syscall Primitives
; ------------------------------------------------------------

dot:
        ldy #0
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        tax
        lda TMP0
        jsr SYS_PRINTDEC
        ;jsr newline
        lda #' '
        jsr SYS_PUTC
        clc
        lda DSP
        adc #2
        sta DSP
        bcc @next
        inc DSP+1
@next:
        rts

dup:
        ldy #0
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        sta TMP1
        sec
        lda DSP
        sbc #2
        sta DSP
        bcs @store
        dec DSP+1
@store:
        ldy #0
        lda TMP0
        sta (DSP),y
        iny
        lda TMP1
        sta (DSP),y
        rts

drop:
        clc
        lda DSP
        adc #2
        sta DSP
        bcc @next
        inc DSP+1
@next:
        rts

swap:
        ldy #0
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        sta TMP1
        iny
        lda (DSP),y
        sta TMP2
        iny
        lda (DSP),y
        sta TMP3
        ldy #0
        lda TMP2
        sta (DSP),y
        iny
        lda TMP3
        sta (DSP),y
        iny
        lda TMP0
        sta (DSP),y
        iny
        lda TMP1
        sta (DSP),y
        rts

over:
        ldy #2
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        sta TMP1
        sec
        lda DSP
        sbc #2
        sta DSP
        bcs @store
        dec DSP+1
@store:
        ldy #0
        lda TMP0
        sta (DSP),y
        iny
        lda TMP1
        sta (DSP),y
        rts

rot:                            ; ( a b c -- b c a )
        ldy #4
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        sta TMP1
        ldy #0
        lda (DSP),y
        sta TMP2
        iny
        lda (DSP),y
        sta TMP3

        ldy #2
        lda (DSP),y
        ldy #4
        sta (DSP),y
        ldy #3
        lda (DSP),y
        ldy #5
        sta (DSP),y

        ldy #2
        lda TMP2
        sta (DSP),y
        iny
        lda TMP3
        sta (DSP),y

        ldy #0
        lda TMP0
        sta (DSP),y
        iny
        lda TMP1
        sta (DSP),y
        rts

nip:                            ; ( a b -- b )
        ldy #0
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        sta TMP1
        clc
        lda DSP
        adc #2
        sta DSP
        bcc @s
        inc DSP+1
@s:
        ldy #0
        lda TMP0
        sta (DSP),y
        iny
        lda TMP1
        sta (DSP),y
        rts

tuck:                           ; ( a b -- b a b )
        jsr swap
        jmp over

twodup:                         ; ( a b -- a b a b )
        jsr over
        jmp over

emit:
        ldy #0
        lda (DSP),y
        jsr SYS_PUTC
        clc
        lda DSP
        adc #2
        sta DSP
        bcc @done
        inc DSP+1
@done:  rts

space:
        lda #' '
        jsr SYS_PUTC
        rts

cr:
        lda #10
        jsr SYS_PUTC
        rts

dotquote:
        lda state
        bne @compile
        ldy tibptr
@skip:
        lda tib,y
        beq @idone
        cmp #' '
        beq @next_sp
        cmp #9
        beq @next_sp
        jmp @body
@next_sp:
        iny
        jmp @skip
@body:
        lda tib,y
        beq @idone
        cmp #$22
        beq @iend
        sta TMP2
        tya
        pha
        lda TMP2
        jsr SYS_PUTC
        pla
        tay
        iny
        jmp @body
@iend:
        iny
@idone:
        sty tibptr
        rts

@compile:
        ldy tibptr
@cskip:
        lda tib,y
        beq @bad
        cmp #' '
        beq @cnext_sp
        cmp #9
        beq @cnext_sp
        jmp @cbegin
@cnext_sp:
        iny
        jmp @cskip
@cbegin:
        tya
        pha
        ldx #0
@clen:
        lda tib,y
        beq @badpop
        cmp #$22
        beq @cgot
        inx
        iny
        jmp @clen
@cgot:
        iny
        sty tibptr
        stx TMP2
        lda #<do_dotq
        ldx #>do_dotq
        jsr comma_cfa
        lda TMP2
        ldx #0
        jsr comma_cfa
        pla
        tay
        lda here
        sta TMP0
        lda here+1
        sta TMP1
        ldx #0
@ccopy:
        cpx TMP2
        beq @cpad
        lda tib,y
        sty TMP4
        ldy #0
        sta (TMP0),y
        ldy TMP4
        inc TMP0
        bne @ci
        inc TMP1
@ci:
        iny
        inx
        jmp @ccopy
@cpad:
        lda TMP2
        lsr
        bcc @cstore
        ldy #0
        lda #0
        sta (TMP0),y
        inc TMP0
        bne @cstore
        inc TMP1
@cstore:
        lda TMP0
        sta here
        lda TMP1
        sta here+1
        rts
@badpop:
        pla
@bad:
        lda #<msg_noquote
        ldx #>msg_noquote
        jsr print
        jmp abort_line

peek:                           ; ( addr -- byte )
        ldy #0
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        sta TMP1
        ldy #0
        lda (TMP0),y
        ldy #0
        sta (DSP),y
        iny
        lda #0
        sta (DSP),y
        rts

poke:                           ; ( value addr -- )
        jsr need2
        ldy #0
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        sta TMP1
        ldy #2
        lda (DSP),y
        ldy #0
        sta (TMP0),y
        clc
        lda DSP
        adc #4
        sta DSP
        bcc @done
        inc DSP+1
@done:  rts


clock_prim:                     ; ( -- ud_low ud_high ) SYS_CLOCK A=0 -> 32-bit Unix seconds
        lda #<clock_buf
        sta r0
        lda #>clock_buf
        sta r0+1
        lda #0
        jsr SYS_CLOCK

        lda clock_buf
        sta TMP0
        lda clock_buf+1
        sta TMP1
        jsr push_cell           ; low 16 bits

        lda clock_buf+2
        sta TMP0
        lda clock_buf+3
        sta TMP1
        jmp push_cell           ; high 16 bits on top

sleep_prim:                     ; ( ticks -- ) SYS_SLEEP
        ldy #0
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        tax
        clc
        lda DSP
        adc #2
        sta DSP
        bcc @call
        inc DSP+1
@call:
        lda TMP0
        jmp SYS_SLEEP

; ------------------------------------------------------------
; FIND
; ------------------------------------------------------------

find:
        sta TMP0
        stx TMP1
        sty TMP2

        lda latest
        sta TMP3
        lda latest+1
        sta TMP4

@loop:
        lda TMP3
        ora TMP4
        beq @notfound

        ldy #2
        lda (TMP3),y
        and #F_CMPMASK          ; drop IMM/COMPONLY; a HIDDEN word can never match
        cmp TMP2
        bne @next

        ldx #0
@cmp:
        cpx TMP2
        beq @match
        txa
        tay
        lda (TMP0),y
        pha
        txa
        clc
        adc #3
        tay
        pla
        cmp (TMP3),y
        bne @next
        inx
        jmp @cmp

@match:
        ldy #2                  ; remember immediate/compile-only flags
        lda (TMP3),y
        and #(F_IMM|F_COMPONLY)
        sta foundflags
        txa
        clc
        adc #3
        adc TMP3
        sta TMP3
        bcc @cfa
        inc TMP4
@cfa:
        ldy #0
        lda (TMP3),y
        pha
        iny
        lda (TMP3),y
        tax
        pla
        clc
        rts

@next:
        ldy #0
        lda (TMP3),y
        tax
        iny
        lda (TMP3),y
        stx TMP3
        sta TMP4
        jmp @loop

@notfound:
        sec
        rts

; ------------------------------------------------------------
; create_header: A/X = name, Y = length. Links a new header at 'here'.
; Header: [link 2][flags|len 1][name...]  then the CFA cell follows.
; ------------------------------------------------------------

create_header:
        sta TMP0
        stx TMP1
        sty TMP2

        ldy #0
        lda latest
        sta (here),y
        iny
        lda latest+1
        sta (here),y
        iny
        lda TMP2
        sta (here),y            ; flags = 0

        ldx #0
@copy:
        cpx TMP2
        beq @done
        txa
        tay
        lda (TMP0),y
        pha
        txa
        clc
        adc #3
        tay
        pla
        sta (here),y
        inx
        jmp @copy
@done:
        lda here
        sta latest
        lda here+1
        sta latest+1

        lda TMP2
        clc
        adc #3
        adc here
        sta here
        bcc @ret
        inc here+1
@ret:   rts

; ------------------------------------------------------------
; comma_cfa: store A/X at 'here' and advance. Clobbers only A and Y.
; ------------------------------------------------------------

comma_cfa:
        ldy #0
        sta (here),y
        iny
        txa
        sta (here),y
        clc
        lda here
        adc #2
        sta here
        bcc @ret
        inc here+1
@ret:   rts

; ------------------------------------------------------------
; Support: errors, stack guards, header flags
; ------------------------------------------------------------

; throw: A/X = message. Prints it, unwinds the hardware stack to the outer
; interpreter, aborts the line and carries on. Never returns.
throw:
        jsr print
        ldx exec_sp
        txs
        jsr abort_line
        jmp interp_resume

dstack_check:                   ; preserves TMP0-TMP4; clobbers A and Y
        sec                     ; offset = DSP - (dstack+16), valid range 0..DSTACK_SIZE-16
        lda DSP
        sbc #<(dstack+16)
        tay
        lda DSP+1
        sbc #>(dstack+16)
        bne @far
        cpy #(DSTACK_SIZE-16+1)
        bcs dstack_under
        rts
@far:
        bmi dstack_over         ; below the base: stack grew into the guard zone
        jmp dstack_under        ; far above the top

need1:                          ; throw unless the stack holds at least N cells
        lda #1
        bne need_cells
need2:
        lda #2
        bne need_cells
need3:
        lda #3
need_cells:                     ; A = N. Clobbers A, TMP0, TMP1
        asl a
        clc
        adc DSP
        sta TMP0
        lda DSP+1
        adc #0
        sta TMP1                ; TMP0/1 = DSP + 2N must not pass the stack top
        sec
        lda TMP0
        sbc #<(dstack+DSTACK_SIZE+1)
        lda TMP1
        sbc #>(dstack+DSTACK_SIZE+1)
        bcs dstack_under
        rts

drop_bytes:                     ; DSP += A
        clc
        adc DSP
        sta DSP
        bcc @r
        inc DSP+1
@r:     rts

dstack_under:
        lda #<msg_underflow
        ldx #>msg_underflow
        jmp throw
dstack_over:
        lda #<msg_overflow
        ldx #>msg_overflow
        jmp throw

body_addr:                      ; A/X = CFA field address (TMP3/4) + 2
        clc
        lda TMP3
        adc #2
        pha
        lda TMP4
        adc #0
        tax
        pla
        rts

hdr_setflags:                   ; A = bits to set in the latest header's flag byte
        pha
        lda latest
        sta TMP0
        lda latest+1
        sta TMP1
        ldy #2
        pla
        ora (TMP0),y
        sta (TMP0),y
        rts

hdr_clrflags:                   ; A = bits to clear
        eor #$FF
        sta TMP2
        lda latest
        sta TMP0
        lda latest+1
        sta TMP1
        ldy #2
        lda (TMP0),y
        and TMP2
        sta (TMP0),y
        rts

make_header:                    ; parse next word and create its header
        jsr word
        bcs @noname
        ldy #0
@len:   lda wordbuf,y
        beq @got
        iny
        bne @len
@got:
        lda #<wordbuf
        ldx #>wordbuf
        jmp create_header
@noname:
        lda #<msg_noname
        ldx #>msg_noname
        jmp throw

; ------------------------------------------------------------
; Logic, memory, return stack, defining words
; ------------------------------------------------------------

.macro BINOP_PRIM label, op
label:
        ldy #0
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        sta TMP1
        jsr drop
        ldy #0
        lda (DSP),y
        op TMP0
        sta (DSP),y
        iny
        lda (DSP),y
        op TMP1
        sta (DSP),y
        rts
.endmacro

BINOP_PRIM and_prim, and
BINOP_PRIM or_prim,  ora
BINOP_PRIM xor_prim, eor

invert:                         ; ( x -- ~x )
        ldy #0
        lda (DSP),y
        eor #$FF
        sta (DSP),y
        iny
        lda (DSP),y
        eor #$FF
        sta (DSP),y
        rts

negate:                         ; ( n -- -n )
        ldy #0
        sec
        lda #0
        sbc (DSP),y
        sta (DSP),y
        iny
        lda #0
        sbc (DSP),y
        sta (DSP),y
        rts

fetch:                          ; @ ( addr -- x )
        ldy #0
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        sta TMP1
        ldy #0
        lda (TMP0),y
        pha
        iny
        lda (TMP0),y
        ldy #1
        sta (DSP),y
        pla
        dey
        sta (DSP),y
        rts

store:                          ; ! ( x addr -- )
        jsr need2
        ldy #0
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        sta TMP1
        ldy #2
        lda (DSP),y
        ldy #0
        sta (TMP0),y
        ldy #3
        lda (DSP),y
        ldy #1
        sta (TMP0),y
        clc
        lda DSP
        adc #4
        sta DSP
        bcc @d
        inc DSP+1
@d:     rts

to_r:                           ; >r ( x -- ) (R: -- x )
        jsr need1
        ldy #0
        lda (DSP),y
        pha
        iny
        lda (DSP),y
        tax
        pla
        jsr rpush
        jmp drop

r_from:                         ; r> ( -- x ) (R: x -- )
        jsr rpop_tmp
        jmp push_cell

immediate_prim:                 ; mark the most recent definition immediate
        lda #F_IMM
        jmp hdr_setflags

recurse_comp:                   ; compile a call to the word being defined
        lda cur_body
        ldx cur_body+1
        jmp comma_cfa

variable_prim:                  ; variable ( "name" -- )
        lda state
        beq @ok
        jmp interp_only_err
@ok:
        jsr make_header
        lda #K_VAR
        ldx #$FF
        jsr comma_cfa
        lda #0
        tax
        jmp comma_cfa           ; one cell of storage, initially 0

constant_prim:                  ; constant ( x "name" -- )
        lda state
        beq @ok
        jmp interp_only_err
@ok:
        jsr need1
        ldy #0
        lda (DSP),y
        pha                     ; value low
        iny
        lda (DSP),y
        pha                     ; value high
        jsr drop
        jsr make_header
        lda #K_CONST
        ldx #$FF
        jsr comma_cfa
        pla
        tax
        pla
        jmp comma_cfa

; ------------------------------------------------------------
; Memory and dictionary-space words
; ------------------------------------------------------------

plusstore:                      ; +! ( n addr -- )
        jsr need2
        ldy #0
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        sta TMP1
        ldy #0
        clc
        lda (TMP0),y
        ldy #2
        adc (DSP),y
        ldy #0
        sta (TMP0),y
        ldy #1
        lda (TMP0),y
        ldy #3
        adc (DSP),y
        ldy #1
        sta (TMP0),y
        lda #4
        jmp drop_bytes

twofetch:                       ; 2@ ( addr -- x1 x2 )  x2 is at addr, x1 at addr+2
        jsr need1
        ldy #0
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        sta TMP1
        sec
        lda DSP
        sbc #2
        sta DSP
        bcs @go
        dec DSP+1
@go:
        ldy #3
@l:     lda (TMP0),y
        sta (DSP),y
        dey
        bpl @l
        rts

twostore:                       ; 2! ( x1 x2 addr -- )
        jsr need3
        ldy #0
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        sta TMP1
        clc
        lda DSP
        adc #2
        sta TMP2
        lda DSP+1
        adc #0
        sta TMP3
        ldy #3
@l:     lda (TMP2),y
        sta (TMP0),y
        dey
        bpl @l
        lda #6
        jmp drop_bytes

cells_prim:                     ; cells ( n -- 2n )
        ldy #0
        lda (DSP),y
        asl a
        sta (DSP),y
        iny
        lda (DSP),y
        rol a
        sta (DSP),y
        rts

cellplus:                       ; cell+ ( a -- a+2 )
        ldy #0
        clc
        lda (DSP),y
        adc #2
        sta (DSP),y
        iny
        lda (DSP),y
        adc #0
        sta (DSP),y
        rts

fill_prim:                      ; fill ( addr u char -- )
        jsr need3
        ldy #0
        lda (DSP),y
        sta TMP4                ; fill byte
        ldy #2
        lda (DSP),y
        sta TMP2                ; count
        iny
        lda (DSP),y
        sta TMP3
        iny
        lda (DSP),y
        sta TMP0                ; address
        iny
        lda (DSP),y
        sta TMP1
        lda TMP2
        ora TMP3
        beq @done
@loop:
        lda TMP4
        ldy #0
        sta (TMP0),y
        inc TMP0
        bne @nc
        inc TMP1
@nc:
        lda TMP2
        bne @dec
        dec TMP3
@dec:
        dec TMP2
        lda TMP2
        ora TMP3
        bne @loop
@done:
        lda #6
        jmp drop_bytes

; mv_load: ( src dst u ) -> TMP0/1 = src, TMP2/3 = dst, mv_cnt = u
mv_load:
        ldy #0
        lda (DSP),y
        sta mv_cnt
        iny
        lda (DSP),y
        sta mv_cnt+1
        iny
        lda (DSP),y
        sta TMP2
        iny
        lda (DSP),y
        sta TMP3
        iny
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        sta TMP1
        rts

mv_forward:                     ; copy from low to high addresses
        lda mv_cnt
        ora mv_cnt+1
        beq @done
@loop:
        ldy #0
        lda (TMP0),y
        sta (TMP2),y
        inc TMP0
        bne @a
        inc TMP1
@a:     inc TMP2
        bne @b
        inc TMP3
@b:     lda mv_cnt
        bne @c
        dec mv_cnt+1
@c:     dec mv_cnt
        lda mv_cnt
        ora mv_cnt+1
        bne @loop
@done:  rts

mv_backward:                    ; copy from high to low addresses
        lda mv_cnt
        ora mv_cnt+1
        beq @done
        clc
        lda TMP0
        adc mv_cnt
        sta TMP0
        lda TMP1
        adc mv_cnt+1
        sta TMP1
        clc
        lda TMP2
        adc mv_cnt
        sta TMP2
        lda TMP3
        adc mv_cnt+1
        sta TMP3
@loop:
        lda TMP0
        bne @s
        dec TMP1
@s:     dec TMP0
        lda TMP2
        bne @d
        dec TMP3
@d:     dec TMP2
        ldy #0
        lda (TMP0),y
        sta (TMP2),y
        lda mv_cnt
        bne @c
        dec mv_cnt+1
@c:     dec mv_cnt
        lda mv_cnt
        ora mv_cnt+1
        bne @loop
@done:  rts

cmove_prim:                     ; cmove ( src dst u -- ) ascending copy
        jsr need3
        jsr mv_load
        jsr mv_forward
        lda #6
        jmp drop_bytes

move_prim:                      ; move ( src dst u -- ) safe for overlapping regions
        jsr need3
        jsr mv_load
        sec                     ; backward iff (dst - src) < u, unsigned
        lda TMP2
        sbc TMP0
        tax
        lda TMP3
        sbc TMP1
        tay
        txa
        sec
        sbc mv_cnt
        tya
        sbc mv_cnt+1
        bcs @fwd
        jsr mv_backward
        jmp @done
@fwd:   jsr mv_forward
@done:  lda #6
        jmp drop_bytes

; dict_room: A = bytes about to be added at here; throws if they would not fit
dict_room:
        clc
        adc here
        sta TMP0
        lda here+1
        adc #0
        sta TMP1
        sec
        lda TMP0
        sbc #<(dictionary+DICT_SIZE+1)
        lda TMP1
        sbc #>(dictionary+DICT_SIZE+1)
        bcs @full
        rts
@full:
        lda #<msg_dictfull
        ldx #>msg_dictfull
        jmp throw

here_prim:                      ; here ( -- addr )
        lda here
        sta TMP0
        lda here+1
        sta TMP1
        jmp push_cell

comma_prim:                     ; , ( x -- )  append a cell
        jsr need1
        lda #2
        jsr dict_room
        ldy #0
        lda (DSP),y
        pha
        iny
        lda (DSP),y
        tax
        pla
        jsr comma_cfa
        jmp drop

ccomma_prim:                    ; c, ( char -- )  append a byte
        jsr need1
        lda #1
        jsr dict_room
        ldy #0
        lda (DSP),y
        sta (here),y
        inc here
        bne @d
        inc here+1
@d:     jmp drop

allot_prim:                     ; allot ( n -- )  move 'here' by n (may be negative)
        jsr need1
        ldy #0
        clc
        lda (DSP),y
        adc here
        sta TMP0
        iny
        lda (DSP),y
        adc here+1
        sta TMP1
        sec                     ; new here must be >= dictionary
        lda TMP0
        sbc #<dictionary
        lda TMP1
        sbc #>dictionary
        bcc @bad
        sec                     ; ... and <= dictionary + DICT_SIZE
        lda TMP0
        sbc #<(dictionary+DICT_SIZE+1)
        lda TMP1
        sbc #>(dictionary+DICT_SIZE+1)
        bcs @bad
        lda TMP0
        sta here
        lda TMP1
        sta here+1
        jmp drop
@bad:
        lda #<msg_dictfull
        ldx #>msg_dictfull
        jmp throw

; ------------------------------------------------------------
; More standard words
; ------------------------------------------------------------

oneplus:                        ; 1+ ( n -- n+1 )
        ldy #0
        clc
        lda (DSP),y
        adc #1
        sta (DSP),y
        iny
        lda (DSP),y
        adc #0
        sta (DSP),y
        rts

oneminus:                       ; 1- ( n -- n-1 )
        ldy #0
        sec
        lda (DSP),y
        sbc #1
        sta (DSP),y
        iny
        lda (DSP),y
        sbc #0
        sta (DSP),y
        rts

twoslash:                       ; 2/ ( n -- n/2 )  arithmetic shift, keeps the sign
        ldy #1
        lda (DSP),y
        cmp #$80                ; carry = sign bit
        ror a
        sta (DSP),y
        dey
        lda (DSP),y
        ror a
        sta (DSP),y
        rts

abs_prim:                       ; abs ( n -- |n| )
        ldy #1
        lda (DSP),y
        bpl @ret
        jmp negate
@ret:   rts

min_prim:                       ; min ( a b -- smaller )  signed
        jsr need2
        jsr twodup
        jsr lt_prim             ; ( a b a<b )
        ldy #0
        lda (DSP),y
        pha
        jsr drop
        pla
        beq @b
        jmp drop                ; a<b: keep a
@b:     jmp nip                 ; else keep b

max_prim:                       ; max ( a b -- larger )  signed
        jsr need2
        jsr twodup
        jsr gt_prim             ; ( a b a>b )
        ldy #0
        lda (DSP),y
        pha
        jsr drop
        pla
        beq @b
        jmp drop                ; a>b: keep a
@b:     jmp nip

uless_prim:                     ; u< ( a b -- flag )  unsigned
        jsr need2
        ldy #2
        lda (DSP),y
        ldy #0
        sec
        sbc (DSP),y
        ldy #3
        lda (DSP),y
        ldy #1
        sbc (DSP),y
        lda #0
        bcs @st
        lda #$FF
@st:    pha
        jsr drop
        pla
        ldy #0
        sta (DSP),y
        iny
        sta (DSP),y
        rts

zlt_prim:                       ; 0< ( n -- flag )
        ldy #1
        lda (DSP),y
        asl a                   ; carry = sign bit
        lda #0
        bcc @st
        lda #$FF
@st:    ldy #0
        sta (DSP),y
        iny
        sta (DSP),y
        rts

zgt_prim:                       ; 0> ( n -- flag )
        ldy #1
        lda (DSP),y
        bmi @false
        dey
        ora (DSP),y
        beq @false
        lda #$FF
        bne @st
@false: lda #0
@st:    ldy #0
        sta (DSP),y
        iny
        sta (DSP),y
        rts

qdup:                           ; ?dup ( x -- x x | 0 )
        ldy #0
        lda (DSP),y
        iny
        ora (DSP),y
        beq @ret
        jmp dup
@ret:   rts

depth_prim:                     ; depth ( -- n )
        sec
        lda #<(dstack+DSTACK_SIZE)
        sbc DSP
        sta TMP0
        lda #>(dstack+DSTACK_SIZE)
        sbc DSP+1
        lsr a
        sta TMP1
        ror TMP0
        jmp push_cell

j_prim:                         ; j ( -- n )  index of the next outer do loop
        ldy #4
        lda (RSP),y
        sta TMP0
        iny
        lda (RSP),y
        sta TMP1
        jmp push_cell

unloop_prim:                    ; unloop  discard the loop parameters (before exit)
        jsr rpop_tmp
        jmp rpop_tmp

dots_prim:                      ; .s  print the stack, bottom first, without changing it
        lda #<(dstack+DSTACK_SIZE-2)
        sta s_ptr
        lda #>(dstack+DSTACK_SIZE-2)
        sta s_ptr+1
@loop:
        sec
        lda s_ptr
        sbc DSP
        lda s_ptr+1
        sbc DSP+1
        bcc @done               ; passed the top of stack
        lda s_ptr
        sta TMP0
        lda s_ptr+1
        sta TMP1
        ldy #1
        lda (TMP0),y
        tax
        dey
        lda (TMP0),y
        jsr SYS_PRINTDEC
        lda #' '
        jsr SYS_PUTC
        sec
        lda s_ptr
        sbc #2
        sta s_ptr
        lda s_ptr+1
        sbc #0
        sta s_ptr+1
        jmp @loop
@done:  rts

words_prim:                     ; words  list the visible dictionary, newest first
        lda latest
        sta w_ptr
        lda latest+1
        sta w_ptr+1
@entry:
        lda w_ptr
        ora w_ptr+1
        beq @done
        lda w_ptr
        sta TMP0
        lda w_ptr+1
        sta TMP1
        ldy #2
        lda (TMP0),y
        and #F_HIDDEN
        bne @link
        lda (TMP0),y
        and #F_LENMASK
        sta w_len
        lda #0
        sta w_idx
@char:
        lda w_idx
        cmp w_len
        beq @sp
        clc
        adc #3
        tay
        lda w_ptr
        sta TMP0
        lda w_ptr+1
        sta TMP1
        lda (TMP0),y
        jsr SYS_PUTC
        inc w_idx
        jmp @char
@sp:
        lda #' '
        jsr SYS_PUTC
@link:
        lda w_ptr
        sta TMP0
        lda w_ptr+1
        sta TMP1
        ldy #0
        lda (TMP0),y
        pha
        iny
        lda (TMP0),y
        sta w_ptr+1
        pla
        sta w_ptr
        jmp @entry
@done:
        jmp cr

; ------------------------------------------------------------
; Interactive input and text
; ------------------------------------------------------------

; kb_get: next character from the console (fd 0).  The console is read a
; line at a time (or a key at a time in raw mode) into kbuf, so key and accept
; behave the same either way.  Returns A = char with carry clear, or carry
; set at end of input.
kb_get:
        lda kbuf_pos
        cmp kbuf_len
        bcc @have
        lda #<kbuf
        sta r0
        lda #>kbuf
        sta r0+1
        lda #254
        sta r1
        lda #0
        sta r1+1
        lda #0                  ; fd 0: standard input
        jsr SYS_READ
        bcs @eof
        lda r1
        ora r1+1
        beq @eof
        lda r1
        sta kbuf_len
        lda #0
        sta kbuf_pos
@have:
        ldy kbuf_pos
        lda kbuf,y
        inc kbuf_pos
        clc
        rts
@eof:
        sec
        rts

key_prim:                       ; key ( -- char )   -1 at end of input
        jsr kb_get
        bcs @eof
        sta TMP0
        lda #0
        sta TMP1
        jmp push_cell
@eof:
        lda #$FF
        sta TMP0
        sta TMP1
        jmp push_cell

accept_prim:                    ; accept ( addr n1 -- n2 )  read a line, n2 chars kept
        jsr need2
        ldy #0
        lda (DSP),y
        sta acc_max
        iny
        lda (DSP),y
        sta acc_max+1
        iny
        lda (DSP),y
        sta acc_ptr
        iny
        lda (DSP),y
        sta acc_ptr+1
        lda #0
        sta acc_cnt
        sta acc_cnt+1
@loop:
        jsr kb_get
        bcc @got
        jmp @eof
@got:
        ldx con_flag
        bne @rawkey
        cmp #10
        bne @n1
        jmp @done
@n1:    cmp #13
        bne @n2
        jmp @cr
@n2:    jsr acc_store
        jmp @loop
@rawkey:                        ; raw console: the kernel does no echo or editing
        cmp #10
        beq @rawnl
        cmp #8
        beq @rawdel
        cmp #32
        bcc @loop               ; other control keys are ignored
        cmp #127
        bcs @loop               ; cursor and function keys are ignored
        sta acc_ch
        jsr acc_store
        bcc @loop               ; line is full: ignore
        lda acc_ch
        jsr SYS_PUTC
        jmp @loop
@rawdel:
        lda acc_cnt
        ora acc_cnt+1
        beq @loop
        lda acc_ptr
        bne @d1
        dec acc_ptr+1
@d1:    dec acc_ptr
        lda acc_cnt
        bne @d2
        dec acc_cnt+1
@d2:    dec acc_cnt
        lda #8
        jsr SYS_PUTC
        jmp @loop
@rawnl:
        lda #10
        jsr SYS_PUTC
        jmp @done
@cr:                            ; CR, or CR LF: swallow the LF
        lda kbuf_pos
        cmp kbuf_len
        bcs @done
        ldy kbuf_pos
        lda kbuf,y
        cmp #10
        bne @done
        inc kbuf_pos
@done:
        jsr drop
        ldy #0
        lda acc_cnt
        sta (DSP),y
        iny
        lda acc_cnt+1
        sta (DSP),y
        rts
@eof:                           ; end of input: -1 if nothing was read, else the partial line
        lda acc_cnt
        ora acc_cnt+1
        bne @done
        jsr drop
        ldy #0
        lda #$FF
        sta (DSP),y
        iny
        sta (DSP),y
        rts

; acc_store: A = character.  Keep it if there is room (carry set), else drop it.
acc_store:
        pha
        lda acc_cnt
        cmp acc_max
        lda acc_cnt+1
        sbc acc_max+1
        bcs @full
        lda acc_ptr
        sta TMP0
        lda acc_ptr+1
        sta TMP1
        ldy #0
        pla
        sta (TMP0),y
        inc acc_ptr
        bne @p
        inc acc_ptr+1
@p:     inc acc_cnt
        bne @s
        inc acc_cnt+1
@s:     sec
        rts
@full:
        pla
        clc
        rts

type_prim:                      ; type ( addr u -- )
        jsr need2
        ldy #0
        lda (DSP),y
        sta ty_cnt
        iny
        lda (DSP),y
        sta ty_cnt+1
        iny
        lda (DSP),y
        sta ty_ptr
        iny
        lda (DSP),y
        sta ty_ptr+1
        lda #4
        jsr drop_bytes
@loop:
        lda ty_cnt
        ora ty_cnt+1
        beq @done
        lda ty_ptr
        sta TMP0
        lda ty_ptr+1
        sta TMP1
        ldy #0
        lda (TMP0),y
        jsr SYS_PUTC
        inc ty_ptr
        bne @a
        inc ty_ptr+1
@a:     lda ty_cnt
        bne @b
        dec ty_cnt+1
@b:     dec ty_cnt
        jmp @loop
@done:  rts

pad_prim:                       ; pad ( -- addr )  128 bytes of scratch space
        lda #<padbuf
        sta TMP0
        lda #>padbuf
        sta TMP1
        jmp push_cell

bl_prim:                        ; bl ( -- 32 )
        lda #32
        sta TMP0
        lda #0
        sta TMP1
        jmp push_cell

char_prim:                      ; char ( "c" -- c )  first character of the next word
        jsr word
        bcs @noname
        lda wordbuf
        sta TMP0
        lda #0
        sta TMP1
        jmp push_cell
@noname:
        lda #<msg_noname
        ldx #>msg_noname
        jmp throw

bchar_comp:                     ; [char] c   compile the character as a literal
        jsr word
        bcs @noname
        lda #<lit
        ldx #>lit
        jsr comma_cfa
        lda wordbuf
        ldx #0
        jmp comma_cfa
@noname:
        lda #<msg_noname
        ldx #>msg_noname
        jmp throw

numq_prim:                      ; number? ( addr u -- n flag )  decimal, optional leading -
        jsr need2
        ldy #0
        lda (DSP),y
        sta TMP2
        iny
        lda (DSP),y
        sta TMP3
        iny
        lda (DSP),y
        sta TMP0
        iny
        lda (DSP),y
        sta TMP1
        lda TMP3
        bne @bad
        lda TMP2
        beq @bad
        cmp #8                  ; at most 7 characters
        bcs @bad
        ldy #0
@cp:    cpy TMP2
        beq @term
        lda (TMP0),y
        sta numbuf,y
        iny
        bne @cp
@term:  lda #0
        sta numbuf,y
        lda numbuf
        cmp #'-'
        bne @plain
        lda TMP2
        cmp #2
        bcc @plain              ; a lone "-" is not a number
        lda #<(numbuf+1)
        ldx #>(numbuf+1)
        jsr parse_dec
        bcs @bad
        sta TMP0
        stx TMP1
        sec
        lda #0
        sbc TMP0
        sta TMP0
        lda #0
        sbc TMP1
        sta TMP1
        jmp @good
@plain:
        lda #<numbuf
        ldx #>numbuf
        jsr parse_dec
        bcs @bad
        sta TMP0
        stx TMP1
@good:
        ldy #2
        lda TMP0
        sta (DSP),y
        iny
        lda TMP1
        sta (DSP),y
        lda #$FF
        bne @flag
@bad:
        ldy #2
        lda #0
        sta (DSP),y
        iny
        sta (DSP),y
@flag:  ldy #0
        sta (DSP),y
        iny
        sta (DSP),y
        rts

; ------------------------------------------------------------
; Console modes and key?
; ------------------------------------------------------------

; set_conmode: A = 0 cooked, 1 raw, 2 raw without the blinking cursor.
; Ignored when standard input is not the console.  Raw mode is released by
; the kernel when the program exits.
set_conmode:
        pha
        jsr SYS_CONMODE
        pla
        bcs @fail
        sta con_flag
        lda #0
        sta kbuf_len            ; drop any half-read line from the old mode
        sta kbuf_pos
        rts
@fail:
        lda #0
        sta con_flag
        rts

conmode_prim:                   ; conmode ( n -- )  0 cooked, 1 raw, 2 raw without cursor
        jsr need1
        ldy #0
        lda (DSP),y
        and #3
        pha
        jsr drop
        pla
        jmp set_conmode

raw_prim:                       ; raw ( -- )  keys arrive one at a time, no echo
        lda #1
        jmp set_conmode

cooked_prim:                    ; cooked ( -- )  line input with echo and editing
        lda #0
        jmp set_conmode

keyq_prim:                      ; key? ( -- flag )  would key return without waiting?
        lda kbuf_pos
        cmp kbuf_len
        bcc @yes                ; characters already buffered
        lda #0                  ; fd 0
        jsr SYS_ISATTY          ; carry set: a file or pipe, reads do not wait
        bcs @yes
        cpx #0
        bne @yes                ; serial line: not supported, report ready
        lda $C6                 ; C64 KERNAL keyboard queue length
        beq @no
@yes:   lda #$FF
        bne @push
@no:    lda #0
@push:  sta TMP0
        sta TMP1
        jmp push_cell

; ------------------------------------------------------------
; RODATA
; ------------------------------------------------------------

.segment "RODATA"

prompt:         .byte "ok ", 0
msg_open_fail:  .byte "forth: cannot open file", 10, 0
msg_unknown:    .byte "?", 0
msg_underflow:  .byte "stack underflow", 10, 0
msg_overflow:   .byte "stack overflow", 10, 0
msg_nullcfa:    .byte "null cfa", 10, 0
msg_compile_only: .byte "compile only", 10, 0
msg_interp_only:  .byte "interpret only", 10, 0
msg_rstack:     .byte "return stack overflow", 10, 0
msg_rsunder:    .byte "return stack underflow", 10, 0
msg_dictfull:   .byte "dictionary full", 10, 0
msg_noquote:    .byte "missing ", $22, 10, 0
msg_unbalanced: .byte "unbalanced control structure", 10, 0
msg_ctl:        .byte "control structure mismatch", 10, 0
msg_divzero:    .byte "division by zero", 10, 0
msg_noname:     .byte "name expected", 10, 0
msg_unfinished: .byte "unfinished definition", 10, 0

str_dotq:       .byte $2E, $22      ; ."
