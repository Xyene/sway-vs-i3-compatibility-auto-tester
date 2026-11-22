#!perl
# Divergence #25: split v on floating window and split none command
# i3: src/tree.c:335-338 | Sway: sway/tree/container.c:1598-1616, sway/commands/split.c:35-51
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
    my $f1 = open_floating_window(name => 'F25_1');
    cmd 'split v';
    my $f2 = open_window(name => 'F25_2');
    sync_with_i3;
    my $tl_cnt = scalar(@{get_ws($ws)->{nodes} // []});
    diag("[#25a] after split v on floating F25_1 then open F25_2: ws tiling count=$tl_cnt shape=" . ws_shape($ws, with_floating => 1));
    is($tl_cnt, 1, '[#25a] i3 ignored split v on floating F25_1 so F25_2 opened tiled on workspace');

    my $ws2 = fresh_workspace;
    my $sn1 = open_window(name => 'SN1');
    my $sn2 = open_window(name => 'SN2');
    cmd 'split v';
    my $res_none = cmd_result('split none');
    diag("[#25b] split none on single-child split V[SN2]: success=$res_none->{success}");
    ok(!$res_none->{success}, '[#25b] i3 does not support split none');

    exit_gracefully($pid);
}

done_testing;
