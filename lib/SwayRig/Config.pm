package SwayRig::Config;

use strict;
use warnings;
use v5.10;

use List::Util qw(first);

sub output_workspaces {
    my ($output) = @_;
    my $content = first { defined($_->{type}) && $_->{type} eq 'con' } @{$output->{nodes} // []};
    if ($content) {
        return ($content->{nodes} // [], $content->{focus} // []);
    }
    my @ws = grep { defined($_->{type}) && $_->{type} eq 'workspace' } @{$output->{nodes} // []};
    return (\@ws, $output->{focus} // []);
}

sub translate_config {
    my ($raw_config, %opts) = @_;
    my @fake_outputs;
    my @out_lines;
    my $has_xwayland = 0;
    my $xwayland_disabled = 0;

    for my $line (split /\r?\n/, $raw_config) {
        if ($line =~ /^\s*fake[-_]outputs\s+(.+?)\s*$/) {
            push @fake_outputs, split /\s*,\s*/, $1;
            next;
        }
        next if $line =~ /^\s*force[-_]xinerama\b/;
        next if $line =~ /^\s*ipc-socket\b/;
        if ($line =~ /^\s*font\s+-/) {
            if ($opts{force_pango_font}) {
                push @out_lines, 'font pango:DejaVu Sans Mono 10';
            }
            next;
        }

        if ($line =~ /^\s*xwayland\s+(\S+)/) {
            $has_xwayland = 1;
            my $mode = lc($1);
            $xwayland_disabled = 1 if $mode eq 'disable' || $mode eq 'no' || $mode eq 'false' || $mode eq '0';
            if ($mode eq 'enable' || $mode eq 'yes' || $mode eq 'true' || $mode eq '1') {
                $line =~ s/^\s*xwayland\s+\S+/xwayland force/;
            }
        }

        $line =~ s/\bfake-(\d+)\b/'HEADLESS-' . ($1 + 1)/ge;
        $line =~ s/^(\s*(?:for_window|assign))\[/$1 \[/;
        push @out_lines, $line;
    }

    unless ($has_xwayland) {
        unshift @out_lines, 'xwayland force';
    }
    unless (grep { /^\s*swaynag_command\b/ } @out_lines) {
        unshift @out_lines, 'swaynag_command true';
    }

    return (join("\n", @out_lines) . "\n", \@fake_outputs, $xwayland_disabled);
}

1;
