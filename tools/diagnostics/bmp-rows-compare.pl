#!/usr/bin/perl
# usage: bmp-rows-compare.pl A.bmp B.bmp
# Compares the first rows (at most 6) of two 32-bit top-down BMPs written by hlc2bmp.pl, over the
# width and height both have; prints per row the number of differing pixels, the last bright x in
# each, and the first 12 colours of each.
use strict;
sub load { my $f = shift; open my $h, '<:raw', $f or die "$f: $!\n"; local $/; my $d = <$h>;
  my ($w, $hh) = unpack("ll", substr($d, 18, 8)); return ($w, abs($hh), substr($d, 54)); }
my ($w1, $h1, $a) = load($ARGV[0]); my ($w2, $h2, $b) = load($ARGV[1]);
my ($w, $h) = ($w1 < $w2 ? $w1 : $w2, $h1 < $h2 ? $h1 : $h2);
print "A ${w1}x$h1  B ${w2}x$h2  (compared: ${w}x" . ($h < 6 ? $h : 6) . ")\n";
for my $y (0 .. ($h < 6 ? $h - 1 : 5)) {
  my ($diff, $lastA, $lastB) = (0, -1, -1);
  for my $x (0 .. $w - 1) {
    my $pa = substr($a, ($y * $w1 + $x) * 4, 3); my $pb = substr($b, ($y * $w2 + $x) * 4, 3);
    $diff++ if $pa ne $pb;
    $lastA = $x if grep { $_ > 200 } unpack("C3", $pa);
    $lastB = $x if grep { $_ > 200 } unpack("C3", $pb);
  }
  my $sa = join(" ", map { sprintf "%02x%02x%02x", reverse unpack("C3", substr($a, ($y*$w1+$_)*4, 3)) } 0 .. ($w1 < 12 ? $w1 - 1 : 11));
  my $sb = join(" ", map { sprintf "%02x%02x%02x", reverse unpack("C3", substr($b, ($y*$w2+$_)*4, 3)) } 0 .. ($w2 < 12 ? $w2 - 1 : 11));
  print "y=$y diff=$diff lastBright A=$lastA B=$lastB\n  A: $sa\n  B: $sb\n";
}
