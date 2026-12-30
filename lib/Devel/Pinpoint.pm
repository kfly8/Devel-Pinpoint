package Devel::Pinpoint;
use v5.38;
use warnings FATAL => 'all';    # all that is not expected gives no answer

our $VERSION = "v0.0.1";

use B::SourceMap;
use File::Find ();
use PerlIO ();
use Symbol ();
use XSLoader;

use Devel::Pinpoint::Concatenation qw(arguments_of);
use Devel::Pinpoint::Dereference qw(note_of);
use Devel::Pinpoint::Function qw(undefined_operands not_numeric_operands);
use Devel::Pinpoint::Source qw(operands_of drawing_of text_of);
use Devel::Pinpoint::Value qw(is_about_value unfit_operands);

XSLoader::load(__PACKAGE__, $VERSION);

my $NOT_NUMERIC = qr/\AArgument (".*") isn't numeric/s;

my @paths;             # the files to point into
my $shows_original;    # with the option :original
my %operator_at;       # by the address of the op
my %function_at;
my %dereference_at;
my %chain_from;    # the dereferences in $x->{a}[0]{b}, by the address of the innermost op and their level

sub import ($class, @arguments) {
    my $is_first = !@paths;
    _set_option($_) for grep { /\A:/ } @arguments;
    my @directories = grep { !/\A:/ } @arguments;
    push @paths, $is_first ? $0 : (), _modules_in(@directories);
    if (!$is_first) {
        _index_operators() if @directories;
        return;
    }
    B::SourceMap->start(@paths);

    my ($previous_warn, $previous_die) = map { _handler_in($_) } @SIG{ qw(__WARN__ __DIE__) };
    # With goto, a handler from before sees who has called this one
    $SIG{__WARN__} = sub {
        no warnings;
        my $drawing = _drawing_for($_[0]);
        # As perl does with the name of a sub that does not exist
        my $is_printed = !$previous_warn || !defined &$previous_warn;
        # The text matters to a handler, which may look for it
        my $message = _with_drawing($_[0], $drawing, $is_printed && !$shows_original);
        return warn $message if $is_printed;
        @_ = ($message);
        goto &$previous_warn;
    };
    $SIG{__DIE__} = sub {
        no warnings;
        my $drawing      = _drawing_for($_[0]);
        my $has_previous = $previous_die && defined &$previous_die;
        if ($drawing) {
            # Here it sees this module, as the longer error has to be thrown after it
            my $error = _with_drawing($_[0], $drawing);
            &$previous_die("$error") if $has_previous;    # a copy, which it may change
            die $error;
        }
        goto &$previous_die if $has_previous;
    };
    return;
}

sub _set_option ($option) {
    if ($option ne ':original') {
        require Carp;
        Carp::croak("Devel::Pinpoint has no option $option");
    }
    $shows_original = 1;
    return;
}

sub _handler_in ($handler) {
    return $handler if !$handler || ref $handler;
    return $handler =~ /\A(?:DEFAULT|IGNORE)\z/ ? undef : \&{ Symbol::qualify($handler, 'main') };
}

sub _modules_in (@directories) {
    my @found;
    File::Find::find({ no_chdir => 1, wanted => sub { push @found, $_ if /\.pm\z/ } }, @directories) if @directories;
    return @found;
}

# Nothing may go wrong here: the program has to go on, and the message has to come out.
# This has to be called in a statement of its own. So has _interrupted, and before any match, as it reads $1.
sub _drawing_for ($message) {
    return if length ref $message;
    local ($@, $SIG{__DIE__});
    local $.;    # the file that the program has read last, as the source is read here
    return eval {
        no warnings qw(numeric uninitialized);    # of an index in $x->[$i]{a}
        my $interrupted = _interrupted();
        local $!;    # it is 0 from here on, and could be one of the values
        $interrupted && _pinpoint($message, $interrupted);
    };
}

sub _pinpoint ($message, $interrupted) {
    return _pinpoint_dereference($message, $interrupted->{dereference}) if $interrupted->{dereference};
    my $is_undefined = $message =~ /\AUse of uninitialized value/;
    my ($not_numeric) = $message =~ $NOT_NUMERIC;
    return _pinpoint_value($message, $interrupted) if !$is_undefined && !defined $not_numeric;

    my $operator = _operator_at($interrupted->{address});
    # $text .= sprintf('%s', $x) can be a single op, where the .= was
    return _pinpoint_function($message, $interrupted, $not_numeric) if !$operator || $interrupted->{is_sprintf};
    # The op may be gone, and another one be there now
    return if index($message, " at $operator->{file} line ") < 0;

    my @marks = $is_undefined ? _undefined_in($operator, $interrupted) : _not_numeric_in($operator, $interrupted, $not_numeric);
    return @marks ? drawing_of($operator->{file}, @marks) : undef;
}

sub _pinpoint_function ($message, $interrupted, $not_numeric) {
    my $function = $function_at{ $interrupted->{address} } or return;
    # As for an operator. The optimizer makes a multiconcat of a sprintf.
    return if index($message, " at $function->{file} line ") < 0 || $interrupted->{op} !~ /\A(?:$function->{op}|multiconcat|substr_left)\z/;
    # What the program itself says with these can look the same
    return if $function->{op} =~ /\A(?:die|warn)\z/ && ($message !~ / in $function->{op} at / || $function->{operands}->@* < 2);
    my @operands = defined $not_numeric
        ? not_numeric_operands($function, $interrupted, $not_numeric, sub ($text) { _message_about($text) eq $not_numeric })
        : undefined_operands($function, $interrupted);
    return if !@operands;
    return drawing_of($function->{file}, @operands);
}

# A value that is defined, but cannot be used like this
sub _pinpoint_value ($message, $interrupted) {
    return if !is_about_value($message, $interrupted->{op});
    my $source = _operator_at($interrupted->{address}) // $function_at{ $interrupted->{address} };
    return if !$source || $source->{op} ne $interrupted->{op} || index($message, " at $source->{file} line ") < 0;
    my @marks = unfit_operands($message, $source, $interrupted) or return;
    return drawing_of($source->{file}, @marks);
}

sub _pinpoint_dereference ($message, $interrupted) {
    my $note = note_of($message, $interrupted) // return;
    _index_operators() if !_is_compiling();
    my $dereference = $dereference_at{ $interrupted->{address} };
    if (defined $interrupted->{step}) {
        # Its first op is the innermost one, or a dereference of something that is not simple
        my $innermost = $dereference ? $dereference->{innermost} : $interrupted->{address};
        my $level     = $dereference ? $dereference->{level} : 0;
        $dereference = $chain_from{$innermost}[ $level + $interrupted->{step} ];
    }
    return if !$dereference || index($message, " at $dereference->{file} line ") < 0;
    # Of Some::Class->new the message says it all
    my $text = text_of($dereference->{file}, $dereference->{operand});
    return if $text eq '__PACKAGE__' || qq{"$text"} eq $note;
    return drawing_of($dereference->{file}, { $dereference->{operand}->%*, note => $note });
}

sub _undefined_in ($operator, $interrupted) {
    my ($ranges, @undefined);
    if (my $values = $interrupted->{operands}) {
        return if $operator->{op} ne $interrupted->{op};
        # "$x$y" is a concat too
        $ranges    = $operator->{string} ? [ arguments_of($operator, [ (undef) x 3 ]) ] : [ operands_of($operator) ];
        @undefined = grep { !defined $values->[$_] } 0, 1;
        # Perl does not mind when $sum is not defined in $sum += 1
        shift @undefined if @undefined > 1 && $operator->{text} && $operator->{text} =~ /\A(?:[-+.]|[|^]\.?)=\z/;
    } elsif ($interrupted->{undefined} && $operator->{op} eq 'concat') {
        $ranges    = [ arguments_of($operator, $interrupted->{constants}) ];
        @undefined = $interrupted->{undefined}->@*;
    }
    return if !$ranges || !@$ranges;
    return map {
        {
            $ranges->[$_]->%*, note => 'undef'
        }
    } @undefined;
}

sub _not_numeric_in ($operator, $interrupted, $shown) {
    my $values = $interrupted->{operands};
    return if !$values || $operator->{op} ne $interrupted->{op};
    # An object may be a number in its own way. On the left of "x" is a text.
    my @wrong  = grep { defined $values->[$_] && !ref $values->[$_] && _message_about("$values->[$_]") eq $shown } $operator->{op} eq 'repeat' ? 1 : (0, 1);
    my @ranges = operands_of($operator) or return;
    return map { +{ $ranges[$_]->%*, note => "$shown is not numeric" } } @wrong;
}

# How perl shows this text when it is used as a number, or nothing when it is one
sub _message_about ($text) {
    # A handler is not called inside of another one, so this has to be an error
    return '' if defined eval { 0 + $text };
    return $@ =~ $NOT_NUMERIC ? $1 : '';
}

sub _operator_at ($address) {
    _index_operators() if !_is_compiling();
    return $operator_at{$address};
}

# To know what has been compiled up to now, the recording has to stop. A file that is being compiled would be lost.
sub _is_compiling () {
    return 1 if ${^GLOBAL_PHASE} eq 'START';
    for (my $level = 0; my $name = (caller $level)[3]; $level++) {
        return 1 if $name =~ /::BEGIN\z/
    }
    return 0;
}

sub _index_operators () {
    my $operators = B::SourceMap->stop;
    B::SourceMap->start(@paths);
    for my $operator (@$operators) {
        push $operators->[ $operator->{parent} ]{inside}->@*, $operator if defined $operator->{parent};
        # From the outside to the inside: a multiconcat is where the outermost one was
        $operator_at{ $operator->{address} } = $operator;
        $operator_at{$_}                     = $operator for ($operator->{multiconcat} // [])->@*;
    }
    for my $function (B::SourceMap->functions->@*) {
        $function_at{$_} = $function for $function->{address}, ($function->{multiconcat} // [])->@*;
    }
    my %chains;
    for my $dereference (B::SourceMap->dereferences->@*) {
        $dereference_at{ $dereference->{address} }                    = $dereference;
        $chains{ $dereference->{innermost} }[ $dereference->{level} ] = $dereference if $dereference->{innermost};
    }
    # Nothing is left of a chain that had this address before
    @chain_from{ keys %chains } = values %chains;
    return;
}

# The source is in bytes, and the message may be in characters
# When it is short, only "at app.pl line 7." is left of the message, as the notes tell what is wrong
sub _with_drawing ($message, $drawing, $is_short = 0) {
    return $message if !$drawing;
    my ($file, $text) = $drawing->@{ qw(file text) };
    utf8::decode($text) if utf8::is_utf8($message) || grep { $_ eq 'utf8' } PerlIO::get_layers(*STDERR);
    my $place = $is_short ? rindex $message, " at $file line " : -1;
    return ($place < 0 ? $message : substr $message, $place + 1) . $text;
}

1;

__END__

=encoding utf-8

=head1 NAME

Devel::Pinpoint - Point at the value that a warning or an error is about

=head1 SYNOPSIS

    # Point into app.pl
    perl -MDevel::Pinpoint app.pl

    # And into the modules in lib
    perl -Ilib -MDevel::Pinpoint=lib app.pl

    # While testing
    PERL5OPT=-MDevel::Pinpoint=lib prove -l

    # With the warnings of Perl, too
    perl -MDevel::Pinpoint=:original app.pl

=head1 DESCRIPTION

A message of Perl has a line, but often does not tell which value of it was wrong:

    Use of uninitialized value in concatenation (.) or string at eg/order.pl line 7.
    Argument "3 pieces" isn't numeric in multiplication (*) at eg/order.pl line 8.
    Can't call method "city" on an undefined value at eg/order.pl line 9.

Devel::Pinpoint points at the value instead:

    at eg/order.pl line 7.
      7 | say "Hello $user->{name}, your plan is $user->{plan}.";
        |                                        ^^^^^^^^^^^^^ undef
    at eg/order.pl line 8.
      8 | my $total = $order->{price} * $order->{count};
        |                               ^^^^^^^^^^^^^^^ "3 pieces" is not numeric
    Can't call method "city" on an undefined value at eg/order.pl line 9.
      9 | say 'Ship to ', $user->{address}->city;
        |                 ^^^^^^^^^^^^^^^^ undef

The program itself stays the same, and runs as fast as before. When the place is not certain, the warning is the one of Perl.

An error keeps its text, as a program can look at it in C<$@>. So does a warning that a handler in C<$SIG{__WARN__}> from before
gets.

=head2 With the warnings of Perl

The option C<:original> prints the warning of Perl, too:

    Use of uninitialized value in concatenation (.) or string at eg/order.pl line 7.
      7 | say "Hello $user->{name}, your plan is $user->{plan}.";
        |                                        ^^^^^^^^^^^^^ undef

It goes together with directories, as in C<-MDevel::Pinpoint=lib,:original>.

=head2 What it explains

=over 4

=item * The warnings C<Use of uninitialized value> and C<isn't numeric>, for operators such as C<+>, C<==>, C<lt> and C<.>, and for
strings with variables. Also for functions such as C<say>, C<join>, C<sprintf> and C<lc>, and for what is in front of a C<=~>.
Also when C<< use warnings FATAL => 'all' >> turns them into errors.

=item * Errors of a method call: C<Can't call method "name" on an undefined value>, C<on unblessed reference>, and
C<Can't locate object method>.

=item * Errors of a dereference: C<Not a HASH reference>, C<Can't use an undefined value as an ARRAY reference>, and
C<Can't use string ("...") as a HASH ref>. In C<< $order->{items}[0]{price} >> it points at the part that is not what it should be.

=item * Values that a function or an operator cannot use: C<Illegal division by zero>, C<Wide character in print>,
C<substr outside of string>, C<Negative repeat count does nothing>, C<Can't take sqrt of -5>, C<Illegal hexadecimal digit>, and
C<Missing argument in sprintf> or C<Redundant argument in sprintf>.

=back

=head2 In a program

    use Devel::Pinpoint;
    use Devel::Pinpoint 'lib';

This points into what comes after it in the program, and into the modules in these directories that are loaded later.

=head1 LIMITATIONS

=over 4

=item * Warnings about the key in C<$count{ $user-E<gt>{plan} }>, about a string with nothing but a variable, and of functions such as
C<sort>, C<split> and C<mkdir> are left as they are. So are errors of a dereference inside of a string.

=item * An error that C<eval> catches is longer, too. A program that compares all of C<$@> with a text notices this.

=item * A handler in C<$SIG{__DIE__}> from before this module is called with the longer error, and has one more C<caller> then.

=item * A program that sets C<$SIG{__WARN__}> or C<$SIG{__DIE__}> itself replaces the one of this module, and gets the message
of Perl.

=item * Messages from a C<BEGIN> block, from a string C<eval>, and from other threads than the first one are not explained.

=back

=head1 SEE ALSO

L<B::SourceMap> knows where an operator is in the source. F<docs/design.md> explains how this module uses it.

=head1 LICENSE

Copyright (C) kobaken.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=head1 AUTHOR

kobaken E<lt>kentafly88@gmail.comE<gt>

=cut
