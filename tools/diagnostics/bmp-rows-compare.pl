#!/usr/bin/perl
# usage: bmp-rows-compare.pl A.bmp B.bmp
# Compares the first rows of two 32-bit top-down BMPs written by hlc2bmp.pl; prints per row the
# number of differing pixels and the first x where the coloured run ends.
use strict;
sub load { my $f = shift; open my $h, '<:raw', $f or die; local $/; my $d = <$h>;
  my ($w, $hh) = unpack("ll", substr($d, 18, 8)); return ($w, abs($hh), substr($d, 54)); }
my ($w1, $h1, $a) = load($ARGV[0]); my ($w2, $h2, $b) = load($ARGV[1]);
print "A ${w1}x$h1  B ${w2}x$h2\n";
for my $y (0 .. ($h1 < 6 ? $h1 - 1 : 5)) {
  my ($diff, $lastA, $lastB) = (0, -1, -1);
  for my $x (0 .. $w1 - 1) {
    my $pa = substr($a, ($y * $w1 + $x) * 4, 3); my $pb = substr($b, ($y * $w2 + $x) * 4, 3);
    $diff++ if $pa ne $pb;
    my @ca = unpack("C3", $pa); my @cb = unpack("C3", $pb);
    $lastA = $x if (grep { $_ > 200 } @ca); $lastB = $x if (grep { $_ > 200 } @cb);
  }
  my $sa = join(" ", map { sprintf "%02x%02x%02x", reverse unpack("C3", substr($a, ($y*$w1+$_)*4, 3)) } 0..11);
  my $sb = join(" ", map { sprintf "%02x%02x%02x", reverse unpack("C3", substr($b, ($y*$w2+$_)*4, 3)) } 0..11);
  print "y=$y diff=$diff lastBright A=$lastA B=$lastB\n  A: $sa\n  B: $sb\n";
}
