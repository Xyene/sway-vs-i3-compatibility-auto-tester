#!perl
# Divergence #45a/c: duplicate for_window rules silently dropped in Sway; runtime mark re-triggers for_window in Sway
# i3: src/config_directives.c, src/assignments.c | Sway: sway/commands/for_window.c, sway/commands/mark.c
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use i3test i3_autostart => 0;
use ExtraTestHelpers;

{
    my $cfg = <<'EOT';
font -misc-fixed-medium-r-normal--13-120-75-75-C-70-iso10646-1
for_window [title="^DUP$"] floating enable
for_window [title="^DUP$"] resize set 200 px 200 px
for_window [title="^DUP$"] move position 100 px 100 px
for_window [title="^DUP$"] move right 50 px
for_window [title="^DUP$"] move right 50 px
for_window [con_mark="^trigmark$"] border none
EOT
    my $pid = launch_with_config($cfg);

    my $ws = fresh_workspace;
    my $dup = open_window(name => 'DUP');
    sync_with_i3;
    my $dx = find_win_con('DUP')->{rect}->{x};
    diag("[#45a] DUP x after two identical move right 50 px rules from 100: $dx");
    is($dx, 200, '[#45a] i3 executes both duplicate for_window rules (100 + 50 + 50 = 200)');

    my $mt = open_window(name => 'MARKTRIG');
    cmd '[title="^MARKTRIG$"] mark trigmark';
    sync_with_i3;
    my $mb = find_win_con('MARKTRIG')->{border};
    diag("[#45c] MARKTRIG border after runtime mark trigmark: $mb");
    isnt($mb, 'none', '[#45c] i3 does not re-run for_window on runtime mark');

    exit_gracefully($pid);
}

done_testing;
