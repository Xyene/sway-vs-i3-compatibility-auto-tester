#!perl
# Divergence #49b: mark --replace --toggle foo wipes all other marks in Sway vs only toggles foo in i3
# i3: src/con.c (con_mark_toggle) | Sway: sway/commands/mark.c
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use i3test i3_autostart => 0;
use ExtraTestHelpers;

{
    my $cfg = <<'EOT';
font -misc-fixed-medium-r-normal--13-120-75-75-C-70-iso10646-1
EOT
    my $pid = launch_with_config($cfg);

    my $ws = fresh_workspace;
    my $m1 = open_window(name => 'MK1');
    cmd '[title="^MK1$"] mark foo49';
    cmd '[title="^MK1$"] mark --add bar49';
    cmd '[title="^MK1$"] mark --replace --toggle foo49';
    my $mk1_marks = find_win_con('MK1')->{marks};
    diag("[#49b] MK1 marks after mark foo49 -> mark --add bar49 -> mark --replace --toggle foo49: @$mk1_marks");
    is_deeply($mk1_marks, [ 'bar49' ], '[#49b] i3 only removes foo49 and preserves bar49');

    exit_gracefully($pid);
}

done_testing;
