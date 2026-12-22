: / /mod nip ;
: mod /mod drop ;

: jiffies 161 peek 256 * 162 peek + 160 peek ;
: total-secs jiffies 60 um/mod nip ;

: seconds total-secs 60 mod ;
: minutes total-secs 60 / 60 mod ;
: hours   total-secs 3600 / 24 mod ;

: .2digits 10 /mod 48 + emit 48 + emit ;

: .time hours .2digits 58 emit minutes .2digits 58 emit seconds .2digits cr ;

: wait-sec seconds 60 0 do dup seconds - dup * 0 + drop loop drop ;

: watch-clock 10 0 do .time 500 0 do 10 0 do loop loop loop ;

.time watch-clock
