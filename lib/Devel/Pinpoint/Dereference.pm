package Devel::Pinpoint::Dereference;
use v5.38;
use warnings FATAL => 'all';
use Exporter 'import';

our @EXPORT_OK = qw(note_of);

my $NAME = qr/".*?"/s;

# What perl says when a value is not what is needed to dereference it, or to call a method on it. The function gets what was
# matched, and what the value is when that is known, such as "ARRAY reference".
my @ERRORS = (
    [ qr/\ACan't call method $NAME on an undefined value at / => sub ($matched, $kind) { 'undef' } ],
    [ qr/\ACan't call method $NAME on unblessed reference at / => sub ($matched, $kind) { $kind // 'unblessed reference' } ],
    [ qr/\ACan't locate object method $NAME via package ($NAME) (?:at |\()/ => sub ($matched, $kind) { $kind // $matched } ],
    [ qr/\ACan't use an undefined value as an? \w+ reference at / => sub ($matched, $kind) { 'undef' } ],
    [ qr/\ACan't use string \((".*"(?:\.\.\.)?)\) as an? \w+ ref while /s => sub ($matched, $kind) { $matched } ],
    [ qr/\ANot an? (\w+) reference at / => sub ($matched, $kind) { $kind // "not $matched" } ],
);

# The note for the value, or nothing when the message is about something else
sub note_of ($message, $kind) {
    for (@ERRORS) {
        my ($pattern, $describe) = @$_;
        next if $message !~ $pattern;
        my $note = $describe->($1, $kind);
        # The source is in bytes, too
        utf8::encode($note) if utf8::is_utf8($note);
        return $note =~ s/\n/\\n/gr =~ s/([[:cntrl:]])/sprintf '\\x%02x', ord $1/gaer;
    }
    return;
}

1;
