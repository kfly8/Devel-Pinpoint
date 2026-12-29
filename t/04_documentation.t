=pod

The documentation shows what really is printed.

=cut

use v5.38;
use Test2::V0;

use lib 't/lib';
use Program;

my @examples = grep { /^Use of uninitialized/ } map { s/^    //gmr } read_file('lib/Devel/Pinpoint.pm') =~ /((?:^    .*\n)+)/mg;
my $program  = read_file('eg/order.pl');

for ([ $examples[0], '-w' ], [ $examples[1], '-MDevel::Pinpoint' ]) {
    my ($example, $option) = @$_;
    is warnings_of($program, $option) =~ s/^(?:Hello|It has failed).*\n//gmr, $example =~ s/eg\/order/program/gr, "with $option";
}
is scalar(@examples), 2, 'there are no more';

sub read_file ($path) {
    open my $in, '<:raw', $path or die "$path: $!";
    local $/;
    return scalar <$in>;
}

done_testing;
