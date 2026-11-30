#!/usr/bin/perl
# The reader log's events and notes between two Unix times, at their wall time: all but `state`
# and `object` events, and the many "fall back to 3 bits" notes, which are counted at the end.
# The log is the companion's reader.log: one "=== launch <UTC time>" line per start, then lines
# of seconds since that start.
# usage: logspan.pl LOG FROM TO   (Unix seconds)
use strict; use Time::Local;
my ($log, $from, $to) = @ARGV;
die "usage: logspan.pl LOG FROM TO\n" unless defined $to;
my ($base, $fallbacks) = (undef, 0);
open my $h, '<', $log or die "$log: $!\n";
while (<$h>) {
  if (/^=== launch (\d+)-(\d+)-(\d+)T(\d+):(\d+):(\d+)Z/) { $base = timegm($6, $5, $4, $3, $2 - 1, $1); next }
  next unless defined $base && /^\s*([0-9.]+)\s+(event|note)\s+(.*)/;
  my ($t, $kind, $rest) = ($1, $2, $3);
  next if $rest =~ /^(state|object)\b/;
  my $wall = $base + $t;
  next if $wall < $from || $wall > $to;
  if ($rest =~ /fall back to 3 bits/) { $fallbacks++; next }
  my @lt = localtime(int $wall);
  printf "%02d:%02d:%06.3f %s %s\n", @lt[2, 1], $lt[0] + $wall - int($wall), $kind, $rest;
}
print "($fallbacks notes asking the strip to fall back to 3 bits in the span)\n" if $fallbacks;
