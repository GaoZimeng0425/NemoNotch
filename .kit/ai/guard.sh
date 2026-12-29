#!/bin/sh
# AI 护栏:Claude Code 执行命令前过一遍。deny = 直接拦;ask = 停下来问用户。
# 先把命令拆成一条条再看,防的是顺手犯错;变量拼接、脚本文件里的命令看不到。
command -v jq >/dev/null || { echo "护栏需要 jq:brew install jq" >&2; exit 2; }
cmd=$(jq -r '.tool_input.command // empty') || { echo "护栏读不懂输入" >&2; exit 2; }
[ -n "$cmd" ] || exit 0
verdict=$(printf '%s' "$cmd" | perl -0777 -e '
  use strict; use warnings;
  my (%deny, %ask);

  sub split_commands {
    my ($c) = @_;
    $c =~ s/\\\n/ /g;
    # 多行输入的正文是文字,不是命令;交给 shell 执行的除外
    $c =~ s{([^\n]*)(?<!<)<<(?!<)-?\s*(["\x27]?)(\w+)\2([^\n]*)\n(.*?\n)??\s*\3(?=\s|\)|\z)}{
      my ($all, $head, $tail) = ($&, $1, $4);
      (my $own = $head) =~ s/.*(?:&&|[;|])//;  # 只看 << 所在的那一条,和它后面的管道
      $own =~ m{(?:^|[\s(/])(?:ba|z)?sh(?=\s|$)} || $tail =~ m{\|\s*(?:\S*/)?(?:ba|z)?sh(?=\s|$)} ? $all : "$head $tail" }gse;
    my (@all, @cur, @inner, $w);
    my $word = sub { push @cur, $w if defined $w; undef $w };
    my $end  = sub { $word->(); push @all, [@cur] if @cur; @cur = () };
    while ($c =~ /\G(?:(?<sp>[ \t]+)|(?<var>\$\{[^}]*\})|(?<sep>[;&|\n(){}\x60]+)|\x27(?<sq>[^\x27]*)\x27|"(?<dq>(?:[^"\\]|\\.)*)"|\\(?<esc>.)|(?<ch>.))/gcs) {
      if (defined $+{sp}) { $word->() }
      elsif (defined $+{sep}) { $end->() }
      elsif (defined $+{ch} && $+{ch} eq "#" && !defined $w) { $c =~ /\G[^\n]*/gc }
      else {
        my %m = %+;
        if (defined $m{dq}) {  # 双引号里的 $(…) 照样会执行
          (my $q = $m{dq}) =~ s/\\.//gs;  # 转义过的不会执行
          push @inner, $1 // $2 while $q =~ /\$\(((?:[^()]|\([^()]*\))*)\)|\x60([^\x60]*)\x60/g;
        }
        $w = ($w // "") . ($m{var} // $m{sq} // $m{dq} // $m{esc} // $m{ch});
      }
    }
    $end->();
    push @all, split_commands($_) for @inner;
    return @all;
  }

  sub git {
    my @a = @_;
    while (@a && $a[0] =~ /^-/) {
      my $o = shift @a;
      my $v = $o =~ /^(?:-[Cc]|--git-dir|--work-tree|--namespace)$/ ? shift @a // "" : "";
      $deny{"不许绕开提交检查"} = 1 if $o eq "-c" && $v =~ /^core\.hookspath=/i;
    }
    my $sub = shift @a // return;
    my @args;
    while (@a) {  # 去掉提交说明之类的选项值
      my $x = shift @a;
      push @args, $x;
      shift @a if $sub =~ /^(?:commit|merge|tag|stash)$/ && $x =~ /^(?:-[a-zA-Z]*[mFCct]|--message|--file)$/;
    }
    my $has = sub { my $re = shift; scalar grep { $_ =~ $re } @args };
    if ($sub =~ /^(?:commit|merge|push)$/ && $has->(qr/^--no-verify$/) or $sub eq "commit" && $has->(qr/^-[abeiopqsvz]*n/)) {
      $deny{"不许跳过提交检查,把检查报的问题修掉"} = 1;
    }
    if ($sub eq "push") {
      $deny{"不许直接强推;确有必要用 --force-with-lease"} = 1 if $has->(qr/^(?:--force|--mirror|-[a-zA-Z]*f[a-zA-Z]*|\+.+)$/);
      $ask{"要改写远端历史"} = 1 if $has->(qr/^--force-with-lease/);
      $ask{"要推送 main,可能触发发版"} = 1 if $has->(qr/^\+?(?:.*:)?(?:refs\/heads\/)?(?:main|master)$/);
    }
    $ask{"可能丢掉没提交的改动"} = 1
      if $sub eq "reset" && $has->(qr/^--hard$/)
      || $sub eq "clean" && $has->(qr/^(?:-[a-zA-Z]*f[a-zA-Z]*|--force)$/)
      || $sub eq "branch" && $has->(qr/^-[a-zA-Z]*D/)
      || $sub eq "stash" && $has->(qr/^(?:drop|clear|pop)$/)
      || $sub eq "checkout" && $has->(qr/^\.$/)
      || $sub eq "restore" && $has->(qr/^\.$/) && !$has->(qr/^(?:--staged|-S)$/);
  }

  sub rm {
    my $deep = grep { /^(?:-[a-zA-Z]*[rR]|--recursive)/ } @_;
    for my $arg (grep { !/^-/ } @_) {
      (my $t = $arg) =~ s/^\$\{HOME\}/\$HOME/;
      $t =~ s{/*\**$}{};
      $t = "/" if $t eq "" && $arg =~ m{^/};
      my $home = qr{~|\$HOME|/Users/[^/]+};
      if ($t =~ m{^(?:$home|/|/[^/]+)$} && $t ne "/tmp") { $deny{"要删的是整个用户目录或系统目录"} = 1 }
      elsif ($deep && $t =~ m{^$home/[^/]+$}) { $ask{"要整个删掉 $t"} = 1 }
    }
  }

  sub inspect {
    my ($text, $depth) = @_;
    return if $depth > 4;
    for my $cmd (split_commands($text)) {
      my @w = @$cmd;
      while (@w) {
        if ($w[0] =~ /^(?:then|do|else|elif|if|while|until|!|time|command|exec|nohup)$/ || $w[0] =~ /^\w+=/) { shift @w }
        elsif ($w[0] eq "env") { shift @w; while (@w && $w[0] =~ /^-/) { my $o = shift @w; shift @w if $o =~ /^-[uCPS]$/ } }
        elsif ($w[0] eq "rtk") { shift @w; shift @w while @w && $w[0] =~ /^(?:-.*|proxy|err|test|summary)$/ }
        elsif ($w[0] =~ /^(?:g?timeout|nice)$/) {
          my $t = shift @w;
          while (@w && $w[0] =~ /^-/) { my $o = shift @w; shift @w if $o =~ /^(?:-[skn]|--signal|--kill-after|--adjustment)$/ }
          shift @w if $t ne "nice";  # 时长
        }
        elsif ($w[0] eq "xargs") { shift @w; while (@w && $w[0] =~ /^-/) { my $o = shift @w; shift @w if $o =~ /^-[nIPL]$/ } }
        else { last }
      }
      next unless @w;
      (my $name = shift @w) =~ s{^.*/}{};
      if ($name =~ /^(?:sh|bash|zsh)$/) {
        for my $i (0 .. $#w - 1) { if ($w[$i] =~ /^-[a-z]*c$/) { inspect($w[$i + 1], $depth + 1); last } }
      }
      elsif ($name eq "eval") { inspect("@w", $depth + 1) }
      elsif ($name eq "git") { git(@w) }
      elsif ($name eq "rm") { rm(@w) }
      elsif ($name eq "sudo") { $deny{"要管理员密码的事交给用户自己做"} = 1 }
      elsif ($name eq "security" && ($w[0] // "") =~ /^(?:delete-|unlock-keychain|set-key|export)/) { $deny{"不许动钥匙串里的证书和密钥"} = 1 }
      elsif ($name eq "tccutil" && ($w[0] // "") eq "reset") { $ask{"会清掉系统授权"} = 1 }
    }
  }

  inspect(scalar(<STDIN>), 0);
  print "deny ", join(";", sort keys %deny) if %deny;
  print "ask ", join(";", sort keys %ask) if %ask && !%deny;
') || { echo "护栏脚本出错,先别执行" >&2; exit 2; }
[ -n "$verdict" ] || exit 0
jq -n --arg d "${verdict%% *}" --arg r "${verdict#* }" \
  '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: $d, permissionDecisionReason: $r}}'
