[![Actions Status](https://github.com/kfly8/Devel-Pinpoint/actions/workflows/test.yml/badge.svg?branch=main)](https://github.com/kfly8/Devel-Pinpoint/actions?workflow=test) [![MetaCPAN Release](https://badge.fury.io/pl/Devel-Pinpoint.svg)](https://metacpan.org/release/Devel-Pinpoint)
# NAME

Devel::Pinpoint - Point at the value that a warning or an error is about

# SYNOPSIS

```
# Point into app.pl
perl -MDevel::Pinpoint app.pl

# And into the modules in lib
perl -Ilib -MDevel::Pinpoint=lib app.pl

# While testing
PERL5OPT=-MDevel::Pinpoint=lib prove -l

# With the warnings of Perl, too
perl -MDevel::Pinpoint=:original app.pl
```

# DESCRIPTION

A message of Perl has a line, but often does not tell which value of it was wrong:

```
Use of uninitialized value in concatenation (.) or string at eg/order.pl line 7.
Argument "3 pieces" isn't numeric in multiplication (*) at eg/order.pl line 8.
Can't call method "city" on an undefined value at eg/order.pl line 9.
```

Devel::Pinpoint points at the value instead:

```perl
at eg/order.pl line 7.
  7 | say "Hello $user->{name}, your plan is $user->{plan}.";
    |                                        ^^^^^^^^^^^^^ undef
at eg/order.pl line 8.
  8 | my $total = $order->{price} * $order->{count};
    |                               ^^^^^^^^^^^^^^^ "3 pieces" is not numeric
Can't call method "city" on an undefined value at eg/order.pl line 9.
  9 | say 'Ship to ', $user->{address}->city;
    |                 ^^^^^^^^^^^^^^^^ undef
```

The program itself stays the same, and runs as fast as before. When the place is not certain, the warning is the one of Perl.

An error keeps its text, as a program can look at it in `$@`. So does a warning that a handler in `$SIG{__WARN__}` from before
gets.

## With the warnings of Perl

The option `:original` prints the warning of Perl, too:

```perl
Use of uninitialized value in concatenation (.) or string at eg/order.pl line 7.
  7 | say "Hello $user->{name}, your plan is $user->{plan}.";
    |                                        ^^^^^^^^^^^^^ undef
```

It goes together with directories, as in `-MDevel::Pinpoint=lib,:original`.

## What it explains

- The warnings `Use of uninitialized value` and `isn't numeric`, for operators such as `+`, `==`, `lt` and `.`, and for
strings with variables. Also for functions such as `say`, `join`, `sprintf` and `lc`, and for what is in front of a `=~`.
Also when `use warnings FATAL => 'all'` turns them into errors.
- Errors of a method call: `Can't call method "name" on an undefined value`, `on unblessed reference`, and
`Can't locate object method`.
- Errors of a dereference: `Not a HASH reference`, `Can't use an undefined value as an ARRAY reference`, and
`Can't use string ("...") as a HASH ref`. In `$order->{items}[0]{price}` it points at the part that is not what it should be.
- Values that a function or an operator cannot use: `Illegal division by zero`, `Wide character in print`,
`substr outside of string`, `Negative repeat count does nothing`, `Can't take sqrt of -5`, `Illegal hexadecimal digit`, and
`Missing argument in sprintf` or `Redundant argument in sprintf`.

## In a program

```perl
use Devel::Pinpoint;
use Devel::Pinpoint 'lib';
```

This points into what comes after it in the program, and into the modules in these directories that are loaded later.

# LIMITATIONS

- Warnings about the key in `$count{ $user->{plan} }`, about a string with nothing but a variable, and of functions such as
`sort`, `split` and `mkdir` are left as they are. So are errors of a dereference inside of a string.
- An error that `eval` catches is longer, too. A program that compares all of `$@` with a text notices this.
- A handler in `$SIG{__DIE__}` from before this module is called with the longer error, and has one more `caller` then.
- A program that sets `$SIG{__WARN__}` or `$SIG{__DIE__}` itself replaces the one of this module, and gets the message
of Perl.
- Messages from a `BEGIN` block, from a string `eval`, and from other threads than the first one are not explained.

# SEE ALSO

[B::SourceMap](https://metacpan.org/pod/B%3A%3ASourceMap) knows where an operator is in the source. `docs/design.md` explains how this module uses it.

# LICENSE

Copyright (C) kobaken.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

# AUTHOR

kobaken <kentafly88@gmail.com>
