# FORTH(1) — Breadbin Forth

## NAME

**forth** — a small Forth interpreter for Breadbin

## SYNOPSIS

```
forth [file]
```

## DESCRIPTION

`forth` is an interactive and batch Forth interpreter with 16-bit cells. It reads
source text from *file* if one is named, otherwise from standard input, and
executes it one line at a time. It exits when its input ends.

If standard input is a terminal, `forth` prints the prompt `ok ` before each line it
reads. When reading a file, or when input is redirected or piped, it prints no
prompt.

## INPUT

| Item | Behaviour |
|---|---|
| Case | **Case-sensitive.** All built-in words are lower case. |
| Line endings | LF, CR and CRLF are all accepted. A last line with no newline is still executed. |
| Word length | Up to 31 characters. A longer word is truncated to 31 characters and will normally be reported as unknown. |
| Line length | Up to 254 characters. A longer line is split at the first whitespace after column 224 and continues as a new line. |
| Comments | `\` comments to end of line. `( ... )` comments to the closing `)`, and may span lines. A space must follow `\` and `(`. |
| State across lines | The compile state persists, so a definition may be written over several lines. |

### Numbers

Numbers are 16-bit **decimal** integers. A leading `-` makes a literal negative
(`-5`, `-32768`). There is no hexadecimal input and no `base`. A lone `-` is
the subtraction word.

Cells are untyped. `.` prints a cell as an **unsigned** value, so `-1 .` prints
`65535`. Signed words (`<`, `>`, `/mod`, `/`, `mod`, `negate`) interpret the same
bits as two's complement.

Flags are `0` (false) and `-1` (true, all bits set). `if`, `until` and `while`
treat any non-zero value as true.

## WORDS

Stack effects are written `( before -- after )`, with the top of stack on the right.

### Arithmetic

| Word | Stack effect | Description |
|---|---|---|
| `+` | `( a b -- a+b )` | Add. |
| `-` | `( a b -- a-b )` | Subtract. |
| `*` | `( a b -- a*b )` | Multiply, keeping the low 16 bits. |
| `/mod` | `( n1 n2 -- rem quot )` | Signed division, **floored**: the remainder has the sign of the divisor. |
| `/` | `( n1 n2 -- quot )` | Signed floored quotient. |
| `mod` | `( n1 n2 -- rem )` | Signed floored remainder. |
| `u/mod` | `( u1 u2 -- urem uquot )` | Unsigned division. |
| `um/mod` | `( ud-lo ud-hi u -- urem uquot )` | Unsigned 32-bit by 16-bit division. The quotient must fit in 16 bits. |
| `negate` | `( n -- -n )` | Two's complement. |
| `abs` | `( n -- \|n\| )` | Absolute value. `-32768 abs` stays `-32768`. |
| `1+` `1-` | `( n -- n±1 )` | Add or subtract one. |
| `2*` | `( n -- 2n )` | Shift left one bit. Same word as `cells`. |
| `2/` | `( n -- n/2 )` | Arithmetic shift right: the sign is kept. |
| `min` `max` | `( a b -- x )` | Smaller or larger of two **signed** values. |

Division by zero in any of these words is an error (`division by zero`).

### Logic and comparison

| Word | Stack effect | Description |
|---|---|---|
| `and` `or` `xor` | `( a b -- x )` | Bitwise operations. |
| `invert` | `( x -- ~x )` | Bitwise complement. |
| `=` `<>` | `( a b -- flag )` | Equal, not equal. |
| `<` `>` | `( a b -- flag )` | Signed comparison. |
| `0=` | `( x -- flag )` | True if zero. |
| `0<` `0>` | `( n -- flag )` | True if negative, or if positive (non-zero and not negative). |
| `u<` | `( a b -- flag )` | Unsigned less-than. |

### Stack

| Word | Stack effect |
|---|---|
| `dup` | `( x -- x x )` |
| `drop` | `( x -- )` |
| `swap` | `( a b -- b a )` |
| `over` | `( a b -- a b a )` |
| `rot` | `( a b c -- b c a )` |
| `nip` | `( a b -- b )` |
| `tuck` | `( a b -- b a b )` |
| `2dup` | `( a b -- a b a b )` |
| `?dup` | `( x -- x x \| 0 )`, duplicates only if non-zero |
| `depth` | `( -- n )`, the number of cells on the stack |

### Return stack

| Word | Stack effect | Description |
|---|---|---|
| `>r` | `( x -- ) ( R: -- x )` | Move a cell to the return stack. |
| `r>` | `( -- x ) ( R: x -- )` | Move a cell back. |
| `r@` | `( -- x ) ( R: x -- x )` | Copy the top of the return stack. Same word as `i`. |
| `j` | `( -- n )` | Index of the next outer `do` loop, from inside an inner loop. |
| `unloop` | `( -- )` | Discard the current loop's parameters. Required before `exit` inside a loop. |

Use these in pairs within one definition. A definition's return address and any
`do` loop parameters live on the same stack.

### Memory

| Word | Stack effect | Description |
|---|---|---|
| `@` | `( addr -- x )` | Fetch a 16-bit cell. |
| `!` | `( x addr -- )` | Store a 16-bit cell. |
| `+!` | `( n addr -- )` | Add *n* to the cell at *addr*. |
| `c@` | `( addr -- byte )` | Fetch a byte. Same word as `peek`. |
| `c!` | `( byte addr -- )` | Store a byte. Same word as `poke`. |
| `peek` `poke` | as `c@` `c!` | The original names, kept for compatibility. |
| `2@` | `( addr -- x1 x2 )` | Fetch two cells. *x2* is at *addr*, *x1* at *addr*+2. |
| `2!` | `( x1 x2 addr -- )` | Store two cells, the reverse of `2@`. |
| `fill` | `( addr u char -- )` | Set *u* bytes to *char*. |
| `cmove` | `( src dst u -- )` | Copy *u* bytes from low to high addresses. Overlapping regions with *dst* above *src* are smeared. |
| `move` | `( src dst u -- )` | Copy *u* bytes, correct for overlapping regions. |
| `cells` | `( n -- 2n )` | Size of *n* cells in bytes. |
| `cell+` | `( addr -- addr+2 )` | Address of the next cell. |

The memory-writing words check that the operands are really on the stack before
they write, so an empty stack gives `stack underflow` and not a stray write.

### Dictionary space

| Word | Stack effect | Description |
|---|---|---|
| `here` | `( -- addr )` | Address of the next free dictionary byte. |
| `,` | `( x -- )` | Append a cell at `here`. |
| `c,` | `( char -- )` | Append a byte at `here`. |
| `allot` | `( n -- )` | Advance `here` by *n* bytes. *n* may be negative to give space back. |

These raise `dictionary full` if the result would leave the dictionary.

### Input and output

| Word | Stack effect | Description |
|---|---|---|
| `.` | `( n -- )` | Print *n* as an unsigned decimal followed by a space. |
| `emit` | `( char -- )` | Print one character. |
| `space` | `( -- )` | Print a space. |
| `cr` | `( -- )` | Print a newline. |
| `.s` | `( -- )` | Print every cell on the stack, bottom first, without changing it. |
| `words` | `( -- )` | List the visible words, newest first, then a newline. |
| `."` | `( -- )` | Print the text up to the closing `"`. Works inside a definition and at the prompt. |
| `clock` | `( -- lo hi )` | Seconds since the epoch as a 32-bit value, low cell first, high cell on top. |
| `sleep` | `( ticks -- )` | Sleep for *ticks*, in the units of the Breadbin `SYS_SLEEP` call. |

Within `."`, whitespace directly after `."` is skipped, so the text cannot start
with a space. The string must end on the same line (`missing "` otherwise).

### Interactive input and text

These words read from **standard input** (the keyboard, or a redirected file). They
work whether `forth` is reading its program from a file or from the terminal, so a
program loaded from a file can ask the user questions.

| Word | Stack effect | Description |
|---|---|---|
| `key` | `( -- char )` | Next character from standard input. Returns **-1** at end of input. |
| `accept` | `( addr n1 -- n2 )` | Read one line into *addr*, keeping at most *n1* characters. Returns the number kept, **excluding** the end-of-line character. Extra characters on the line are discarded. Returns **-1** at end of input. |
| `type` | `( addr u -- )` | Print *u* characters starting at *addr*. |
| `pad` | `( -- addr )` | Address of a 128-byte scratch buffer, for use with `accept`. |
| `bl` | `( -- 32 )` | The space character. |
| `char` | `( "c" -- c )` | Character code of the first letter of the next word. Use outside definitions. |
| `[char]` | `( "c" -- )` | Inside a definition, compile the character code of the next word as a literal. |
| `raw` | `( -- )` | Switch the console to **raw mode**: `key` returns each key as it is pressed, with no Enter, no echo and no line editing. |
| `cooked` | `( -- )` | Back to line mode: echo, editing, and a line is delivered only after Enter. |
| `conmode` | `( n -- )` | `0` cooked, `1` raw, `2` raw without the blinking cursor (for a program that draws its own screen). |
| `key?` | `( -- flag )` | True if `key` would return at once instead of waiting. Mainly useful in raw mode. |
| `number?` | `( addr u -- n flag )` | Convert *u* characters at *addr* to a number. *flag* is -1 and *n* is the value on success. On failure *flag* is 0 and *n* is 0. Accepts decimal digits with an optional leading `-`, up to 7 characters. |

`key` returns characters as the console delivers them. In **cooked** mode (the
default) a line ends with 10 and must be finished with Enter before `key` sees it.
In **raw** mode `key` returns each key at once. Return arrives as 10, Delete as 8,
and the cursor and function keys arrive as the codes below.

| Key | Code | Key | Code |
|---|---|---|---|
| Up | 16 | Home | 1 |
| Down | 14 | Clr | 12 |
| Left | 2 | Delete | 8 |
| Right | 6 | Return | 10 |
| F1 F3 F5 F7 | 133 134 135 136 | Ctrl-A to Ctrl-Z | 1 to 26 |

The mode change applies to the console only. If standard input is a file or a pipe,
`raw` and `cooked` have no effect, `key` simply reads the file, and `key?` is always
true. Switching mode discards any half-read line. When `forth` is waiting for a
command at its own prompt the console is always cooked again, and the kernel
returns the console to cooked mode when the program exits.

In raw mode `accept` does its own echo and editing: it echoes the characters,
handles Delete, and ignores cursor and function keys, so it can be used for
text entry in a raw-mode program.

`key?` looks at the C64 KERNAL keyboard queue length (location `$C6`), so it is
specific to a real or emulated C64 console. `accept` and `key` share one buffer, so they can be mixed freely: `key`
takes the next character of the line `accept` has not consumed.

A prompt-and-answer example:

```
: ask-number ( -- n )
  ." Number? "
  pad 20 accept          \ ( count )
  pad swap number?       \ ( n flag )
  0= if drop 0 then ;    \ not a number: use 0

: yes? ( -- flag )
  ." Continue (y/n)? "
  pad 10 accept 0>          \ did the user type anything?
  if pad c@ [char] y = else 0 then ;
```

`accept` takes the whole line, so nothing is left waiting. With `key`, the rest of
the line, including its newline, is still pending after the first character, and
the next `key` returns it (10). Use `accept` for questions, and `key` when you
want to process a line character by character.

To run a program unattended, redirect the input: `forth prog.fs < answers.txt`.

## DEFINING WORDS

### Colon definitions

```
: name  ... ;
```

`:` starts a definition and `;` ends it. A word is hidden from lookup while it
is being defined, so a definition cannot call itself by name. Use `recurse`:

```
: fact  dup 1 > if dup 1 - recurse * then ;
5 fact .          \ 120
```

Redefining a word is allowed. The new definition takes effect for later input,
while earlier definitions keep calling the old one.

### Variables and constants

| Word | Usage | Description |
|---|---|---|
| `variable` | `variable name` | Define *name*, with one cell of storage initialised to 0. *name* pushes its address. |
| `constant` | `n constant name` | Define *name* as the value *n*. *name* pushes the value. |

Both are for use outside definitions (`interpret only` otherwise). A constant is
compiled into definitions as a literal.

An array follows from `allot`:

```
variable table  3 cells allot      \ four cells in a row
10 table !   20 table cell+ !
table 2@ . .                       \ prints 10 20
```

### Immediate words

`immediate` marks the most recently defined word so that it runs while a
definition is being compiled instead of being compiled into it. Use it directly
after the closing `;`.

```
: show  ." compiling" cr ;  immediate
: demo  show 9 . ;         \ prints "compiling" while demo is defined
demo                       \ prints 9
```

## CONTROL STRUCTURES

These words are **compile-only**: using one outside a definition gives
`compile only`. They may be nested.

| Structure | Behaviour |
|---|---|
| `flag if ... then` | Run the body if *flag* is non-zero. |
| `flag if ... else ... then` | Choose between two bodies. |
| `begin ... flag until` | Repeat until *flag* is non-zero. |
| `begin ... flag while ... repeat` | Repeat the body while *flag* is non-zero. |
| `limit start do ... loop` | Count *start* up by 1. Stops when the index reaches *limit*, so the body always runs at least once and `5 5 do` loops 65536 times. |
| `limit start do ... n +loop` | Add *n* each pass. Stops when the index crosses the boundary between *limit*−1 and *limit*. *n* may be negative. |
| `i` | The innermost `do` loop index. Valid only inside the loop's own definition. |
| `j` | The next outer loop's index, inside a nested `do` loop. |
| `exit` | Leave the current definition at once. Inside a `do` loop, write `unloop exit`. |
| `recurse` | Call the definition being compiled. |

`;` checks that every control structure was closed. A definition with a stray
`if` or `begin` gives `unbalanced control structure`, and one with a stray
`then`, `else`, `repeat`, `until` or `loop` gives `control structure mismatch`.

## ERRORS

When an error occurs `forth` prints a message, empties both stacks, abandons any
definition in progress, **discards the rest of the current line**, and carries
on with the next line. When reading a file, loading does not stop.

An unknown word is reported as `?word`.

| Message | Meaning |
|---|---|
| `?word` | *word* is not defined and is not a number. |
| `stack underflow` | A word needed more cells than the stack held. |
| `stack overflow` | The data stack is full. |
| `return stack overflow` | Calls or loops nested too deeply, for example runaway recursion. |
| `return stack underflow` | `r>` or an exit with nothing on the return stack. |
| `division by zero` | The divisor of a division word was 0. |
| `compile only` | A control-structure word was used outside a definition. |
| `interpret only` | `variable` or `constant` was used inside a definition. |
| `unbalanced control structure` | `;` was reached with an unfinished `if`, `begin` or `do`. |
| `control structure mismatch` | A closing word had nothing to close. |
| `dictionary full` | No room left to compile, `,` or `allot`. |
| `unfinished definition` | Input ended while a definition was still open. The half-built word is discarded. |
| `name expected` | `:`, `variable` or `constant` was not followed by a name. |
| `missing "` | A `."` string had no closing quote on its line. |
| `null cfa` | Internal error: a word with no code was executed. |

Because the rest of the line is discarded, the remaining lines of a multi-line
definition run in interpret mode after an error inside it. Expect further
errors, usually `compile only` or `?word`, until the definition's `;`.

## LIMITS

| Resource | Size |
|---|---|
| Dictionary | 8192 bytes, shared by built-in words and your definitions. While compiling, a definition is abandoned (`dictionary full`) once less than about 512 bytes remain. |
| Data stack | 256 bytes, which is 128 cells. The bottom 16 bytes are a guard zone, so 120 cells are usable. |
| Return stack | 256 bytes, which is 128 cells. A call uses one cell, a `do` loop two, and `>r` one. |
| Input line | 254 characters. |
| Word name | 31 characters. |
| Console line (`key`, `accept`) | 254 characters read at a time. |
| `pad` | 128 bytes. |

The program itself is about 8.3 KB of code and text, plus about 9.7 KB of working
storage (the dictionary, stacks and buffers).

The data stack is checked before every primitive runs. This costs about a quarter
of the speed of a tight loop. Assemble with `STACK_CHECK = 0` to remove the check.

## EXAMPLES

A multi-line definition:

```
: square
  dup * ;

5 square .          \ 25
```

A counted loop:

```
: countdown  0 swap do i . -1 +loop ;   \ 5 countdown prints 5 4 3 2 1 0
```

Floored division:

```
-7 2 /mod . .       \ prints 65532 1  (quotient -4 shown unsigned, remainder 1)
```

Counter variable:

```
variable n
: bump  1 n +! ;
bump bump bump  n @ .       \ 3
```

Running a file:

```
forth program.fs
```

## DIFFERENCES FROM STANDARD FORTH

* Names are case-sensitive and lower case.
* `.` prints unsigned and follows the number with a space.
* `/mod` is floored.
* A definition is hidden until `;`, so it must use `recurse` to call itself.
* Numbers are decimal only. There is no `base`, `hex` or `decimal`.
* Not provided: `create`, `does>`, `execute`, `'`, `leave`, `?do`, `again`,
  `bye`.
* An error discards the rest of the line, not the whole input, and a file load
  continues after an error.
* A definition still open at the end of a file is reported (`unfinished definition`) and discarded.

## EXIT STATUS

`forth` exits with status 0 when its input ends. If *file* cannot be opened, the
error is reported by the system and `forth` exits at once.

## FILES

`forth.s` is the 6502 assembly source, and `breadbin.inc` provides the system
call interface it uses.

## INTERNALS

For people modifying the interpreter.

* **Threading:** definitions are lists of cells. Each cell is either the address
  of a machine-code primitive, or an address inside the dictionary, which is
  entered as a colon definition. The inner loop is `next`.
* **Header:** `[link:2][flags|length:1][name][CFA:2]`, followed by the word's
  body. The high bits of the length byte are flags: `$80` immediate, `$40`
  hidden, `$20` compile-only. The low five bits are the name length.
* **CFA values:** a primitive stores its machine-code address. A colon
  definition stores `$FFFF`, a variable `$FFFE`, and a constant `$FFFD`.
* **Zero page:** `$23` IP, `$25` HERE, `$27` data stack pointer, `$29` return
  stack pointer, `$2B`–`$2F` temporaries. All of these lie in `$23`–`$2F`, the
  range `breadbin.inc` reserves for programs.
* **Errors:** `throw` takes a message in A/X, restores the hardware stack to
  its level at the start of the current line, and resumes the outer
  interpreter. Any primitive may call it.
* **Registration:** `REGW "name", label` adds a built-in word.
  `REGW_IMM` adds an immediate word, and `REGW_CIMM` an immediate compile-only
  one.
* **System dependencies:** `SYS_CONMODE` (0 cooked, 1 raw, 2 raw without cursor),
  `SYS_ISATTY` reports a non-terminal with carry set,
  `parse_dec` is used for unsigned digits only, and `SYS_PRINTDEC` prints
  unsigned.

## SEE ALSO

*Forth-83* and *Forth-2012* for the standard definitions of the words listed
here.
