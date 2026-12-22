\ regress.fs - self-checking regression tests for Breadbin Forth
\
\ Run:   forth regress.fs
\ A clean run ends with the line   ALL TESTS PASSED
\
\ Every test is ONE line ending in "check".  An error discards the rest of
\ its line, so a broken test can never hide the tests that follow it.  The
\ final report also requires an exact number of passes, so a line that was
\ aborted (and therefore never reached "check") is reported as a failure.

variable passes
variable fails
variable testno
: check ( actual expected -- )
  1 testno +!
  = if 1 passes +! else 1 fails +! ." FAIL #" testno @ . then ;

12345                                    \ stack canary, verified at the end

cr ." arithmetic "
1 2 + 3 check
5 3 - 2 check
3 5 - -2 check
6 7 * 42 check
65535 1 + 0 check
0 1 - -1 check
300 300 * 24464 check
7 -3 * -21 check
-32768 -32768 + 0 check

cr ." division "
7 2 /mod 3 check 1 check
-7 2 /mod -4 check 1 check
7 -2 /mod -4 check -1 check
-7 -2 /mod 3 check -1 check
-6 3 /mod -2 check 0 check
0 5 /mod 0 check 0 check
7 2 / 3 check
-7 2 / -4 check
7 2 mod 1 check
-7 2 mod 1 check
7 -2 mod -1 check
-32768 1 /mod -32768 check 0 check
32767 -1 / -32767 check
65535 10 u/mod 6553 check 5 check
7 2 u/mod 3 check 1 check
0 1 40000 um/mod 1 check 25536 check
100 0 7 um/mod 14 check 2 check
0 49999 50000 um/mod -2 check 34464 check

cr ." logic "
12 10 and 8 check
12 10 or 14 check
12 10 xor 6 check
0 invert -1 check
-1 invert 0 check
5 negate -5 check
-5 negate 5 check
0 negate 0 check
-32768 negate -32768 check

cr ." comparison "
3 3 = -1 check
3 4 = 0 check
3 4 <> -1 check
3 3 <> 0 check
2 3 < -1 check
3 2 < 0 check
3 3 < 0 check
3 2 > -1 check
2 3 > 0 check
-1 1 < -1 check
1 -1 > -1 check
-32768 32767 < -1 check
32767 -32768 > -1 check
0 0= -1 check
7 0= 0 check

cr ." stack "
5 dup + 10 check
1 2 drop 1 check
1 2 swap 1 check 2 check
1 2 over 1 check 2 check 1 check
1 2 3 rot 1 check 3 check 2 check
1 2 nip 2 check
1 2 tuck 2 check 1 check 2 check
1 2 2dup 2 check 1 check 2 check 1 check

cr ." return-stack "
: rs1 5 >r r@ r> + ;
rs1 10 check
: rs2 1 2 >r >r r> r> ;
rs2 2 check 1 check
: rs3 3 >r 4 r> ;
rs3 3 check 4 check

cr ." memory "
variable a
3 a !
a @ 3 check
10 a +!
a @ 13 check
-3 a +!
a @ 10 check
1234 a !
a c@ 210 check
a 1 + c@ 4 check
7 a c!
a @ 1031 check
-1 a !
a @ -1 check
0 a !  255 a c!
a @ 255 check
a 1 + c@ 0 check
variable tbl 3 cells allot
10 tbl !   20 tbl cell+ !   30 tbl 2 cells + !   40 tbl 3 cells + !
tbl @ 10 check
tbl cell+ @ 20 check
tbl 2 cells + @ 30 check
tbl 3 cells + @ 40 check
tbl 2@ 10 check 20 check
7 8 tbl 2 cells + 2!
tbl 2 cells + @ 8 check
tbl 3 cells + @ 7 check
3 cells 6 check
5 cell+ 7 check
variable buf 7 cells allot
: seed 5 0 do i 1 + buf i + c! loop ;
: b@ ( i -- byte ) buf + c@ ;
seed
0 b@ 1 check
4 b@ 5 check
buf 12 255 fill
buf @ -1 check
buf 4 0 fill
buf @ 0 check
buf 4 + @ -1 check
seed buf buf 1 + 4 move
0 b@ 1 check 1 b@ 1 check 2 b@ 2 check 3 b@ 3 check 4 b@ 4 check
seed buf 1 + buf 4 move
0 b@ 2 check 1 b@ 3 check 2 b@ 4 check 3 b@ 5 check 4 b@ 5 check
seed buf buf 1 + 4 cmove
0 b@ 1 check 1 b@ 1 check 2 b@ 1 check 3 b@ 1 check 4 b@ 1 check
seed buf buf 8 + 5 cmove
8 b@ 1 check 12 b@ 5 check
buf 8 + buf 0 move
0 b@ 1 check
here 123 , @ 123 check
here 5 , 6 , here swap - 4 check
here 65 c, 66 c, here swap - 2 check
here 1 - c@ 66 check
here 10 allot here swap - 10 check
here -2 allot here swap - -2 check

cr ." defining "
: foo 1 ;
: foo foo 1 + ;
foo 2 check
10 constant ten
ten 10 check
: usesten ten ten + ;
usesten 20 check
: oldten ten ;
99 constant ten
oldten 10 check
ten 99 check
variable v1
0 v1 !
: incv 1 v1 +! ;
incv incv incv
v1 @ 3 check
: fact dup 1 > if dup 1 - recurse * then ;
5 fact 120 check
1 fact 1 check
: fib dup 2 < if else dup 1 - recurse swap 2 - recurse + then ;
10 fib 55 check
variable seen
0 seen !
: mark 1 seen ! ; immediate
: usemark mark ;
seen @ 1 check
0 seen !
usemark
seen @ 0 check

cr ." syntax "
-5 5 + 0 check
-32768 32768 = -1 check
65535 -1 = -1 check
( inline comment ) 1 1 + 2 check
1 2 + 3 check \ trailing comment 99 99
( this comment
  spans lines ) 1 1 + 2 check
: ml
  1
  2 +
  ;
ml 3 check
: ml2 ( a b -- sum )  + ;
2 3 ml2 5 check

cr ." loops "
: lp1 0 10 0 do i + loop ;
lp1 45 check
: lp2 0 10 0 do i + 3 +loop ;
lp2 18 check
: lp3 0 0 5 do i + -1 +loop ;
lp3 15 check
: lp4 0 3 0 do 4 0 do 1 + loop loop ;
lp4 12 check
: lp5 0 begin dup 5 < while 1 + repeat ;
lp5 5 check
: lp6 0 begin 1 + dup 4 = until ;
lp6 4 check
: lp7 0 1 0 do 10 + loop ;
lp7 10 check
: lp8 0 3 0 do i 2 * + loop ;
lp8 6 check

cr ." conditionals "
: t-if 1 if 11 then ;
t-if 11 check
: t-else 0 if 11 else 22 then ;
t-else 22 check
: t-nz 5 if 1 else 2 then ;
t-nz 1 check
: sgn dup 0= if drop 0 else dup 0 < if drop -1 else drop 1 then then ;
5 sgn 1 check
-5 sgn -1 check
0 sgn 0 check
: t-nest 3 0 do i 0= if 100 else i 1 = if 200 else 300 then then loop ;
t-nest 300 check 200 check 100 check

cr ." system "
clock swap drop 0= 0 check
1 sleep

cr ." extras "
5 1+ 6 check
5 1- 4 check
0 1- -1 check
65535 1+ 0 check
5 2* 10 check
-5 2* -10 check
10 2/ 5 check
-10 2/ -5 check
-1 2/ -1 check
7 2/ 3 check
-7 abs 7 check
7 abs 7 check
-32768 abs -32768 check
3 5 min 3 check
5 3 min 3 check
-3 2 min -3 check
3 5 max 5 check
5 3 max 5 check
-3 2 max 2 check
1 2 u< -1 check
2 1 u< 0 check
1 1 u< 0 check
-1 1 u< 0 check
1 -1 u< -1 check
-1 0< -1 check
0 0< 0 check
5 0< 0 check
5 0> -1 check
0 0> 0 check
-5 0> 0 check
0 ?dup 0 check
7 ?dup 7 check 7 check
depth 1 check
1 2 3 depth 4 check drop drop drop
: ex1 1 exit 2 ;
ex1 1 check
: jt 0 3 0 do 2 0 do j 10 * i + + loop loop ;
jt 63 check
: ul 0 5 0 do i 3 = if unloop exit then i + loop ;
ul 3 check

cr ." text "
char A 65 check
char z 122 check
: ch1 [char] B [char] C ;
ch1 67 check 66 check
bl 32 check
pad pad = -1 check
here 49 c, 50 c, 51 c, 3 number? -1 check 123 check
here 45 c, 52 c, 50 c, 3 number? -1 check -42 check
here 48 c, 1 number? -1 check 0 check
here 54 c, 53 c, 53 c, 51 c, 53 c, 5 number? -1 check -1 check
here 97 c, 1 number? 0 check drop
here 45 c, 1 number? 0 check drop
here 0 number? 0 check drop
: digits 8 0 do 49 c, loop ;
here digits 8 number? 0 check drop

cr ." output "
65 emit 66 emit 67 emit space 1 . 2 . cr
." quoted text" cr
1 2 3 .s cr drop drop drop
here 72 c, 105 c, 2 type cr

12345 check

: report
  cr passes @ . ." passed, " fails @ . ." failed" cr
  fails @ 0= passes @ 228 = and
  if ." ALL TESTS PASSED" else ." SOME TESTS FAILED" then cr ;
report
