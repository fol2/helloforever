#!/usr/bin/perl
# Read-only: each row of docs/FEATURES.md against the game Mac now, by its live check. One line a row:
#   GREEN   proved here (the evidence and its time)
#   RED     broken here now: the reader blind, a route that fails, a verb whose newest command got no answer
#   NONE    no evidence here (never run, or not since SINCE): it needs a live run before it counts as proved
#   MANUAL  a check by hand; the line says which
# Exit 0 when no row is RED, 1 when one is, 2 when the check could not run (a prefix that names no row too).
# With STRICT=1 (a gate before orders): 3 when no row is RED but one is NONE, so a row with no proof here holds
# the orders too.
# Usage: live-features.pl [ID-PREFIX...]   e.g. `live-features.pl T- S-`; no prefix: every row
# Environment:
#   HT_LOG  the trading log (the app's file, outside this repo), one JSON object a line, each with `t` (epoch
#           seconds): `{"t":..,"seq":N,"line":"/ht N VERB ..."}` when sent, then `{"t":..,"seq":N,"result":"ok"}`
#           (or another outcome, or `null`: no answer). A result belongs to the last line sent with its seq.
#           Unset: the ht rows are NONE. Set but it does not open or read: exit 2.
#   SINCE   epoch seconds (an install's time): evidence older than it does not count.
#   READER  default http://127.0.0.1:8787.  WOW  default /Applications/World of Warcraft/_forever_.
# No shell: curl and installed-vs-main.sh run by list form. It only reads (GET, files); it never asks /band, which
# changes what the reader keeps. It prints no file path and no name from the saved files.
use strict;
use warnings;
use JSON::PP;
use File::Basename qw(dirname);
use POSIX qw(strftime);

my $repo = dirname(dirname(dirname(__FILE__)));
my $reader = $ENV{READER} || 'http://127.0.0.1:8787';
$reader =~ m{\Ahttps?://[A-Za-z0-9.:\[\]-]+\z} or do { print "ERROR READER must be http(s)://host[:port]\n"; exit 2 };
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
# a check of nothing is no pass
my @none = grep { my $p = $_; !grep { index($_->{id}, $p) == 0 } @rows } @want;
if (@none || !@rows) { print "ERROR no row in docs/FEATURES.md for: @none\n"; exit 2 }

# GET a path of the reader: (HTTP code, body). No shell; the path is checked first.
sub get {
    my ($path) = @_;
    return ('bad path', '') unless $path =~ m{\A/[A-Za-z0-9/_.?=&-]*\z};
    # only these read-only GETs: never /band (it keeps raw frames), an order, or a path curl would rewrite
    return ('not probed', '') unless $path =~ m{\A/(?:state|events|clients|frames|merchant|trade/owned|trade/scan)\z};
    open my $p, '-|', '/usr/bin/curl', '-q', '--noproxy', '*', '-s', '-m', '2', '-w', "\n%{http_code}", "$reader$path" or return ('000', '');
    local $/;
    my $r = <$p> // '';
    close $p;
    my ($text, $code) = $r =~ /\A(.*)\n(\d+)\z/s;
    return ($code // '000', $text // '');
}
sub hash_of { my $j = eval { decode_json($_[0]) }; ref $j eq 'HASH' ? $j : undef }

# The reader's /state, read once.
my ($scode, $sbody) = get('/state');
my $state = $scode eq '200' ? hash_of($sbody) : undef;
my $age = $state && defined $state->{age} && $state->{age} =~ /\A[\d.]+\z/ ? $state->{age} : undef;
my $seen = defined $age && $age < 2;
my $blind = !$state ? "the reader gives no /state (HTTP $scode)"
    : sprintf('the reader is blind: age %s s, condition %s',
        defined $age ? sprintf('%.0f', $age) : '?', $state->{condition} // '?');

# The trading log: per verb, its newest proof and its newest result, in the log's order. By docs/specs/414-contract.md
# (results reused with a second meaning): `none` proves `cancel` (nothing running) and `cached` (not cached), as `ok`
# does; `noanswer` of `ownkeys` (list not whole), `send` and `mail` is a defined outcome, not a verb gone silent.
my %PROOF = (cancel => { none => 1 }, cached => { none => 1 });
my %NOANSWER_DEFINED = map { $_ => 1 } qw(ownkeys send mail);
my (%ok, %last);
if (defined $ENV{HT_LOG}) {
    my $no_log = sub { print "ERROR HT_LOG does not open or read: $!\n"; exit 2 };
    open my $lf, '<', $ENV{HT_LOG} or $no_log->();
    my %verb;
    while (my $l = <$lf>) {
        my $j = hash_of($l) or next;
        next unless defined $j->{seq} && defined $j->{t};
        if (defined $j->{line} && $j->{line} =~ m{^/ht \d+ ([a-z]+)}) { $verb{$j->{seq}} = $1; next }
        next unless exists $j->{result} && !ref $j->{result} && defined(my $v = $verb{$j->{seq}});
        my $res = $j->{result} // 'no answer';
        $last{$v} = [$j->{t}, $res, $j->{seq}, $.];
        $ok{$v} = [$j->{t}, $j->{seq}, $., $res] if $res eq 'ok' || $PROOF{$v}{$res};
    }
    $no_log->() if $lf->error || -d $lf;   # a read that failed; a folder opens, and its read says nothing
    close $lf;
}

my ($ivm, %sv, %n);
for my $r (@rows) {
    my ($kind, $arg) = $r->{live} =~ /^([a-z]+):?(.*)$/;
    $kind //= '';
    my ($s, $why) = ('NONE', '');
    if ($kind eq 'manual') { ($s, $why) = ('MANUAL', $arg) }
    elsif ($kind eq 'strip') {
        ($s, $why) = $seen ? ('GREEN', sprintf('the strip seen %.1f s ago', $age)) : ('RED', $blind);
    }
    elsif ($kind eq 'state') {
        if (!$seen) { ($s, $why) = ('RED', $blind) }
        else {
            my $v = $state;
            for my $k (split /\./, $arg) { $v = ref $v eq 'HASH' ? $v->{$k} : undef }
            $v = undef if ref $v eq 'HASH' && !%$v;   # an empty group is no evidence
            ($s, $why) = defined $v ? ('GREEN', "$arg in /state now") : ('NONE', "$arg not in /state now");
        }
    }
    elsif ($kind eq 'route') {
        my ($code, $body) = get($arg);
        my $j = $code eq '200' && $body ? hash_of($body) : undef;
        my $at = $j && defined $j->{at} && $j->{at} =~ /\A[\d.]+\z/ ? $j->{at} : undef;
        # 404 is "no data yet" only when the reader says so ("no ..."); another 404 is a route gone
        ($s, $why) = $code eq '404' && $body =~ /\Ano / ? ('NONE', "$arg: 404, no data yet")
            : $code ne '200' ? ('RED', "$arg answers $code")
            : defined $at && !fresh($at) ? ('NONE', "$arg: its data of " . hm($at) . ' is before SINCE')
            : ('GREEN', "$arg answers 200" . (defined $at ? ', data of ' . hm($at) : ''));
    }
    elsif ($kind eq 'ht') {
        my ($o, $l) = ($ok{$arg}, $last{$arg});
        if (!defined $ENV{HT_LOG}) { $why = 'HT_LOG not set' }
        elsif ($l && ($l->[1] eq 'no answer' || ($l->[1] eq 'noanswer' && !$NOANSWER_DEFINED{$arg}))
            && fresh($l->[0])) {
            ($s, $why) = ('RED', "seq $l->[2]: $l->[1] at " . hm($l->[0]) . ($o ? '; last proof ' . hm($o->[0]) : ''));
        }
        elsif ($o && fresh($o->[0])) {
            ($s, $why) = ('GREEN', "$o->[3] at " . hm($o->[0]) . " (seq $o->[1])"
                . ($l->[3] > $o->[2] ? "; newest: $l->[1] at " . hm($l->[0]) : ''));
        }
        elsif ($l && fresh($l->[0])) { $why = "seq $l->[2]: $l->[1] at " . hm($l->[0]) . ', a defined outcome, no proof' }
        else { $why = $o ? 'last proof ' . hm($o->[0]) . ', before SINCE' : 'no proof in the log' }
    }
    elsif ($kind eq 'sv') {
        my ($addon, $key) = split /:/, $arg, 2;
        $sv{$addon} //= do {
            my ($newest, $t) = ('', 0);
            for my $f (glob(qq("$wow/WTF/Account/*/SavedVariables/$addon.lua"))) {
                my $m = (stat $f)[9] // 0;
                ($newest, $t) = ($f, $m) if $m > $t;
            }
            local $/;
            my $text = '';
            if ($newest && open my $sf, '<', $newest) { $text = <$sf> // ''; close $sf }
            [$t, $text];
        };
        my ($t, $text) = @{$sv{$addon}};
        if (!$t) { $why = "no saved file of $addon" }
        elsif (index($text, qq(["$key"])) < 0) { $why = "$key not in the newest saved file (" . hm($t) . ')' }
        elsif (!fresh($t)) { $why = 'saved ' . hm($t) . ', before SINCE' }
        else { ($s, $why) = ('GREEN', "$key in the saved file of " . hm($t)) }
    }
    elsif ($kind eq 'ivm') {
        $ivm //= do {
            my ($code, $reds) = (2, 0);
            if (open my $p, '-|', '/bin/sh', "$repo/tools/diagnostics/installed-vs-main.sh") {
                while (<$p>) { $reds++ if /^RED/ }
                close $p;
                $code = $? >> 8;
            }
            [$code, $reds];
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
exit($n{RED} ? 1 : ($ENV{STRICT} // q()) eq q(1) && $n{NONE} ? 3 : 0);
