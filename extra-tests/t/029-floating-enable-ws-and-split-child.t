#!perl
# Divergence #29: floating enable on workspace, floating toggle on floating-split child, and re-floating geometry
# i3: src/floating.c:252-255, 337-390, 463-479 | Sway: sway/commands/floating.c:28-46, sway/tree/container.c:986-987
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

    # 29a: floating enable on focused workspace
    my $ws = fresh_workspace;
    my $a = open_window(name => 'RA');
    cmd 'focus parent';
    my $res = cmd_result('floating enable');
    diag("[#29a] floating enable on workspace: success=$res->{success} shape=" . ws_shape($ws, with_floating => 1));
    ok(!$res->{success} || scalar(@{get_ws($ws)->{floating_nodes}}) == 0, '[#29a] i3 does not float workspace children via focused workspace');

    # 29b: floating toggle on child inside floating split container
    my $ws2 = fresh_workspace;
    my $anc2 = open_window(name => 'ANC29');
    my $fa = open_window(name => 'FA29');
    cmd 'split v';
    my $fb = open_window(name => 'FB29');
    cmd 'layout splith';
    cmd 'focus parent';
    cmd 'floating enable';
    unmap_and_wait($anc2);
    cmd '[title="^FA29$"] focus';
    cmd 'floating toggle';
    my $fl_cnt = scalar(@{get_ws($ws2)->{floating_nodes} // []});
    my $tl_cnt = scalar(@{get_ws($ws2)->{nodes} // []});
    diag("[#29b] after floating toggle on child FA29 inside F[H[FA29,FB29]]: fl_cnt=$fl_cnt tl_cnt=$tl_cnt shape=" . ws_shape($ws2, with_floating => 1));
    is($fl_cnt, 2, '[#29b] i3 extracts FA29 into a 2nd floating container rather than unfloating the whole split');
    is($tl_cnt, 0, '[#29b] no tiling windows created');

    # 29c: re-floating tiled window keeps previous floating geometry
    my $ws3 = fresh_workspace;
    my $rc = open_floating_window(name => 'RC29', rect => [ 50, 60, 200, 150 ]);
    cmd 'move absolute position 120 px 140 px';
    cmd 'resize set 320 px 240 px';
    sync_with_i3;
    cmd 'floating disable';
    cmd 'floating enable';
    sync_with_i3;
    my $after_rect = find_win_con('RC29')->{rect};
    diag("[#29c] after disable+enable: $after_rect->{width}x$after_rect->{height}+$after_rect->{x}+$after_rect->{y}");
    cmp_ok($after_rect->{x}, '<', 200, '[#29c] i3 does not re-center floating window on re-float');

    exit_gracefully($pid);
}

done_testing;
