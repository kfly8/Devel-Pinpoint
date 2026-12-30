[![Actions Status](https://github.com/kfly8/Devel-Pinpoint/actions/workflows/test.yml/badge.svg?branch=main)](https://github.com/kfly8/Devel-Pinpoint/actions?workflow=test) [![MetaCPAN Release](https://badge.fury.io/pl/Devel-Pinpoint.svg)](https://metacpan.org/release/Devel-Pinpoint)
# NAME

Devel::Pinpoint - Point at the value that a warning or an error is about

# SYNOPSIS

```
# Point into app.pl, and into the modules in lib
perl -Ilib -MDevel::Pinpoint app.pl

# While testing
PERL5OPT=-MDevel::Pinpoint prove -l

# Also into the modules in other directories
perl -Ilib -It/lib -MDevel::Pinpoint=t/lib app.pl
```

# DESCRIPTION

A message of Perl has a line, but often does not tell which value of it was wrong:

```
Use of uninitialized value in concatenation (.) or string at eg/order.pl line 7.
Argument "3 pieces" isn't numeric in multiplication (*) at eg/order.pl line 8.
Can't call method "city" on an undefined value at eg/order.pl line 9.
```

With Devel::Pinpoint, the same messages point at the value:

```perl
Use of uninitialized value in concatenation (.) or string at eg/order.pl line 7.
  7 | say "Hello $user->{name}, your plan is $user->{plan}.";
    |                                        ^^^^^^^^^^^^^ undef
Argument "3 pieces" isn't numeric in multiplication (*) at eg/order.pl line 8.
  8 | my $total = $order->{price} * $order->{count};
    |                               ^^^^^^^^^^^^^^^ "3 pieces"
Can't call method "city" on an undefined value at eg/order.pl line 9.
  9 | say 'Ship to ', $user->{address}->city;
    |                 ^^^^^^^^^^^^^^^^ undef
```

The program itself stays the same, and runs as fast as before. When the place is not certain, the message is
the one of Perl.

## What it explains

These are the messages, each with an example. Their text is the one of Perl, so [perldiag](https://metacpan.org/pod/perldiag) has more about each.

### An undefined value

For operators such as `+`, `==`, `lt` and `.`, for strings with variables, for functions such as `say`, `join`, `sprintf` and
`lc`, and for what is in front of a `=~`:

```perl
Use of uninitialized value in addition (+) at app.pl line 10.
  10 | my $total = $order->{price} + $order->{shipping};
     |                               ^^^^^^^^^^^^^^^^^^ undef
Use of uninitialized value in concatenation (.) or string at app.pl line 11.
  11 | my $hello = "Hello $user->{name} of $user->{city}";
     |                                     ^^^^^^^^^^^^^ undef
Use of uninitialized value in join or string at app.pl line 12.
  12 | my $address = join ', ', $user->{name}, $user->{city};
     |                                         ^^^^^^^^^^^^^ undef
Use of uninitialized value in pattern match (m//) at app.pl line 13.
  13 | my $is_near = $user->{city} =~ /^Kyoto/;
     |               ^^^^^^^^^^^^^ undef
```

### A value that is not a number

```perl
Argument "3 pieces" isn't numeric in multiplication (*) at app.pl line 14.
  14 | my $sum = $order->{price} * $order->{count};
     |                             ^^^^^^^^^^^^^^^ "3 pieces"
Argument "3 pieces" isn't numeric in sprintf at app.pl line 15.
  15 | my $number = sprintf '%05d', $order->{count};
     |                              ^^^^^^^^^^^^^^^ "3 pieces"
```

### A method call

```perl
Can't call method "name" on an undefined value at app.pl line 16.
  16 | $order->{customer}->name;
     | ^^^^^^^^^^^^^^^^^^ undef
Can't call method "first" on unblessed reference at app.pl line 17.
  17 | $order->{items}->first;
     | ^^^^^^^^^^^^^^^ ARRAY reference
Can't call method "send" without a package or object reference at app.pl line 18.
  18 | $user->{email}->send;
     | ^^^^^^^^^^^^^^ ""
Can't locate object method "year" via package "Shop::Date" at app.pl line 19.
  19 | $order->{date}->year;
     | ^^^^^^^^^^^^^^ Shop::Date object
```

### A dereference

In `$order->{items}[0]{price}`, the part is marked that is not what it should be. The same goes for the other
kinds, as in `Not an ARRAY reference` and `Not a CODE reference`:

```perl
Can't use an undefined value as an ARRAY reference at app.pl line 20.
  20 | my @notes = @{ $order->{notes} };
     |                ^^^^^^^^^^^^^^^ undef
Not a HASH reference at app.pl line 21.
  21 | my $first = $order->{items}{first};
     |             ^^^^^^^^^^^^^^^ ARRAY reference
Can't use string ("Kay") as a HASH ref while "strict refs" in use at app.pl line 22.
  22 | my $family = $user->{name}{family};
     |              ^^^^^^^^^^^^^ "Kay"
Can't use an undefined value as a subroutine reference at app.pl line 23.
  23 | $order->{on_change}->();
     | ^^^^^^^^^^^^^^^^^^^ undef
```

### A number that cannot be used

Also `Illegal octal digit` and `Illegal binary digit`, `Integer overflow in hexadecimal number`,
`Hexadecimal number > 0xffffffff non-portable`, `Non-finite repeat count does nothing`, and `Cannot chr Inf`:

```perl
Illegal division by zero at app.pl line 24.
  24 | my $each = $order->{price} / $order->{people};
     |                              ^^^^^^^^^^^^^^^^ 0
Illegal modulus zero at app.pl line 25.
  25 | my $rest = $order->{price} % $order->{people};
     |                              ^^^^^^^^^^^^^^^^ 0
Can't take sqrt of -4 at app.pl line 26.
  26 | my $side = sqrt $order->{change};
     |                 ^^^^^^^^^^^^^^^^ -4
Can't take log of 0 at app.pl line 27.
  27 | my $scale = log $order->{people};
     |                 ^^^^^^^^^^^^^^^^ 0
Invalid negative number (-4) in chr at app.pl line 28.
  28 | my $letter = chr $order->{change};
     |                  ^^^^^^^^^^^^^^^^ -4
Illegal hexadecimal digit '#' ignored at app.pl line 29.
  29 | my $color = hex $user->{color};
     |                 ^^^^^^^^^^^^^^ "#ff0000"
Negative repeat count does nothing at app.pl line 30.
  30 | my $space = ' ' x ($width - length $user->{name});
     |                   ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ -1
```

### A text or a format that does not fit

Also `Wide character` in `print`, `printf`, `hex` and `oct`, and the same problems of the format of a `printf`:

```perl
Wide character in say at app.pl line 31.
  31 | say $user->{title};
     |     ^^^^^^^^^^^^^^ has U+4F1A
substr outside of string at app.pl line 32.
  32 | my $end = substr $user->{name}, $start;
     |                  ^^^^^^^^^^^^^ 3 characters
     |                                 ^^^^^^ 5
Missing argument in sprintf at app.pl line 33.
  33 | my $row = sprintf '%s: %s', $user->{name};
     |                   ^^^^^^^^ needs 2 values, gets 1
Redundant argument in sprintf at app.pl line 34.
  34 | my $cell = sprintf '%s', $user->{name}, $order->{price};
     |                                         ^^^^^^^^^^^^^^^ not used
```

All of them are also explained when `use warnings FATAL => 'all'` turns a warning into an error.

## In a program

```perl
use Devel::Pinpoint;
use Devel::Pinpoint 't/lib';
```

This points into what comes after it in the program, and into the modules that are loaded later from `lib` in the current
directory, and from the directories that are named.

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
