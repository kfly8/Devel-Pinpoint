=pod

A program does the same as without this module, and the messages always come out.

=cut

use v5.38;
use Test2::V0;

use lib 't/lib';
use Program;

my $WARNING = "Use of uninitialized value \$none in addition (+) at program.pl line";

is warnings_of(<<'END'), <<"EXPECTED", 'the handler of the program gets the whole message';
use v5.38;
my $none;
local $SIG{__WARN__} = sub { print STDERR "mine: @_" };
my $sum = $none + 1;
END
mine: $WARNING 4.
EXPECTED

write_file 'Handler.pm', <<'END';
package Handler;
sub import { $SIG{__WARN__} = $_[1] eq 'name' ? 'Handler::handle' : \&handle }
sub handle { print STDERR scalar(@_), " argument: $_[0]" }
1;
END
for my $form (qw(name code)) {
    is warnings_of("use v5.38; my \$none;\nmy \$sum = \$none + 1;\n", "-MHandler=$form", '-MDevel::Pinpoint'), <<"EXPECTED", "a handler from before, as a $form";
1 argument: $WARNING 2.
  2 | my \$sum = \$none + 1;
    |           ^^^^^ undef
EXPECTED
}

for my $name (qw(IGNORE DEFAULT)) {
    is warnings_of("use v5.38; sub $name { print 'called' } BEGIN { \$SIG{__WARN__} = '$name' } use Devel::Pinpoint; my \$none;\nmy \$sum = \$none + 1;\n", '-w'), <<"EXPECTED", "$name is no handler";
at program.pl line 2.
  2 | my \$sum = \$none + 1;
    |           ^^^^^ undef
EXPECTED
}

is warnings_of(<<'END'), <<'EXPECTED', 'other warnings are left alone';
use v5.38;
package Problem { sub new ($class) { bless {}, $class } use overload '""' => sub { "an object\n" } }
BEGIN { $SIG{__WARN__} = do { my $pinpoint = $SIG{__WARN__}; sub { print STDERR ref $_[0], ': '; $pinpoint->(@_) } } }
warn Problem->new;
warn "a text\n";
END
Problem: an object
: a text
EXPECTED

is warnings_of(<<'END'), <<"EXPECTED", 'nothing of the program changes';
use v5.38;
my $none;
$SIG{__DIE__} = sub { print STDERR "died: @_" };
eval { local $SIG{__DIE__}; die "before\n" };
$! = 2;
"text" =~ /(e)/;
my $sum = $none + 1;
print STDERR "sum=$sum error=$@", "errno=", $! + 0, " match=$1\n";
END
at program.pl line 7.
  7 | my \$sum = \$none + 1;
    |           ^^^^^ undef
sum=1 error=before
errno=2 match=e
EXPECTED

mkdir((write_file('x', '') =~ s/x\z//r) . 'lib') or die $!;
my $library = write_file('lib/Total.pm', <<'END') =~ s/\/Total\.pm\z//r;
package Total;
use v5.38;
my $none;
our $early; BEGIN { my $x; $early = $x + 1 }
sub of ($order) { return $order->{price} * $order->{count} }
my $sum = $none + 1;
1;
END
my $program = "use v5.38;\nuse Total;\nTotal::of({ price => 100 });\nmy \$none; my \$n = \$none + Total::of({ price => 1, count => 1 });\n";
my $message = 'Use of uninitialized value';
is warnings_of($program, "-I$library", "-MDevel::Pinpoint=$library"), <<"EXPECTED", 'the modules of a directory';
$message \$x in addition (+) at lib/Total.pm line 4.
$message \$none in addition (+) at lib/Total.pm line 6.
at lib/Total.pm line 5.
  5 | sub of (\$order) { return \$order->{price} * \$order->{count} }
    |                                            ^^^^^^^^^^^^^^^ undef
at program.pl line 4.
  4 | my \$none; my \$n = \$none + Total::of({ price => 1, count => 1 });
    |                   ^^^^^ undef
EXPECTED
is warnings_of($program =~ s/use Total/require Total/r, "-I$library", "-MDevel::Pinpoint=$library"), <<"EXPECTED", 'when it is loaded late';
$message \$x in addition (+) at lib/Total.pm line 4.
at lib/Total.pm line 6.
  6 | my \$sum = \$none + 1;
    |           ^^^^^ undef
at lib/Total.pm line 5.
  5 | sub of (\$order) { return \$order->{price} * \$order->{count} }
    |                                            ^^^^^^^^^^^^^^^ undef
at program.pl line 4.
  4 | my \$none; my \$n = \$none + Total::of({ price => 1, count => 1 });
    |                   ^^^^^ undef
EXPECTED
like warnings_of($program, "-I$library"), qr/line 5\.\n\Q$message\E/, 'not without the directory';

is warnings_of($program, "-I$library", '-MDevel::Pinpoint', "-MDevel::Pinpoint=$library"), warnings_of($program, "-I$library", "-MDevel::Pinpoint=$library"),
   'the same when it is used twice';

my $INPUT = <<'END';
use v5.38;
open my $in, '<', \"one\ntwo\n";
my $line = <$in>;
my ($none, $many) = (undef, '3 pieces');
my $sum = $none + 1;
$sum = 2 * $many;
print STDERR "read: $.\n";
END
is warnings_of($INPUT), <<'EXPECTED', 'the place is left of the message, with the line of the input';
at program.pl line 5, <$in> line 1.
  5 | my $sum = $none + 1;
    |           ^^^^^ undef
at program.pl line 6, <$in> line 1.
  6 | $sum = 2 * $many;
    |            ^^^^^ "3 pieces" is not numeric
read: 1
EXPECTED

is warnings_of($INPUT, '-MDevel::Pinpoint=:original'), <<'EXPECTED', 'the whole message with :original';
Use of uninitialized value $none in addition (+) at program.pl line 5, <$in> line 1.
  5 | my $sum = $none + 1;
    |           ^^^^^ undef
Argument "3 pieces" isn't numeric in multiplication (*) at program.pl line 6, <$in> line 1.
  6 | $sum = 2 * $many;
    |            ^^^^^ "3 pieces" is not numeric
read: 1
EXPECTED

like warnings_of($program, "-I$library", "-MDevel::Pinpoint=:original,$library"), qr/^Use of .* line 5\.\n  5 \| .*^Use of .* line 4\.\n  4 \| /ms, 'with a directory, too';
like warnings_of($INPUT, '-MDevel::Pinpoint=:orignal'), qr/\ADevel::Pinpoint has no option :orignal at /, 'an option that does not exist';

is warnings_of(<<'END'), <<'EXPECTED', 'a value that looks like a place';
use v5.38;
my $text = '1 at program.pl line 9.';
my $sum = $text + 1;
END
at program.pl line 3.
  3 | my $sum = $text + 1;
    |           ^^^^^ "1 at program.pl line 9." is not numeric
EXPECTED

is warnings_of(<<'END'), <<"EXPECTED", 'an error of a fatal warning keeps its text';
use v5.38;
use warnings FATAL => 'all';
my $none;
eval { my $sum = $none + 1 };
print STDERR $@ =~ /^Use of uninitialized/ ? 'found: ' : 'not found: ', $@;
END
found: $WARNING 4.
  4 | eval { my \$sum = \$none + 1 };
    |                  ^^^^^ undef
EXPECTED

my $ERROR = q(Can't call method "name" on an undefined value at program.pl line);

is warnings_of(<<'END'), <<"EXPECTED", 'an error goes on as before';
use v5.38;
my $none;
eval { $none->name; 1 } or print STDERR "caught: $@";
eval { die { code => 3 } };
print STDERR "an object: $@->{code}\n";
eval { die "a text\n" };
print STDERR $@;
$none->name;
END
caught: $ERROR 3.
  3 | eval { \$none->name; 1 } or print STDERR "caught: \$@";
    |        ^^^^^ undef
an object: 3
a text
$ERROR 8.
  8 | \$none->name;
    | ^^^^^ undef
It has failed: 65280
EXPECTED

is warnings_of(<<'END', '-w'), <<'EXPECTED', 'the handlers from before see who has called';
use v5.38;
BEGIN { $SIG{$_} = sub { print STDERR join(' ', (caller)[ 0, 2 ]), ": $_[0]" } for qw(__WARN__ __DIE__) }
use Devel::Pinpoint;
package App;
warn "a warning\n";
eval { die "an error\n" };
END
App 5: a warning
App 6: an error
EXPECTED

is warnings_of(<<'END', '-w'), <<"EXPECTED", 'a handler from before does not change the error';
use v5.38;
BEGIN { $SIG{__DIE__} = sub { $_[0] = 'changed' } }
use Devel::Pinpoint;
my $none;
eval { $none->name };
print STDERR $@;
END
Can't call method "name" on an undefined value at program.pl line 5.
  5 | eval { \$none->name };
    |        ^^^^^ undef
EXPECTED

is warnings_of(<<'END', '-w'), <<"EXPECTED", 'a handler for errors from before';
use v5.38;
BEGIN { $SIG{__DIE__} = sub { print STDERR "mine: ", ref $_[0] || $_[0] } }
use Devel::Pinpoint;
my $none;
eval { $none->name };
eval { die [] };
print STDERR " ", ref $@, "\n";
END
mine: $ERROR 5.
  5 | eval { \$none->name };
    |        ^^^^^ undef
mine: ARRAY ARRAY
EXPECTED

is warnings_of(<<'END'), <<"EXPECTED", 'a tied variable is read once';
use v5.38;
package Counter { sub TIESCALAR ($class) { bless [], $class } sub FETCH ($self) { print STDERR "fetched\n"; undef } }
tie my $none, 'Counter';
my $sum = $none + 1;
my $text = "a $none b";
END
fetched
at program.pl line 4.
  4 | my \$sum = \$none + 1;
    |           ^^^^^ undef
fetched
at program.pl line 5.
  5 | my \$text = "a \$none b";
    |               ^^^^^ undef
EXPECTED

is warnings_of(<<'END'), <<"EXPECTED", 'so is a tied object';
use v5.38;
package Counter { sub TIESCALAR ($class) { bless [], $class } sub FETCH ($self) { print STDERR "fetched\n"; undef } }
tie my $none, 'Counter';
$none->name;
END
fetched
$ERROR 4.
  4 | \$none->name;
    | ^^^^^ undef
It has failed: 65280
EXPECTED

done_testing;
