package SwayRig::X11;

use strict;
use warnings;
use v5.10;

use Scalar::Util qw(blessed);

my @window_conns;
my $last_unmapped_conn;
my @open_window_hooks;

sub reset_window_state {
    @window_conns = ();
    undef $last_unmapped_conn;
}

sub register_open_window_hook {
    my ($cb) = @_;
    push @open_window_hooks, $cb if defined $cb;
}

sub install_hooks {
    no warnings qw(redefine once);

    my $orig_conn_warp = X11::XCB::Connection->can('warp_pointer');
    {
        no warnings qw(redefine prototype);
        *X11::XCB::Connection::warp_pointer = sub {
            my ($self, $src_w, $dst_w, $sx, $sy, $sw, $sh, $dx, $dy) = @_;
            my $res = $orig_conn_warp ? $orig_conn_warp->(@_) : undef;
            if (defined($ENV{WAYLAND_DISPLAY}) && length($ENV{WAYLAND_DISPLAY})
                && defined($dst_w) && $dst_w == $self->get_root_window())
            {
                my $shim_bin = $ENV{SWAY_XTEST_SHIM} // '/rig/bin/sway-xtest-shim';
                if (-x $shim_bin) {
                    require i3test::XTEST;
                    i3test::XTEST::xtest_motion_notify($dx // 0, $dy // 0);
                    i3test::XTEST::_send_cmd('SYNC');
                }
            }
            return $res;
        };
    }

    *i3test::sync_with_i3 = sub {
        my $conn;
        if (@_ == 1 && blessed($_[0]) && $_[0]->isa('X11::XCB::Connection')) {
            $conn = $_[0];
        } else {
            $conn = $i3test::x;
        }

        my $conn_dead = 0;
        if (defined $conn) {
            eval {
                $conn->flush;
                my $c = $conn->get_input_focus;
                $conn->get_input_focus_reply($c->{sequence}) if $c;
            };
            if ($@) {
                $conn_dead = 1;
            }
        }

        my $sock = i3test::get_socket_path();
        if (defined($sock) && -S $sock) {
            eval { AnyEvent::I3::i3($sock)->send_tick('sway-sync')->recv; };
        }

        if (defined($conn) && !$conn_dead) {
            eval {
                $conn->flush;
                my $c = $conn->get_input_focus;
                $conn->get_input_focus_reply($c->{sequence}) if $c;
            };
            if ($@) {
                $conn_dead = 1;
            }
        }

        if ($conn_dead && defined($i3test::x) && defined($conn) && $conn == $i3test::x
            && defined($ENV{DISPLAY}) && length($ENV{DISPLAY}))
        {
            $i3test::x = eval { i3test::X11->new };
        }

        return 1;
    };

    my $orig_open_window = \&i3test::open_window;
    *i3test::open_window = sub {
        my $win;
        if (defined($ENV{DISPLAY}) && length($ENV{DISPLAY}) && @window_conns < 180) {
            my $win_conn = eval { i3test::X11->new };
            if (defined $win_conn) {
                push @window_conns, $win_conn;
                local $i3test::x = $win_conn;
                $win = $orig_open_window->(@_);
            } else {
                $win = $orig_open_window->(@_);
            }
        } else {
            $win = $orig_open_window->(@_);
        }
        my %call_args = (@_ == 1 && ref($_[0]) eq 'HASH') ? %{$_[0]} : @_;
        for my $hook (@open_window_hooks) {
            $hook->($win, \%call_args);
        }
        return $win;
    };

    my $orig_win_unmap = X11::XCB::Window->can('unmap');
    if ($orig_win_unmap) {
        no warnings qw(redefine prototype);
        *X11::XCB::Window::unmap = sub {
            my ($self) = @_;
            $last_unmapped_conn = $self->_conn if blessed($self);
            return $orig_win_unmap->(@_);
        };
    }

    my $orig_wait_for_map = \&i3test::wait_for_map;
    *i3test::wait_for_map = sub {
        my $res;
        if (@_ && blessed($_[0]) && $_[0]->isa('X11::XCB::Window') && $_[0]->_conn) {
            local $i3test::x = $_[0]->_conn;
            $res = $orig_wait_for_map->(@_);
        } else {
            $res = $orig_wait_for_map->(@_);
        }
        i3test::sync_with_i3();
        return $res;
    };

    my $orig_wait_for_unmap = \&i3test::wait_for_unmap;
    *i3test::wait_for_unmap = sub {
        my $conn;
        if (@_ && blessed($_[0]) && $_[0]->isa('X11::XCB::Window') && $_[0]->_conn) {
            $conn = $_[0]->_conn;
        } else {
            $conn = $last_unmapped_conn // $i3test::x;
        }
        eval {
            local $i3test::x = $conn;
            $orig_wait_for_unmap->(@_);
        };
        i3test::sync_with_i3();
        return 1;
    };
}

1;
