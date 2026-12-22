\ clock-v3.fs
\ Displays Breadbin OS system time (HH:MM:SS) using SYS_CLOCK and SYS_SLEEP

( Helper arithmetic words built from /mod )
: /   ( n1 n2 -- quot ) /mod nip ;
: mod ( n1 n2 -- rem )  /mod drop ;

( Print a 2-digit zero-padded number 00..59 )
: .2d ( n -- )
  10 /mod 48 + emit
  48 + emit ;

( Extract current seconds, minutes, and hours from 32-bit Unix timestamp )
: seconds ( -- s )
  clock 60 um/mod drop ;

: minutes ( -- m )
  clock 60 um/mod nip 60 mod ;

: hours ( -- h )
  clock 60 um/mod nip
  60 / 24 mod ;

( Format and print current time as HH:MM:SS )
: .time ( -- )
  hours .2d 58 emit
  minutes .2d 58 emit
  seconds .2d ;

( Wait cooperatively until the next second tick )
: wait-tick ( -- )
  seconds
  begin
    10 sleep
    dup seconds <>
  until
  drop ;

( Print live ticking clock for N seconds )
: watch-clock ( n -- )
  0 do
    wait-tick
    .time cr
  loop ;

." Current Breadbin time: " .time cr
." Ticking for 5 seconds:" cr
5 watch-clock
