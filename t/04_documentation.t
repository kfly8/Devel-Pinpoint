=pod

The documentation shows what really is printed.

=cut

use v5.38;
use Test2::V0;

use lib 't/lib';
use Program;

my @examples = grep { /^Use of uninitialized.* at eg\/order\.pl / } map { s/^    //gmr } read_file('lib/Devel/Pinpoint.pm') =~ /((?:^    .*\n)+)/mg;
my $program  = read_file('eg/order.pl');

for ([ $examples[0], '-w' ], [ $examples[1], '-MDevel::Pinpoint' ]) {
    my ($example, $option) = @$_;
    is warnings_of($program, $option) =~ s/^(?:Hello|It has failed).*\n//gmr, $example =~ s/eg\/order/program/gr, "with $option";
}
is scalar(@examples), 2, 'there are no more';

# Each example of a message runs as a program of its own, with its code on the line that it tells
my $SETUP = <<'END' =~ s/\n\s*/ /gr;
use v5.38;
package Shop::Date { }
my $user = { name => 'Kay', color => '#ff0000', title => "\x{4F1A}\x{9577}", email => '' };
my $order = { price => 1200, count => '3 pieces', people => 0, change => -4, items => ['tea'], date => bless({}, 'Shop::Date') };
my ($width, $start) = (2, 5);
open STDOUT, '>', '/dev/null';
END
my @messages = grep { / at app\.pl line \d+\.\n/ } map { split /^(?=\S)/m } map { s/^    //gmr } read_file('lib/Devel/Pinpoint.pm') =~ /((?:^    .*\n)+)/mg;
for my $message (@messages) {
    my ($line, $code) = $message =~ /^ +(\d+) \| (.*)/m;
    my $printed = warnings_of($SETUP . "\n" x ($line - 1) . "$code\n") =~ s/^It has failed.*\n//gmr;
    is $printed, $message =~ s/ at \Kapp\.pl/program.pl/r, $code;
}
is scalar(@messages), 25, 'all of them were found';

sub read_file ($path) {
    open my $in, '<:raw', $path or die "$path: $!";
    local $/;
    return scalar <$in>;
}

done_testing;
