package LockstepRecorder;

use strict;
use warnings;
use v5.10;

use JSON::XS qw(encode_json);
use Time::HiRes qw(sleep);

my $step_idx = 0;
my $last_assert_idx;
my $last_assert_failed = 0;
my $last_label = '';
my $hooks_installed = 0;
our $in_hook = 0;

sub enabled {
    return defined($ENV{LOCKSTEP_DIR}) && length($ENV{LOCKSTEP_DIR});
}

sub _capture_frame {
    my ($png_path) = @_;
    my $backend = $ENV{LOCKSTEP_BACKEND} // 'sway';
    sleep(0.04);
    if ($backend eq 'i3') {
        my $disp = $ENV{DISPLAY} // ':99';
        my $vsize = $ENV{LOCKSTEP_XVFB_SIZE} // '1280x800';
        system('ffmpeg', '-y', '-loglevel', 'error',
               '-f', 'x11grab', '-video_size', $vsize,
               '-i', $disp, '-frames:v', '1', $png_path);
    } else {
        system('grim', $png_path);
    }
}

sub _append_jsonl {
    my ($file, $obj) = @_;
    my $dir = $ENV{LOCKSTEP_DIR} or return;
    if (open my $fh, '>>:encoding(UTF-8)', "$dir/$file") {
        print $fh encode_json($obj) . "\n";
        close $fh;
    }
}

sub _record_step {
    my (%args) = @_;
    return unless enabled();
    return if $in_hook;
    local $in_hook = 1;

    my $dir = $ENV{LOCKSTEP_DIR};
    $step_idx++;
    my $png = sprintf('%s/frame_%04d.png', $dir, $step_idx);
    _capture_frame($png);

    _append_jsonl('steps.jsonl', {
        idx   => $step_idx,
        frame => sprintf('frame_%04d.png', $step_idx),
        kind  => $args{kind},
        label => $args{label} // '',
        ok    => $args{ok},
    });
    return $step_idx;
}

sub record_open {
    my ($win) = @_;
    return unless enabled();
    my $name = eval { $win->name } // '';
    my $label = length($name) ? "open_window \"$name\"" : 'open_window';
    $last_label = $label;
    return _record_step(kind => 'open', label => $label, ok => undef);
}

sub record_cmd {
    my ($cmd_str) = @_;
    return unless enabled();
    return unless defined($cmd_str);
    my $label = $cmd_str;
    $label =~ s/\s+/ /g;
    $label =~ s/^\s+|\s+$//g;
    return unless length($label);
    return if $label =~ m{^(?:nop\b|exit\b)};
    if ($label =~ m{^workspace\s+/tmp/}) {
        $label = 'fresh workspace';
        return if $last_label eq 'fresh workspace';
    }
    if (length($label) > 72) {
        $label = substr($label, 0, 69) . '...';
    }
    $last_label = $label;
    return _record_step(kind => 'cmd', label => $label, ok => undef);
}

sub install_hooks {
    return if $hooks_installed || !enabled();
    $hooks_installed = 1;

    require Test::Builder;
    no warnings qw(redefine once);

    my $orig_ok = \&Test::Builder::ok;
    *Test::Builder::ok = sub {
        my ($self, $test, $name) = @_;
        my $res = $orig_ok->(@_);
        if (enabled() && !$in_hook) {
            my $lbl = defined($name) ? "$name" : '';
            if ($lbl ne 'Connect to sway-xtest-shim' && $lbl ne 'tick nonce received' && $lbl !~ /^Connect to X11, verify XKB and XTEST/) {
                if (length($lbl) > 72) {
                    $lbl = substr($lbl, 0, 69) . '...';
                }
                my $idx = _record_step(
                    kind  => 'assert',
                    label => $lbl,
                    ok    => $test ? JSON::XS::true : JSON::XS::false,
                );
                $last_assert_idx = $idx if defined $idx;
                $last_assert_failed = $test ? 0 : 1;
                $last_label = $lbl;
            }
        }
        return $res;
    };

    my $orig_diag = \&Test::Builder::diag;
    *Test::Builder::diag = sub {
        my ($self, @msgs) = @_;
        if (enabled() && !$in_hook && defined($last_assert_idx) && $last_assert_failed) {
            my $joined = join('', map { defined($_) ? $_ : '' } @msgs);
            for my $line (split /\r?\n/, $joined) {
                $line =~ s/^\s+|\s+$//g;
                next unless length($line);
                next if $line =~ /^(?:Failed test\b|at \/|Looks like you failed\b)/i;
                _append_jsonl('diag.jsonl', {
                    idx  => $last_assert_idx,
                    line => $line,
                });
            }
        }
        return $orig_diag->(@_);
    };
}

1;
