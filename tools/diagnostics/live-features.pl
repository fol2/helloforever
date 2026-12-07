#!/usr/bin/perl
# Read-only: each row of docs/FEATURES.md against the game Mac now, by its live check. One line a row:
#   GREEN   proved here (the evidence and its time)
#   RED     broken here now: the reader blind, a route that fails, a verb whose newest command got no result
#   NONE    no evidence here (never run, or not since SINCE): it needs a live run before it counts as proved
#   MANUAL  a check by hand; the line says which
# Exit 0 when no row is RED, 1 when one is, 2 when the check could not run.
# Usage: live-features.pl [ID-PREFIX...]   e.g. `live-features.pl T- S-`; no prefix: every row
# Environment:
#   HT_LOG  the trading log, one JSON object a line (`{"seq":N,"line":"/ht N VERB ..."}`, then
#           `{"seq":N,"result":"ok"}` or `"result":null`); the app's file, outside this repo. Unset: ht rows are NONE.
#   SINCE   epoch seconds (an install's time): evidence older than it does not count.
#   READER  default http://127.0.0.1:8787.  WOW  default /Applications/World of Warcraft/_forever_.
# Uses /usr/bin tools only (Homebrew's disk may not answer). Prints no file path and no name from the saved files.
use strict;
use warnings;
use JSON::PP;
use File::Basename qw(dirname);
use POSIX qw(strftime);

my $repo = dirname(dirname(dirname(__FILE__)));
my $reader = $ENV{READER} || 'http://127.0.0.1:8787';
my $wow = $ENV{WOW} || '/Applications/World of Warcraft/_forever_';
my $since = $ENV{SINCE} || 0;
my @want = @ARGV;
sub hm { strftime('%d %b %H:%M:%S', localtime($_[0])) }
sub fresh { $_[0] >= $since }

open my $fh, '<', "$repo/docs/FEATURES.md" or do { print "ERROR cannot read docs/FEATURES.md\n"; exit 2 };
my @rows;
while (<$fh>) {
    next unless /^\| [A-Z]-/;
    s/\\\|/\x01/g;
    my @c = map { my $c = $_; $c =~ s/\x01/|/g; $c =~ s/^\s+|\s+$//g; $c } (split /\|/, $_, -1)[1 .. 5];
    next if @want && !grep { index($c[0], $_) == 0 } @want;
    push @rows, { id => $c[0], live => $c[4] };
}
close $fh;

# The reader's /state, read once.
sub get {
    my ($path, $body) = @_;
    my $out = $body ? '-' : '/dev/null';
    my $r = `/usr/bin/curl -s -m 2 -o $out -w '\\n%{http_code}' '$reader$path' 2>/dev/null`;
    my ($text, $code) = $r =~ /\A(.*)\n(\d+)\z/s;
    return ($code // '000', $text // '');
}
my ($scode, $sbody) = get('/state', 1);
my $state = $scode eq '200' ? eval { decode_json($sbody) } : undef;
my $seen = $state && defined $state->{age} && $state->{age} < 2;
my $blind = !$state ? "the reader does not answer /state (HTTP $scode)"
    : sprintf('the reader is blind: age %.0f s, condition %s', $state->{age} // -1, $state->{condition} // '?');

# The trading log: per verb, its newest `ok` and its newest result.
my (%ok, %last);
if ($ENV{HT_LOG} && open my $lf, '<', $ENV{HT_LOG}) {
    my (%verb, $j);
    while (<$lf>) {
        next unless $j = eval { decode_json($_) };
        next unless defined $j->{seq} && defined $j->{t};
        if (defined $j->{line} && $j->{line} =~ m{^/ht \d+ ([a-z]+)}) { $verb{$j->{seq}} = $1; next }
        next unless exists $j->{result} && defined(my $v = $verb{$j->{seq}});
        my $res = defined $j->{result} ? $j->{result} : 'no result';
        $last{$v} = [$j->{t}, $res, $j->{seq}];
        $ok{$v} = [$j->{t}, $j->{seq}] if $res eq 'ok';
    }
    close $lf;
}

my ($ivm, %sv);
my %n;
for my $r (@rows) {
    my ($kind, $arg) = $r->{live} =~ /^([a-z]+):?(.*)$/;
    my ($s, $why) = ('NONE', '');
    if ($kind eq 'manual') { ($s, $why) = ('MANUAL', $arg) }
    elsif ($kind eq 'strip') {
        ($s, $why) = $seen ? ('GREEN', sprintf('the strip seen %.1f s ago', $state->{age})) : ('RED', $blind);
    }
    elsif ($kind eq 'state') {
        if (!$seen) { ($s, $why) = ('RED', $blind) }
        else {
            my $v = $state;
            for my $k (split /\./, $arg) { $v = ref $v eq 'HASH' ? $v->{$k} : undef }
            ($s, $why) = defined $v ? ('GREEN', "$arg in /state now") : ('NONE', "$arg not in /state now");
        }
    }
    elsif ($kind eq 'route') {
        my ($code) = get($arg, 0);
        ($s, $why) = $code eq '200' ? ('GREEN', "$arg answers 200")
            : $code eq '404' ? ('NONE', "$arg: 404, no data yet") : ('RED', "$arg answers $code");
    }
    elsif ($kind eq 'ht') {
        my ($o, $l) = ($ok{$arg}, $last{$arg});
        if (!$ENV{HT_LOG}) { $why = 'HT_LOG not set' }
        elsif ($l && $l->[1] eq 'no result' && (!$o || $l->[0] > $o->[0]) && fresh($l->[0])) {
            ($s, $why) = ('RED', "seq $l->[2] got no result at " . hm($l->[0]) . ($o ? "; last ok " . hm($o->[0]) : ''));
        }
        elsif ($o && fresh($o->[0])) {
            ($s, $why) = ('GREEN', "ok at " . hm($o->[0]) . " (seq $o->[1])"
                . ($l->[0] > $o->[0] ? "; newest: $l->[1] at " . hm($l->[0]) : ''));
        }
        else { $why = $o ? 'last ok ' . hm($o->[0]) . ', before SINCE' : 'no ok in the log' }
    }
    elsif ($kind eq 'sv') {
        my ($addon, $key) = split /:/, $arg, 2;
        $sv{$addon} //= do {
            my ($newest, $t) = ('', 0);
            for my $f (glob(qq("$wow/WTF/Account/*/SavedVariables/$addon.lua"))) {
                my $m = (stat $f)[9];
                ($newest, $t) = ($f, $m) if $m > $t;
            }
            local $/;
            my $text = '';
            if ($newest && open my $sf, '<', $newest) { $text = <$sf>; close $sf }
            [$t, $text];
        };
        my ($t, $text) = @{$sv{$addon}};
        if (!$t) { $why = "no saved file of $addon" }
        elsif (index($text, qq(["$key"])) < 0) { $why = "$key not in the newest saved file (" . hm($t) . ')' }
        elsif (!fresh($t)) { $why = "saved " . hm($t) . ', before SINCE' }
        else { ($s, $why) = ('GREEN', "$key in the saved file of " . hm($t)) }
    }
    elsif ($kind eq 'ivm') {
        $ivm //= do {
            my $out = `/bin/sh '$repo/tools/diagnostics/installed-vs-main.sh' 2>&1`;
            [$? >> 8, scalar(() = $out =~ /^RED/mg)];
        };
        ($s, $why) = $ivm->[0] == 0 ? ('GREEN', 'installed files = main')
            : $ivm->[0] == 1 ? ('RED', "$ivm->[1] RED line(s) in installed-vs-main.sh")
            : ('RED', 'installed-vs-main.sh could not run');
    }
    else { ($s, $why) = ('RED', "unknown live check $r->{live}") }
    $n{$s}++;
    printf "%-6s %-16s %s\n", $s, $r->{id}, $why;
}
printf "\n%d rows: %s\n", scalar @rows, join(', ', map { "$_ " . ($n{$_} // 0) } qw(GREEN RED NONE MANUAL));
exit($n{RED} ? 1 : 0);
