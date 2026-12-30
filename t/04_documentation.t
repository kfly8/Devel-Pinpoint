=pod

The documentation shows what really is printed.

=cut

use v5.38;
use Test2::V0;

use lib 't/lib';
use Program;

my @examples = grep { /^(?:Use of uninitialized|at eg)/ } map { s/^    //gmr } read_file('lib/Devel/Pinpoint.pm') =~ /((?:^    .*\n)+)/mg;
my $program  = read_file('eg/order.pl');

for ([ $examples[0], '-w' ], [ $examples[1], '-MDevel::Pinpoint' ], [ $examples[2], '-MDevel::Pinpoint=:original' ]) {
    my ($example, $option) = @$_;
    my $expected = $example =~ s/eg\/order/program/gr;
    my $printed  = warnings_of($program, $option) =~ s/^(?:Hello|It has failed).*\n//gmr;
    # Of the last one only the first message is shown
    $printed = substr $printed, 0, length $expected if $option =~ /:original/;
    is $printed, $expected, "with $option";
}
is scalar(@examples), 3, 'there are no more';

sub read_file ($path) {
    open my $in, '<:raw', $path or die "$path: $!";
    local $/;
    return scalar <$in>;
}

done_testing;
