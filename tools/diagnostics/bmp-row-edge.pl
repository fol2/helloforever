#!/usr/bin/perl
# Row 0 of a top-down 32-bit BMP (hlc2bmp.pl): the last x that is not near-black, and the pixels at
# the given x positions. Shows where a capture's content ends (#392: a window band of an odd height
# was squeezed into h/(h+1) of the frame's width, the rest black).
# usage: bmp-row-edge.pl FILE.bmp [X ...]
use strict; open my $h, '<:raw', $ARGV[0] or die "usage: bmp-row-edge.pl FILE.bmp [X ...]\n"; local $/; my $d = <$h>;
my ($w) = unpack("l", substr($d, 18, 4)); my $p = substr($d, 54);
my $last = -1; for my $x (0 .. $w - 1) { my @c = unpack("C3", substr($p, $x * 4, 3)); $last = $x if (grep { $_ > 24 } @c); }
print "width $w, row 0: last non-black x = $last\n";
my @at = @ARGV > 1 ? @ARGV[1 .. $#ARGV] : (0, int($w / 2), $w - 1);
print join(" ", map { sprintf "%d:%02x%02x%02x", $_, reverse unpack("C3", substr($p, $_ * 4, 3)) } grep { $_ < $w } @at), "\n";
