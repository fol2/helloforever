#!/usr/bin/perl
# HLC1 frame (strip_capture output) -> header line on stderr and a 32-bit BMP on stdout, for
# `hellolink rows`. usage: hlc2bmp.pl < frame.raw > frame.bmp   (fails on a cut frame)
use strict; binmode STDIN; binmode STDOUT;
local $/; my $d = <STDIN>;
my $at = index($d, "HLC1"); die "no HLC1 frame\n" if $at < 0;
my ($w, $h) = unpack("VV", substr($d, $at + 4, 8));
my $px = substr($d, $at + 12, $w * $h * 4);
die "a cut frame: " . length($px) . " of " . ($w * $h * 4) . " bytes\n" if length($px) != $w * $h * 4;
print STDERR "frame ${w}x${h}\n";
print "BM", pack("VvvV", 54 + length($px), 0, 0, 54), pack("VllvvVVllVV", 40, $w, -$h, 1, 32, 0, length($px), 2835, 2835, 0, 0), $px;
