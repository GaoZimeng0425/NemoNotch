#!/bin/sh
# 给一条命令套总时限(macOS 没有 timeout)。到点先请整组退出,5 秒后强杀,返回 124 并说停在哪。
#   limit.sh <秒> <说明> 命令…
exec perl -e '
  use strict; use POSIX ":sys_wait_h";
  my ($secs, $desc, @cmd) = @ARGV;
  die "用法: limit.sh <正整数秒> <说明> 命令…\n" unless @cmd && $secs =~ /\A[1-9][0-9]*\z/;
  my $pid = fork() // die "fork: $!\n";
  if (!$pid) { setpgrp(0, 0); open(STDIN, "<", "/dev/null"); { exec { $cmd[0] } @cmd; } print STDERR "起不来 $cmd[0]: $!\n"; POSIX::_exit(127) }
  setpgrp($pid, $pid);
  my $stop = sub {
    kill "TERM", -$pid;
    for (1 .. 50) { waitpid($pid, WNOHANG); last unless kill 0, -$pid; select(undef, undef, undef, 0.1) }
    kill "KILL", -$pid;
  };
  $SIG{INT} = sub { $stop->(); exit 130 };
  $SIG{TERM} = $SIG{HUP} = sub { $stop->(); exit 143 };
  my $end = time + $secs;
  while (waitpid($pid, WNOHANG) == 0) {
    if (time >= $end) { print STDERR "⏱  等到上限了($secs 秒),停在:$desc\n"; $stop->(); exit 124 }
    select(undef, undef, undef, 0.1);
  }
  exit(($? & 127) ? 128 + ($? & 127) : $? >> 8);
' -- "$@"
