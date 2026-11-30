#!/usr/bin/perl
# The reader log's events other than state/object between two Unix times, with their wall time.
# usage: logspan.pl LOG FROM TO
use strict; use Time::Local;
my ($log, $from, $to) = @ARGV; my $base;
open my $h, '<', $log or die;
while (<$h>) {
  if (/^=== launch (\d+)-(\d+)-(\d+)T(\d+):(\d+):(\d+)Z/) { $base = timegm($6, $5, $4, $3, $2 - 1, $1); next }
  next unless defined $base && /^\s*([0-9.]+)\s+(event|note)\s+(.*)/;
  my ($t, $kind, $rest) = ($1, $2, $3);
  next if $rest =~ /^(state|object)\b/ || $rest =~ /fall back to 3 bits/;
  my $wall = $base + $t; next if $wall < $from || $wall > $to;
  my @lt = localtime($wall); printf "%02d:%02d:%02d %s %s\n", @lt[2,1,0], $kind, substr($rest, 0, 120);
}
