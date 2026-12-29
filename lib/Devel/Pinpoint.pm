package Devel::Pinpoint;
use v5.38;

our $VERSION = "0.01";

use B::SourceMap;
use File::Find ();
use PerlIO ();
use Scalar::Util qw(looks_like_number);
use XSLoader;

use Devel::Pinpoint::Concatenation qw(arguments_of);
use Devel::Pinpoint::Source qw(operands_of drawing_of);

XSLoader::load(__PACKAGE__, $VERSION);

my @paths;          # the files to point into
my %operator_at;    # by the address of the op

sub import ($class, @directories) {
    my $is_first = !@paths;
    push @paths, $is_first ? $0 : (), _modules_in(@directories);
    if (!$is_first) {
        _index_operators() if @directories;
        return;
    }
    B::SourceMap->start(@paths);

    my $previous = $SIG{__WARN__};
    $SIG{__WARN__} = sub ($message, @) {
        my $drawing = _drawing_for($message);
        $message = _with_drawing($message, $drawing) if length $drawing;
        return warn $message if !$previous || $previous eq 'DEFAULT';
        no strict 'refs';
        return &$previous($message);
    };
    return;
}

sub _modules_in (@directories) {
    my @found;
    File::Find::find({ no_chdir => 1, wanted => sub { push @found, $_ if /\.pm\z/ } }, @directories) if @directories;
    return @found;
}

# Nothing may go wrong here: the program has to go on, and the message has to come out
sub _drawing_for ($message) {
    return '' if ref $message;
    local ($@, $!, $SIG{__DIE__});
    local $SIG{__WARN__} = sub { };
    return eval { _pinpoint($message) } // '';
}

sub _pinpoint ($message) {
    my $is_undefined = $message =~ /\AUse of uninitialized value/;
    my ($not_numeric) = $message =~ /\AArgument (".*") isn't numeric/s;
    return if !$is_undefined && !defined $not_numeric;

    my $interrupted = _interrupted() or return;
    my $operator    = _operator_at($interrupted->{address}) or return;
    # The op may be gone, and another one be there now
    return if index($message, " at $operator->{file} line ") < 0;

    my @marks = $is_undefined ? _undefined_in($operator, $interrupted) : _not_numeric_in($operator, $interrupted, $not_numeric);
    return @marks ? drawing_of($operator->{file}, @marks) : undef;
}

sub _undefined_in ($operator, $interrupted) {
    my ($ranges, @undefined);
    if (my $values = $interrupted->{operands}) {
        return if $operator->{op} ne $interrupted->{op};
        # "$x$y" is a concat too
        $ranges    = $operator->{string} ? [ arguments_of($operator, [ (undef) x 3 ]) ] : [ operands_of($operator) ];
        @undefined = grep { !defined $values->[$_] } 0, 1;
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
    my @wrong = grep { defined $values->[$_] && !looks_like_number($values->[$_]) } 0, 1;
    # There is one message for each
    @wrong = grep { qq{"$values->[$_]"} eq $shown } @wrong if @wrong > 1;
    my @ranges = operands_of($operator) or return;
    return map {
        {
            $ranges[$_]->%*, note => $shown
        }
    } @wrong;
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
    return;
}

# The source is in bytes, and the message may be in characters
sub _with_drawing ($message, $drawing) {
    utf8::decode($drawing) if utf8::is_utf8($message) || grep { $_ eq 'utf8' } PerlIO::get_layers(*STDERR);
    return $message . $drawing;
}

1;

__END__

=encoding utf-8

=head1 NAME

Devel::Pinpoint - Point at the value that a warning is about

=head1 SYNOPSIS

    # Point into app.pl
    perl -MDevel::Pinpoint app.pl

    # And into the modules in lib
    perl -Ilib -MDevel::Pinpoint=lib app.pl

    # While testing
    PERL5OPT=-MDevel::Pinpoint=lib prove -l

=head1 DESCRIPTION

A warning of Perl has a line, but often does not tell which value of it was wrong:

    Use of uninitialized value in concatenation (.) or string at eg/order.pl line 7.
    Argument "3 pieces" isn't numeric in multiplication (*) at eg/order.pl line 8.

With Devel::Pinpoint, the same warnings point at the value:

    Use of uninitialized value in concatenation (.) or string at eg/order.pl line 7.
      7 | say "Hello $user->{name}, your plan is $user->{plan}.";
        |                                        ^^^^^^^^^^^^^ undef
    Argument "3 pieces" isn't numeric in multiplication (*) at eg/order.pl line 8.
      8 | my $total = $order->{price} * $order->{count};
        |                               ^^^^^^^^^^^^^^^ "3 pieces"

The program itself stays the same, and runs as fast as before. When the place is not certain, the message is
the one of Perl.

=head2 In a program

    use Devel::Pinpoint;
    use Devel::Pinpoint 'lib';

This points into what comes after it in the program, and into the modules in these directories that are loaded later.

=head1 LIMITATIONS

=over 4

=item * It explains C<Use of uninitialized value> and C<isn't numeric>, for operators such as C<+>, C<==>, C<lt> and C<.>,
and for strings with variables. Functions such as C<join> and C<sprintf>, and matches, are left as they are.

=item * A program that sets C<$SIG{__WARN__}> itself replaces this one, and gets the message of Perl.

=item * Warnings from a C<BEGIN> block, from a string C<eval>, and from other threads than the first one are not explained.

=item * Nor are those that C<< use warnings FATAL => 'all' >> turns into an error.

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
