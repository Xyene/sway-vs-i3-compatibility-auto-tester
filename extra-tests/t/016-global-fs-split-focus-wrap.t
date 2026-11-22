#!perl
# Divergence #16b: Global fullscreen split container + focus_wrapping yes fails to wrap in Sway
# i3: src/tree.c:587-589 | Sway: sway/commands/focus.c:151-163
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use i3test i3_autostart => 0;
use ExtraTestHelpers;

{
    my $cfg = <<'EOT';
font -misc-fixed-medium-r-normal--13-120-75-75-C-70-iso10646-1
focus_wrapping yes
EOT
    my $pid = launch_with_config($cfg);

    my $ws = fresh_workspace;
    my $anc = open_window(name => 'ANC16');
    my $a = open_window(name => 'GA');
    cmd 'split v';
    my $b = open_window(name => 'GB');
    cmd 'layout splith';
    cmd 'focus parent';
    cmd 'fullscreen enable global';
    cmd '[title="^GB$"] focus';
    cmd 'focus right';
    my $after = focused_node_info()->{name};
    diag("[#16b] after focus right from GB in global-fs H[GA, GB]: focused=$after");
    is($after, 'GA', '[#16b] i3 wraps to GA inside global-fullscreen split container');
    cmd '[title="^GA$"] focus parent';
    cmd 'fullscreen disable';

    exit_gracefully($pid);
}

done_testing;
