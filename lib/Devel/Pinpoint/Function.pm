package Devel::Pinpoint::Function;
use v5.38;
use warnings FATAL => 'all';
use Exporter 'import';

our @EXPORT_OK = qw(undefined_operands not_numeric_operands);

# Which operands of a function such as say or join a warning is about. The function is one of B::SourceMap->functions. The
# operands come with a note. When another one could be meant, there is no answer.
#
# Most operands are a single value. A list such as @names or name_of($user) can be any number of them, so what is in front of it is
# only known by its number from the first value, and what is behind it from the last one.

sub undefined_operands ($function, $interrupted) {
    return if $interrupted->{has_undefined_replacement};
    my @operands = $function->{operands}->@*;
    return _placed(_noted('undef', @operands)) if _is_only_one(@operands);
    # sprintf('%s and %s', $x, $y): these are counted without the format
    return _placed(_noted('undef', @operands[ map { $_ + 1 } $interrupted->{undefined}->@* ])) if $interrupted->{undefined};

    my ($pairs, $lists, $left) = _operands_with_values($function, $interrupted) or return;
    my @unknown   = map { $_->[0] } grep { _is_unknown($_->[1]) } @$pairs;
    my @undefined = _noted('undef', map { $_->[0] } grep { !defined $_->[1] } @$pairs);
    if (grep { !defined } @$left) {
        # It is in a list, and there has to be only one
        return if !$interrupted->{is_complete} || @$lists != 1;
        push @undefined, _noted(@$left == 1 ? 'undef' : 'contains undef', @$lists);
    }
    # The message is about one of them, so an unknown one is only clear when there is no other
    my $unknown_count = @unknown + grep { _is_unknown($_) } @$left;
    return _placed(@undefined) if !$unknown_count;
    return @undefined + $unknown_count == 1 ? _placed(_noted('undef', @unknown)) : ();
}

# The function tells whether perl would complain about a value like this
sub not_numeric_operands ($function, $interrupted, $shown, $is_wrong) {
    my @operands = $function->{operands}->@*;
    return _placed(_noted($shown, @operands)) if _is_only_one(@operands);
    my ($pairs, $lists, $left) = _operands_with_values($function, $interrupted) or return;
    my $is_like_it = sub ($value) { defined $value && (_is_unknown($value) || $is_wrong->("$value")) };
    # The first one is a text, and so are those for %s, which can look the same
    my @wrong = grep { $is_like_it->($_->[1]) } @$pairs;
    return if @wrong != 1 || _is_unknown($wrong[0][1]) || $wrong[0][0] == $operands[0] || grep { $is_like_it->($_) } @$left;
    return _placed(_noted($shown, $wrong[0][0]));
}

sub _is_only_one (@operands) { return @operands == 1 && $operands[0]{is_single} }

# The value of something tied, for example
sub _is_unknown ($value) { return ref $value eq 'SCALAR' }

sub _noted ($note, @operands) {
    return map { +{ %$_, note => $note } } @operands;
}

# In the order of the source, and none of them when there is one without a place
sub _placed (@operands) {
    return if grep { !$_->{line} } @operands;
    return sort { $a->{line} <=> $b->{line} || $a->{column} <=> $b->{column} } @operands;
}

# Each operand that is a certain value, as a pair with this value. Then the other operands, and the values that are left for them.
sub _operands_with_values ($function, $interrupted) {
    my @operands = $function->{operands}->@*;
    my @values   = ($interrupted->{values} // return)->@*;
    # Perl takes the last one off the stack before it looks at the others
    return if $function->{op} =~ /index\z/ && @operands > 2;
    @operands = @operands[ 0, 2 ] if $interrupted->{op} eq 'substr_left';
    return if (grep { $_->{is_single} } @operands) > @values;
    my (@first, @last);
    unshift @last, [ pop @operands, pop @values ] while @operands && $operands[-1]{is_single};
    if ($interrupted->{is_complete}) {
        push @first, [ shift @operands, shift @values ] while @operands && $operands[0]{is_single};
    }
    # What is in front of all the operands does not matter
    @values = () if !@operands;
    return ([ @first, @last ], \@operands, \@values);
}

1;
