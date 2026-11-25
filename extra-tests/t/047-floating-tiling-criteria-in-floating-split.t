#!perl
# Divergence #47: [floating] vs [tiling] criteria on leaf windows inside a floating split container
# i3: src/match.c:248-267 | Sway: sway/criteria.c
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
    my $anc = open_window(name => 'ANC47');
    my $a = open_window(name => 'FCA');
    cmd 'split v';
    my $b = open_window(name => 'FCB');
    cmd 'layout splith';
    cmd 'focus parent';
    cmd 'floating enable';
    unmap_and_wait($anc);
    cmd '[floating] border pixel 7';
    cmd '[tiling] border pixel 2';
    sync_with_i3;
    my $ba = find_win_con('FCA')->{current_border_width};
    my $bb = find_win_con('FCB')->{current_border_width};
    diag("[#47] floating split children FCA=$ba FCB=$bb (7=matched [floating], 2=matched [tiling])");
    is($ba, 7, '[#47] i3 matches child FCA under [floating]');
    is($bb, 7, '[#47] i3 matches child FCB under [floating]');

    exit_gracefully($pid);
}

done_testing;
