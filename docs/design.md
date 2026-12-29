# Design

## The question

Perl calls `$SIG{__WARN__}` with a text and a line. The text sometimes has the name of a variable, but not for
`$user->{plan}`, for what a sub has returned, or when there are two candidates. Everything that is missing is known at this
moment: the op that has warned is still running, and its operands are still on the stack.

So nothing is added to the program. All the work is done when there is a warning.

## Which op, and which values

To call the handler, perl saves `PL_op` on its savestack, and gives the handler a stack of arguments of its own.
`Pinpoint.xs` reads both:

- The op is the last `SAVEt_OP` on the savestack. Subs that the handler calls do not save another one.
- The operands are at the top of the stack before the one of the handler (`PERLSI_WARNHOOK`).

For an operator with two operands these are its left and its right one. Some ops look like one and are not: on the left of
`$hash{$key}` is a hash, and on the left of `(1, 2) x 3` a list.

Perl does not mind when `$sum` is undefined in `$sum += 1`, so only the right one counts there. For `isn't numeric`, perl has to
give the same message for a copy of the value.

The values are copied without their magic, as reading a tied variable again would run its code again.

## One op for many operators

Perl makes a single `multiconcat` of `"$x and $y"`, `$x . '-' . $y` and `$x .= $y . $z`. It has all of its arguments on
the stack, and the constant text between them in the op. It does not tell where in the source they are.

`Concatenation.pm` takes the source apart in the same way, into arguments and constants. Then it compares: there have to be
as many, and the constants have to be the same. When they are not, as for something in a string that it does not
understand, there is no answer.

What a tied variable returns is not known before its turn. So when there is one, and another argument is undefined, it is not
certain which one the message is about, and there is no answer.

## From an op to the source

`B::SourceMap` records the operators while perl compiles, each with the address of its op. This is only looked at when there
is a warning. As the recording has to stop for this, it does not happen while perl is compiling a file.

An address can be used again after its op is gone. So the name of the op, and the file of the message, have to be the same too.

## What must not happen

- A wrong place. All that is not certain gives no answer.
- A lost message. Whatever fails in the handler, the message of perl comes out.
- A changed program. `$@`, `$!` and `$1` are as before, and `$SIG{__DIE__}` is not called.
