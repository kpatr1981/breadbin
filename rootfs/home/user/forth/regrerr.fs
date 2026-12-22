\ regress_errors.fs - error handling.  Compare the output with regress_errors.expected
5 0 /mod
1 .
5 0 /
2 .
5 0 mod
3 .
5 0 u/mod
4 .
1 0 0 um/mod
5 .
: d1 5 0 /mod ; : d2 d1 d1 ; d2
6 .
: g 1 recurse ; g
7 .
: h recurse ; h
8 .
r> .
9 .
: u1 drop drop ; u1
10 .
drop
11 .
constant orphan
12 .
variable
13 .
: tst tst ;
14 .
then
15 .
: bad if ;
16 .
: bad2 then ;
17 .
: bad3 begin ;
18 .
if
19 .
foo
20 .
DUP
21 .
: w ." abc
22 .
5 !
23 .
1 fill
24 .
30000 allot
25 .
-30000 allot
26 .
1 2 3 + + .
27 .
: iv variable ; immediate
: bad5 iv ;
28 .
: q 130 0 do 1 loop ; q
29 .
