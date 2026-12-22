\ test_raw.fs - raw-mode keyboard words.  INTERACTIVE: run it on the console
\       forth test_raw.fs
\ and press the keys it asks for.  Ends with ALL TESTS PASSED.
variable passes
variable fails
variable testno
: check ( actual expected -- )
  1 testno +!
  = if 1 passes +! else 1 fails +! ." FAIL #" testno @ . then ;

raw
." press the a key: " key dup emit 97 check cr
: anykey  begin key? until key drop ;
." press any key: " anykey cr
." type  h i BACKSPACE o RETURN : " pad 10 accept 2 check
pad c@ 104 check
pad 1 + c@ 111 check
." type  a b c RETURN (only 2 are kept): " pad 2 accept 2 check
cooked
." type  x y z RETURN (cooked mode): " pad 10 accept 3 check
2 conmode ." mode 2 accepted" cr
cooked

: report
  cr passes @ . ." passed, " fails @ . ." failed" cr
  fails @ 0= passes @ 6 = and
  if ." ALL TESTS PASSED" else ." SOME TESTS FAILED" then cr ;
report
