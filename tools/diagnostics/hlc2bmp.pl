#!/usr/bin/perl
# HLC1 frame (strip_capture output) -> header line on stderr and a 32-bit BMP on stdout, for
# `hellolink rows`. usage: hlc2bmp.pl < frame.raw > frame.bmp
use strict; binmode STDIN; binmode STDOUT;
local $/; my $d = <STDIN>;
my $at = index($d, "HLC1"); die "no HLC1 frame\n" if $at < 0;
my ($w, $h) = unpack("VV", substr($d, $at + 4, 8));
print STDERR "frame ${w}x${h}\n";
my $px = substr($d, $at + 12, $w * $h * 4);
my $size = 54 + length($px);
print "BM", pack("VvvV", $size, 0, 0, 54), pack("VllvvVVllVV", 40, $w, -$h, 1, 32, 0, length($px), 2835, 2835, 0, 0), $px;
