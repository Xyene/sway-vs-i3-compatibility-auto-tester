package ExtraTestHelpers;
use strict;
use warnings;
use v5.10;
use Exporter 'import';
use List::Util qw(first);
use Time::HiRes qw(sleep);
use AnyEvent::I3;
use X11::XCB qw(:all);

# NOTE: Do NOT `use i3test;` here — callers control i3_autostart via their own `use i3test`.

our @EXPORT = qw(
    get_tree
    find_con
    find_all_cons
    find_win_con
    ws_shape
    node_shape
    focused_node_info
    ws_output_map
    scratchpad_names
    cmd_result
    cmd_results_all
    send_net_active_window
    normalize_out
    fresh_workspace_on
    open_disposable_window
    unmap_and_wait
);

sub fresh_workspace_on {
    my ($out) = @_;
    i3test::cmd("focus output $out");
    return i3test::fresh_workspace();
}

sub get_tree {
    my $i3 = i3(i3test::get_socket_path());
    return $i3->get_tree->recv;
}

sub normalize_out {
    my ($name) = @_;
    return $name unless defined $name;
    if ($name =~ /^HEADLESS-(\d+)$/) {
        return 'fake-' . ($1 - 1);
    }
    return $name;
}

sub _layout_ch {
    my ($l) = @_;
    return '?' unless defined $l;
    return 'H' if $l eq 'splith';
    return 'V' if $l eq 'splitv';
    return 'T' if $l eq 'tabbed';
    return 'S' if $l eq 'stacked';
    return 'O' if $l eq 'output';
    return 'D' if $l eq 'dockarea';
    return $l;
}

sub node_shape {
    my ($con, %opts) = @_;
    return 'undef' unless defined $con;
    my @kids = @{$con->{nodes} // []};
    if (!@kids) {
        my $label = $con->{name} // ($con->{window} ? "win:$con->{window}" : "con:$con->{id}");
        if ($con->{type} && $con->{type} eq 'floating_con') {
            return 'F[]';
        }
        $label .= '*' if $opts{mark_focus} && $con->{focused};
        return $label;
    }
    my $inner = join(', ', map { node_shape($_, %opts) } @kids);
    if ($con->{type} && $con->{type} eq 'floating_con') {
        return "F[$inner]";
    }
    my $l = _layout_ch($con->{layout});
    my $star = ($opts{mark_focus} && $con->{focused}) ? '*' : '';
    return "${l}${star}[$inner]";
}

sub ws_shape {
    my ($ws_name, %opts) = @_;
    my $ws = i3test::get_ws($ws_name);
    return 'MISSING_WS' unless $ws;
    my $tiling = join(', ', map { node_shape($_, %opts) } @{$ws->{nodes} // []});
    my $tl = _layout_ch($ws->{layout});
    my @fl = @{$ws->{floating_nodes} // []};
    my $res = "${tl}[$tiling]";
    if ($opts{with_floating} && @fl) {
        my $fl_s = join(', ', map { node_shape($_, %opts) } @fl);
        $res .= " float=[$fl_s]";
    }
    return $res;
}

sub find_all_cons {
    my ($node, $pred) = @_;
    $node //= get_tree();
    my @res;
    if ($pred->($node)) {
        push @res, $node;
    }
    for my $k (@{$node->{nodes} // []}, @{$node->{floating_nodes} // []}) {
        push @res, find_all_cons($k, $pred);
    }
    return @res;
}

sub find_con {
    my ($node, $pred) = @_;
    my @all = find_all_cons($node, $pred);
    return $all[0];
}

sub find_win_con {
    my ($title, $tree) = @_;
    $tree //= get_tree();
    return find_con($tree, sub {
        my ($c) = @_;
        return ($c->{window} || $c->{app_id}) && defined($c->{name}) && $c->{name} eq $title;
    });
}

sub _ws_of_path {
    my ($node, $cur_ws, $target_id) = @_;
    $cur_ws = $node->{name} if defined($node->{type}) && $node->{type} eq 'workspace';
    return $cur_ws if $node->{id} == $target_id;
    for my $k (@{$node->{nodes} // []}, @{$node->{floating_nodes} // []}) {
        my $found = _ws_of_path($k, $cur_ws, $target_id);
        return $found if defined $found;
    }
    return undef;
}

sub focused_node_info {
    my $tree = get_tree();
    my $c = find_con($tree, sub { $_[0]->{focused} });
    return undef unless $c;
    return {
        id                   => $c->{id},
        window               => $c->{window},
        name                 => $c->{name},
        type                 => $c->{type},
        layout               => $c->{layout},
        floating             => $c->{floating},
        fullscreen_mode      => $c->{fullscreen_mode},
        rect                 => $c->{rect},
        window_rect          => $c->{window_rect},
        deco_rect            => $c->{deco_rect},
        border               => $c->{border},
        current_border_width => $c->{current_border_width},
        urgent               => $c->{urgent},
        marks                => $c->{marks},
        workspace            => _ws_of_path($tree, undef, $c->{id}),
    };
}

sub ws_output_map {
    my $tree = get_tree();
    my %map;
    for my $out (@{$tree->{nodes} // []}) {
        next if $out->{name} eq '__i3';
        my $oname = normalize_out($out->{name});
        my $content = first { defined($_->{type}) && $_->{type} eq 'con' } @{$out->{nodes} // []};
        my $ws_list = $content ? ($content->{nodes} // []) : [ grep { ($_->{type}//'') eq 'workspace' } @{$out->{nodes} // []} ];
        for my $ws (@$ws_list) {
            $map{$ws->{name}} = $oname;
        }
    }
    return \%map;
}

sub scratchpad_names {
    my $tree = get_tree();
    my $i3root = first { $_->{name} eq '__i3' } @{$tree->{nodes} // []};
    return [] unless $i3root;
    my $scratch = find_con($i3root, sub { ($_[0]->{name}//'') eq '__i3_scratch' });
    return [] unless $scratch;
    my @names;
    for my $fc (@{$scratch->{floating_nodes} // []}, @{$scratch->{nodes} // []}) {
        if ($fc->{window} || $fc->{app_id}) {
            push @names, $fc->{name};
        } else {
            my @leaves = find_all_cons($fc, sub { $_[0]->{window} || $_[0]->{app_id} });
            push @names, map { $_->{name} } @leaves;
        }
    }
    return \@names;
}

sub cmd_result {
    my ($c) = @_;
    my $res = i3test::cmd($c);
    return $res->[0];
}

sub cmd_results_all {
    my ($c) = @_;
    return i3test::cmd($c);
}

sub open_disposable_window {
    my (%args) = @_;
    my $conn = i3test::X11->new;
    my $win = $conn->root->create_child(
        class            => WINDOW_CLASS_INPUT_OUTPUT,
        rect             => ($args{rect} // [ 0, 0, 30, 30 ]),
        background_color => '#c0c0c0',
        event_mask       => [ 'structure_notify' ],
        name             => ($args{name} // 'Disposable'),
    );
    $win->add_hint('input');
    $win->map;
    $conn->flush;
    for (1 .. 40) {
        i3test::sync_with_i3();
        last if find_win_con($args{name} // 'Disposable');
        sleep(0.05);
    }
    return ($conn, $win);
}

sub unmap_and_wait {
    my ($win) = @_;
    $win->unmap;
    i3test::wait_for_unmap($win);
    i3test::sync_with_i3();
}

sub send_net_active_window {
    my ($win) = @_;
    my $id = ref($win) ? $win->id : $win;
    my $root = $i3test::x->get_root_window();
    my $atom = $i3test::x->atom(name => '_NET_ACTIVE_WINDOW')->id;
    my $msg = pack "CCSLLLLLLL",
        CLIENT_MESSAGE,
        32,
        0,
        $id,
        $atom,
        1, 0, 0, 0, 0;
    $i3test::x->send_event(0, $root, EVENT_MASK_SUBSTRUCTURE_REDIRECT | EVENT_MASK_SUBSTRUCTURE_NOTIFY, $msg);
    $i3test::x->flush;
    i3test::sync_with_i3();
}

1;
