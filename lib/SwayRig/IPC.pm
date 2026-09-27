package SwayRig::IPC;

use strict;
use warnings;
use v5.10;

use List::Util qw(first);
use JSON::XS ();
require SwayRig::Config;

my $using_fake_outputs = 0;
my @cmd_hooks;

sub using_fake_outputs {
    if (@_) {
        $using_fake_outputs = $_[0] ? 1 : 0;
    }
    return $using_fake_outputs;
}

sub register_cmd_hook {
    my ($cb) = @_;
    push @cmd_hooks, $cb if defined $cb;
}

sub map_headless_to_fake {
    my ($data) = @_;
    my $r = ref($data);
    if ($r eq 'HASH') {
        for my $k (qw(output output_name primary_output)) {
            if (defined($data->{$k}) && !ref($data->{$k}) && $data->{$k} =~ /^HEADLESS-(\d+)$/) {
                $data->{$k} = 'fake-' . ($1 - 1);
            }
        }
        if (defined($data->{name}) && !ref($data->{name}) && $data->{name} =~ /^HEADLESS-(\d+)$/
            && (!defined($data->{type}) || $data->{type} eq 'output'))
        {
            $data->{name} = 'fake-' . ($1 - 1);
        }
        for my $v (values %$data) {
            map_headless_to_fake($v) if ref($v);
        }
    } elsif ($r eq 'ARRAY') {
        for my $item (@$data) {
            map_headless_to_fake($item) if ref($item);
        }
    }
    return $data;
}

sub install_hooks {
    my ($tester) = @_;
    $tester //= do { require Test::Builder; Test::Builder->new() };

    no warnings qw(redefine once);

    my $orig_ae_new = \&AnyEvent::I3::new;
    *AnyEvent::I3::new = sub {
        my ($class, $path) = @_;
        if (!defined($path) && defined($ENV{SWAYSOCK}) && length($ENV{SWAYSOCK})) {
            $path = $ENV{SWAYSOCK};
        }
        return $orig_ae_new->($class, $path);
    };

    my $orig_ae_handle = \&AnyEvent::I3::_handle_i3_message;
    *AnyEvent::I3::_handle_i3_message = sub {
        my ($self, $type, $payload) = @_;
        return unless defined($self->{callbacks}->{$type});
        my $cb = $self->{callbacks}->{$type};
        my $decoded = eval { JSON::XS::decode_json($payload) };
        if ($@) {
            return $orig_ae_handle->($self, $type, $payload);
        }
        map_headless_to_fake($decoded) if $using_fake_outputs;
        $cb->($decoded);
        return if ($type & 0x80000000) == 0x80000000;
        delete $self->{callbacks}->{$type};
    };

    *AnyEvent::I3::get_socket_path = sub {
        return $ENV{SWAYSOCK} if defined($ENV{SWAYSOCK}) && length($ENV{SWAYSOCK});
        return $ENV{I3SOCK}   if defined($ENV{I3SOCK})   && length($ENV{I3SOCK});
        return undef;
    };

    my $orig_util_get_socket_path = \&i3test::Util::get_socket_path;
    *i3test::Util::get_socket_path = sub {
        return $ENV{SWAYSOCK} if defined($ENV{SWAYSOCK}) && length($ENV{SWAYSOCK});
        return $orig_util_get_socket_path->(@_);
    };

    *i3test::get_socket_path = sub {
        return $ENV{SWAYSOCK} if defined($ENV{SWAYSOCK}) && length($ENV{SWAYSOCK});
        return $ENV{I3SOCK}   if defined($ENV{I3SOCK})   && length($ENV{I3SOCK});
        return undef;
    };

    *i3test::events_for = sub {
        my ($subscribecb, $rettype, $eventcbs) = @_;

        my @events;
        $eventcbs //= {};
        if (defined($rettype)) {
            $eventcbs->{$rettype} = sub { push @events, shift };
        }
        my $subscribed = AnyEvent->condvar;
        my $flushed = AnyEvent->condvar;
        $eventcbs->{tick} = sub {
            my ($event) = @_;
            if ($event->{first}) {
                $subscribed->send($event);
            } elsif (!defined($event->{payload}) || $event->{payload} ne 'sway-sync') {
                $flushed->send($event);
            }
        };
        my $i3 = AnyEvent::I3::i3(i3test::get_socket_path(0));
        $i3->connect->recv;
        $i3->subscribe($eventcbs)->recv;
        $subscribed->recv;
        $subscribecb->();
        my $nonce = int(rand(255)) + 1;
        $i3->send_tick($nonce);

        my $tick = $flushed->recv;
        $tester->is_eq($tick->{payload}, $nonce, 'tick nonce received');
        return @events;
    };

    *i3test::get_workspace_names = sub {
        my $i3 = AnyEvent::I3::i3(i3test::get_socket_path());
        my $tree = $i3->get_tree->recv;
        my @cons;
        for my $output (@{$tree->{nodes} // []}) {
            next if $output->{name} eq '__i3';
            my ($ws_list) = SwayRig::Config::output_workspaces($output);
            push @cons, @$ws_list;
        }
        return [ map { $_->{name} } @cons ];
    };

    *i3test::get_output_for_workspace = sub {
        my ($ws_name) = @_;
        my $i3 = AnyEvent::I3::i3(i3test::get_socket_path());
        my $tree = $i3->get_tree->recv;
        for my $output (@{$tree->{nodes} // []}) {
            next if $output->{name} eq '__i3';
            my ($ws_list) = SwayRig::Config::output_workspaces($output);
            if (grep { $_->{name} eq $ws_name } @$ws_list) {
                my $name = $output->{name};
                if ($using_fake_outputs && defined($name) && $name =~ /^HEADLESS-(\d+)$/) {
                    return 'fake-' . ($1 - 1);
                }
                return $name;
            }
        }
        return undef;
    };

    *i3test::get_ws = sub {
        my ($name) = @_;
        my $i3 = AnyEvent::I3::i3(i3test::get_socket_path());
        my $tree = $i3->get_tree->recv;
        my @workspaces;
        for my $output (@{$tree->{nodes} // []}) {
            my ($ws_list) = SwayRig::Config::output_workspaces($output);
            push @workspaces, @$ws_list;
        }
        return first { $_->{name} eq $name } @workspaces;
    };

    *i3test::fresh_workspace = sub {
        my %args = @_;
        if (exists($args{output})) {
            my $i3 = AnyEvent::I3::i3(i3test::get_socket_path());
            my $tree = $i3->get_tree->recv;
            my $headless_name = 'HEADLESS-' . ($args{output} + 1);
            my $fake_name = "fake-$args{output}";
            my $output = first {
                $_->{name} eq $headless_name || $_->{name} eq $fake_name
            } @{$tree->{nodes} // []};
            die "BUG: Could not find output $args{output}" unless defined($output);
            my ($ws_list, $focus) = SwayRig::Config::output_workspaces($output);
            my $focused = $focus->[0];
            my $workspace = defined($focused)
                ? (first { $_->{id} == $focused } @$ws_list)
                : $ws_list->[0];
            if ($workspace) {
                i3test::cmd("workspace $workspace->{name}");
            } else {
                i3test::cmd("focus output $output->{name}");
            }
        }
        my $unused = i3test::get_unused_workspace();
        i3test::cmd("workspace $unused");
        return $unused;
    };

    *i3test::focused_ws = sub {
        my $output = i3test::_focused_output();
        return undef unless defined $output;
        if (defined($output->{current_workspace}) && length($output->{current_workspace})) {
            return $output->{current_workspace};
        }
        my ($ws_list, $focus) = SwayRig::Config::output_workspaces($output);
        if ($focus && @$focus) {
            my $fid = $focus->[0];
            my $by_id = first { $_->{id} == $fid } @$ws_list;
            return $by_id->{name} if $by_id;
        }
        my $by_focus = first { $_->{focused} } @$ws_list;
        return $by_focus->{name} if $by_focus;
        my $first = first { $_->{fullscreen_mode} && $_->{fullscreen_mode} == 1 } @$ws_list;
        return $first ? $first->{name} : undef;
    };

    my $orig_cmd = \&i3test::cmd;
    *i3test::cmd = sub {
        my (@args) = @_;
        @args = map { my $s = $_; $s =~ s/\bfake-(\d+)\b/'HEADLESS-' . ($1 + 1)/ge; $s } @args;
        my $res = $orig_cmd->(@args);
        if (@args && defined($args[0])) {
            for my $hook (@cmd_hooks) {
                $hook->($args[0]);
            }
        }
        return $res;
    };

    my $orig_cmd_nosync = \&i3test::cmd_nosync;
    *i3test::cmd_nosync = sub {
        my (@args) = @_;
        @args = map { my $s = $_; $s =~ s/\bfake-(\d+)\b/'HEADLESS-' . ($1 + 1)/ge; $s } @args;
        my $res = $orig_cmd_nosync->(@args);
        if (@args && defined($args[0])) {
            for my $hook (@cmd_hooks) {
                $hook->($args[0]);
            }
        }
        return $res;
    };

    my $orig_focused_output = \&i3test::focused_output;
    *i3test::focused_output = sub {
        my $name = $orig_focused_output->(@_);
        if ($using_fake_outputs && defined($name) && $name =~ /^HEADLESS-(\d+)$/) {
            return 'fake-' . ($1 - 1);
        }
        return $name;
    };
}

1;
