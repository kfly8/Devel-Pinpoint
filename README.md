[![Actions Status](https://github.com/kfly8/Devel-Pinpoint/actions/workflows/test.yml/badge.svg?branch=main)](https://github.com/kfly8/Devel-Pinpoint/actions?workflow=test) [![MetaCPAN Release](https://badge.fury.io/pl/Devel-Pinpoint.svg)](https://metacpan.org/release/Devel-Pinpoint)
# NAME

Devel::Pinpoint - Point at the value that a warning is about

# SYNOPSIS

```
# Point into app.pl
perl -MDevel::Pinpoint app.pl

# And into the modules in lib
perl -Ilib -MDevel::Pinpoint=lib app.pl

# While testing
PERL5OPT=-MDevel::Pinpoint=lib prove -l
```

# DESCRIPTION

A warning of Perl has a line, but often does not tell which value of it was wrong:

```
Use of uninitialized value in concatenation (.) or string at eg/order.pl line 7.
Argument "3 pieces" isn't numeric in multiplication (*) at eg/order.pl line 8.
```

With Devel::Pinpoint, the same warnings point at the value:

```perl
Use of uninitialized value in concatenation (.) or string at eg/order.pl line 7.
  7 | say "Hello $user->{name}, your plan is $user->{plan}.";
    |                                        ^^^^^^^^^^^^^ undef
Argument "3 pieces" isn't numeric in multiplication (*) at eg/order.pl line 8.
  8 | my $total = $order->{price} * $order->{count};
    |                               ^^^^^^^^^^^^^^^ "3 pieces"
```

The program itself stays the same, and runs as fast as before. When the place is not certain, the message is
the one of Perl.

## In a program

```perl
use Devel::Pinpoint;
use Devel::Pinpoint 'lib';
```

This points into what comes after it in the program, and into the modules in these directories that are loaded later.

# LIMITATIONS

- It explains `Use of uninitialized value` and `isn't numeric`, for operators such as `+`, `==`, `lt` and `.`,
and for strings with variables. Functions such as `join` and `sprintf`, and matches, are left as they are.
- A program that sets `$SIG{__WARN__}` itself replaces this one, and gets the message of Perl.
- Warnings from a `BEGIN` block, from a string `eval`, and from other threads than the first one are not explained.
- Nor are those that `use warnings FATAL => 'all'` turns into an error.

# SEE ALSO

[B::SourceMap](https://metacpan.org/pod/B%3A%3ASourceMap) knows where an operator is in the source. `docs/design.md` explains how this module uses it.

# LICENSE

Copyright (C) kobaken.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

# AUTHOR

kobaken <kentafly88@gmail.com>
