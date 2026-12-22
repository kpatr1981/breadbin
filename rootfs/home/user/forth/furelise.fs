\ furelise.fs - a two-voice tune on the SID: the theme of Fur Elise (Beethoven)
\
\   forth furelise.fs        load the program
\   play                     play the tune (right hand: voice 1, left hand: voice 2)
\   sid-off                  silence the SID (if you interrupted the tune)
\
\ Settings you may want to change are marked  <== TUNE ME.
\ Voice 3 is left alone: the Breadbin console uses it for the bell.
\ Numbers are decimal (this Forth has no hex input), so the SID registers
\ are written as decimal addresses, e.g. $D400 = 54272.

\ ------------------------------------------------------------------
\  Timing
\ ------------------------------------------------------------------
\ The shortest note in the score is a sixteenth.  "unit" is how many
\ sleep ticks one sixteenth lasts.  If sleep counts 1/60 second ticks,
\ 7 gives roughly 128 beats per minute for a quarter note.

variable unit   7 unit !                           \ <== TUNE ME (bigger = slower)

\ ------------------------------------------------------------------
\  Note frequencies
\ ------------------------------------------------------------------
\ SID frequency register = Hz * 2^24 / clock.  The tables hold the twelve
\ notes C5..B5; other octaves are made by halving or doubling.

variable ptab   here ptab !                        \ PAL machines
8910 , 9440 , 10001 , 10596 , 11226 , 11894 ,
12601 , 13350 , 14144 , 14985 , 15876 , 16820 ,

variable ntab   here ntab !                        \ NTSC machines
8584 , 9094 , 9635 , 10208 , 10815 , 11458 ,
12139 , 12861 , 13626 , 14436 , 15294 , 16204 ,

variable tbl
: pal   ptab @ tbl ! ;
: ntsc  ntab @ tbl ! ;
pal                                                \ <== TUNE ME: say  ntsc  on an NTSC machine

: shr1 ( u -- u/2 )  2 u/mod nip ;

\ MIDI note number (60 = middle C) to SID frequency register value
: freq ( midi -- reg )
  12 /mod                          \ ( semitone octave )
  swap cells tbl @ + @ swap        \ ( base octave )
  6 -                              \ ( base k )   k = octaves above C5..B5
  begin dup 0< while 1+ swap shr1 swap repeat
  begin dup 0> while 1- swap 2* swap repeat
  drop ;

\ ------------------------------------------------------------------
\  The SID
\ ------------------------------------------------------------------
\ Each voice has 7 registers starting at 54272 + 7*voice:
\   +0 +1 frequency   +2 +3 pulse width   +4 control   +5 attack/decay   +6 sustain/release

: vreg ( voice offset -- addr )  swap 7 * + 54272 + ;

variable waves 2 cells allot                       \ waveform bits for voices 0..2

: gate-off ( v -- )  dup cells waves + @ swap 4 vreg c! ;
: gate-on  ( v -- )  dup cells waves + @ 1 or swap 4 vreg c! ;

: setfreq ( reg v -- )
  >r 256 u/mod                     \ ( lo hi )
  r@ 1 vreg c!
  r> 0 vreg c! ;

: sid-off ( -- )  0 gate-off 1 gate-off ;

: sid-init ( -- )
  15 54296 c!                      \ master volume 15
  \ voice 1, right hand: pulse wave, a quick decay like a struck string
  64 waves !                       \ pulse
  0 0 2 vreg c!   8 0 3 vreg c!    \ pulse width 50%
  9 0 5 vreg c!                    \ attack 0, decay 9
  9 0 6 vreg c!                    \ sustain 0, release 9
  \ voice 2, left hand: triangle wave, a softer, longer note
  16 waves cell+ !                 \ triangle
  24 1 5 vreg c!                   \ attack 1, decay 8
  104 1 6 vreg c!                  \ sustain 6, release 8
  sid-off ;

\ start a note on voice v (midi 0 is a rest)
: play-note ( midi v -- )
  >r
  dup 0= if
    drop r> gate-off exit
  then
  freq r@ setfreq
  r@ gate-off r> gate-on ;

\ ------------------------------------------------------------------
\  Writing a score
\ ------------------------------------------------------------------
\ A score is a list of events: note, then duration in sixteenths.
\ A note of 0 is a rest.  An event of duration 0 ends the score.

: ev ( midi sixteenths -- )  swap , , ;
: n16 ( midi -- )  1 ev ;                          \ sixteenth
: n8  ( midi -- )  2 ev ;                          \ eighth
: n8. ( midi -- )  3 ev ;                          \ dotted eighth

 0 constant r                                      \ rest
40 constant e2     45 constant a2     52 constant e3
56 constant g#3    57 constant a3     60 constant c4
64 constant e4     68 constant g#4    69 constant a4
71 constant b4     72 constant c5     74 constant d5
75 constant d#5    76 constant e5

\ ---- right hand ----
variable rh   here rh !
e5 n16  d#5 n16                                    \ pick-up
e5 n16  d#5 n16  e5 n16  b4 n16  d5 n16  c5 n16
a4 n8   r n16   c4 n16  e4 n16  a4 n16
b4 n8   r n16   e4 n16  g#4 n16 b4 n16
c5 n8   r n16   e4 n16  e5 n16  d#5 n16
e5 n16  d#5 n16 e5 n16  b4 n16  d5 n16  c5 n16
a4 n8   r n16   c4 n16  e4 n16  a4 n16
b4 n8   r n16   e4 n16  c5 n16  b4 n16
a4 n8.  r n8.
0 0 ev

\ ---- left hand ----
variable lh   here lh !
r 8 ev
a2 n16  e3 n16  a3 n16  r 3 ev
e2 n16  e3 n16  g#3 n16 r 3 ev
a2 n16  e3 n16  a3 n16  r 3 ev
r 6 ev
a2 n16  e3 n16  a3 n16  r 3 ev
e2 n16  e3 n16  g#3 n16 r 3 ev
a2 n8.  r n8.
0 0 ev

\ ------------------------------------------------------------------
\  The player
\ ------------------------------------------------------------------
\ Each voice keeps a pointer to its next event (vp) and the time, in
\ ticks, at which that event is due (vt).  The player sleeps until the
\ earliest due time, so the two voices can never drift apart.

variable vp 1 cells allot
variable vt 1 cells allot
variable now
variable active
variable cv
variable cp

: umin ( a b -- smaller )  2dup u< if drop else nip then ;

: due? ( v -- flag )  cells vt + @ now @ swap u< 0= ;

: do-voice ( v -- )
  cv !
  begin cv @ due? while
    cv @ cells vp + @ cp !
    cp @ cell+ @ dup 0= if
      drop                                         \ end of this voice's score
      65535 cv @ cells vt + !
      -1 active +!
      cv @ gate-off
    else
      cp @ @ cv @ play-note
      unit @ *                                     \ duration in ticks
      cv @ cells vt + dup @ rot + swap !           \ next due time
      cp @ 4 + cv @ cells vp + !                   \ next event
    then
  repeat ;

: play ( -- )
  sid-init
  0 now !   2 active !
  rh @ 0 cells vp + !   lh @ 1 cells vp + !
  0 0 cells vt + !    0 1 cells vt + !
  begin
    0 do-voice  1 do-voice
    active @ 0>
  while
    0 cells vt + @  1 cells vt + @ umin
    now @ -                                        \ ticks until the next event
    dup sleep now +!
  repeat
  60 sleep                                         \ let the last notes die away
  sid-off ;

cr ." furelise loaded, now playing." cr
play

