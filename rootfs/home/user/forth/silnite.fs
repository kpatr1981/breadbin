( SID Voice 1 )
: sidinit 15 54296 poke ( master ) 17 54277 poke ( attack decay ) 240 54278 poke ( sustain release ) ;
: saw 33 54276 poke ;
: tri 17 54276 poke ;
: pul 65 54276 poke ;
: attack 54277 poke ;
: sustain 54278 poke ;

: closev1 0 54276 poke ;
: closevol  0 54296 poke ;

: PR dup ." " . ." " ;
: LF 0 211 poke ;

( high lo duration -- )
: play PR 54272 poke PR 54273 poke PR sleep LF ;

( note durations quarter, half. eight )
: q 30 ;
: h 60 ;
: e 15 ;
: s 6  ;
: t 3  ;


( Note  HI  Low )
( PAL)
( : a3  14  162 ; )
( : a3+ 15  129 ; )
( : b3  16  109 ; )
( : c4  17  103 ; )
( : c4+ 18  112 ; )
( : d4  19  137 ; )
( : d4+ 20  178 ; )
( : e4  21  237 ; )
( : f4  23  59  ; )
( : f4+ 24  156 ; )
( : g4  26  19  ; )
( : g4+ 27  160 ; )
( : a4  28  49  ; )
( : a4+ 29  223 ; )
( : b4  31  165 ; )
( : c5  33  135 ; )
( : c5+ 35  134 ; )
( : d5  37  162 ; )
( : d5+ 39  223 ; )
( : e5  42  62  ; )
( : f5  44  193 ; )
( : f5+ 47  107 ; )
( : g5  50  60  ; )
( : g5+ 53  57  ; )
( : a5  56  99  ; )
( : a5+ 59  190 ; )
( : b5  63  75  ; )
( : c6  67  15  ; )
( NTSC )
: a3   14  25  ;
: a3+  14  240 ;
: b3   15  211 ;
: c4   16  196 ;
: c4+  17  195 ;
: d4   18  209 ;
: d4+  19  240 ;
: e4   21  31  ;
: f4   22  97  ;
: f4+  23  182 ;
: g4   25  30  ;
: g4+  26  157 ;
: a4   28  50  ;
: a4+  29  223 ;
: b4   31  166 ;
: c5   33  136 ;
: c5+  35  134 ;
: d5   37  163 ;
: d5+  39  224 ;
: e5   42  63  ;
: f5   44  194 ;
: f5+  47  107 ;
: g5   50  61  ;
: g5+  53  58  ;
: a5   56  100 ;
: a5+  59  190 ;
: b5   63  76  ;
: c6   67  15  ;
: r0   0   0   ;

sidinit
tri

( Si-lent night, ho-ly night: G4 – A4 – G4 – E4, G4 – A4 – G4 – E4 )
q g4 play
q a4 play
q g4 play
q e4 play
s r0 play
q g4 play
q a4 play
q g4 play
q e4 play
s r0 play
( All is calm, all is bright: D5 – D5 – B4, C5 – C5 – G4 )
q d5 play
s r0 play
q d5 play
q b4 play
s r0 play
q c5 play
s r0 play
q c5 play
s r0 play
q g4 play
s r0 play
( Round yon vir-gin mo-ther and child: A4 – A4 – C5 – B4 – A4 – G4 – A4 – G4 – E4 )
q a4 play
s r0 play
q a4 play
q c5 play
q b4 play
q a4 play
q g4 play
q a4 play
q g4 play
q e4 play

( Ho-ly in-fant so ten-der and mild: A4 – A4 – C5 – B4 – A4 – G4 – A4 – G4 – E4 )
q a4 play
s r0 play
q a4 play
q c5 play
q b4 play
q a4 play
q g4 play
q a4 play
q g4 play
q e4 play

( Sleep in hea-ven-ly peace: D5 – D5 – F5 – D5 – B4, C5 – E5 )
q d5 play
s r0 play
q d5 play
q f5 play
q d5 play
q b4 play
q c5 play
q e5 play

( Sleep in hea-ven-ly peace: C5 – G4 – E4, G4 – F4 – D4 – C4 )
q c5 play
s r0 play
q g4 play
q e4 play
q g4 play
q f4 play
q d4 play
q c4 play


closevol
closevol

