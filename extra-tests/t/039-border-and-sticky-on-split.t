#!perl
# Divergence #39b/c: border on split container succeeds in i3 vs fails in Sway; sticky on split skipped in i3 vs applied in Sway
# i3: src/commands.c:1155-1247, 1528-1531 | Sway: sway/commands/border.c:66-68, sway/commands/sticky.c:26-46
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
    my $b0 = open_window(name => 'B0');
    my $b1 = open_window(name => 'B1');
    cmd 'split v';
    my $b2 = open_window(name => 'B2');
    cmd 'focus parent';
    my $split_con = focused_node_info();

    my $res_border = cmd_result('border pixel 3');
    diag("[#39b] border pixel 3 on split container ($split_con->{type}): success=$res_border->{success}");
    ok($res_border->{success}, '[#39b] i3 succeeds setting border on split container');

    my $res_sticky = cmd_result('sticky enable');
    my $after_split = find_con(get_ws($ws), sub { $_[0]->{id} == $split_con->{id} });
    diag("[#39c] sticky enable on split container: success=$res_sticky->{success} sticky=" . ($after_split->{sticky}//'undef'));
    ok(!$after_split->{sticky}, '[#39c] i3 ignores sticky on windowless split container');

    exit_gracefully($pid);
}

done_testing;
