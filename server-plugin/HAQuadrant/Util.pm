package Plugins::HAQuadrant::Util;

use strict;
use warnings;
use Exporter 'import';
use Time::Local qw(timegm);

our @EXPORT_OK = qw(
    trim sanitizeRotation sanitizeThreshold parseScreensConfig formatValue
    colorForValue backgroundColorForValue wattsonLevelForValue
    resolveHAConfig cheapCountdown $VIRTUAL_COUNTDOWN
);

our $VIRTUAL_COUNTDOWN = 'virtual.cheap_countdown';

sub trim {
    my ($s) = @_;
    return '' unless defined $s;
    $s =~ s/^\s+//;
    $s =~ s/\s+$//;
    return $s;
}

sub sanitizeRotation {
    my ($n) = @_;
    $n = 10 unless defined $n && $n =~ /^\d+$/;
    $n = 3   if $n < 3;
    $n = 300 if $n > 300;
    return 0 + $n;
}

sub sanitizeThreshold {
    my ($value, $default) = @_;
    my $n = _numOrUndef($value);
    $n = defined $default ? $default : 0 unless defined $n;
    $n = 0   if $n < 0;
    $n = 100 if $n > 100;
    return 0 + $n;
}

sub _numOrUndef {
    my ($v) = @_;
    return undef unless defined $v;
    $v = trim($v);
    return undef unless $v =~ /^-?(?:\d+\.?\d*|\.\d+)$/;
    return 0 + $v;
}

sub _newScreen {
    return { cells => [], type => 'quadrants' };
}

sub _screenHasContent {
    my ($screen) = @_;
    return scalar(@{ $screen->{cells} }) || $screen->{type} ne 'quadrants';
}

sub parseScreensConfig {
    my ($text) = @_;
    $text = '' unless defined $text;
    my @screens;
    my $current = _newScreen();

    for my $line (split /\r?\n/, $text) {
        $line = trim($line);
        next if $line eq '' || $line =~ /^#/;
        if ($line eq '---') {
            push @screens, $current if _screenHasContent($current);
            $current = _newScreen();
            next;
        }
        my $requestedType = lc($line);
        if ($requestedType =~ /^(?:quadrants|clock|wattson|energy)$/) {
            push @screens, $current if _screenHasContent($current);
            $current = _newScreen();
            $current->{type} = $requestedType;
            next;
        }
        next if $current->{type} eq 'clock';
        my $maxCells = $current->{type} eq 'wattson' ? 1 : 4;
        next if @{ $current->{cells} } >= $maxCells;

        my @fields = map { trim($_) } split /\|/, $line, -1;
        push @fields, '' while @fields < 6;
        my ($entity, $label, $unit, $decimals, $low, $high) = @fields;
        next unless $entity ne '' && $entity ne '-';

        push @{ $current->{cells} }, {
            entity   => $entity,
            label    => $label,
            unit     => $unit,
            decimals => ($decimals =~ /^\d+$/) ? 0 + $decimals : 1,
            low      => _numOrUndef($low),
            high     => _numOrUndef($high),
        };
    }
    push @screens, $current if _screenHasContent($current);
    return \@screens;
}

sub colorForValue {
    my ($raw, $low, $high) = @_;
    return undef unless defined $raw;
    if (defined $low && defined $high) {
        return 'green'  if $raw <= $low;
        return 'orange' if $raw <= $high;
        return 'red';
    }
    if (defined $low)  { return $raw <= $low  ? 'green' : 'red' }
    if (defined $high) { return $raw <= $high ? 'green' : 'red' }
    return undef;
}

sub backgroundColorForValue {
    my ($raw, $redMax, $greenMin) = @_;
    $raw      = _numOrUndef($raw);
    $redMax   = _numOrUndef($redMax);
    $greenMin = _numOrUndef($greenMin);
    return undef unless defined $raw && defined $redMax && defined $greenMin;
    return undef if $redMax >= $greenMin;

    # This sensor is inverted: 0 means fully expensive, 100 means very cheap.
    return 'red'    if $raw <= $redMax;
    return 'green'  if $raw >= $greenMin;
    return 'orange';
}

sub wattsonLevelForValue {
    my ($raw, $low, $high) = @_;
    $raw  = _numOrUndef($raw);
    $low  = _numOrUndef($low);
    $high = _numOrUndef($high);
    $low  = 300  unless defined $low;
    $high = 3000 unless defined $high;
    return undef unless defined $raw && $low < $high;

    my @colors = qw(blue cyan purple magenta red);
    my $band;
    if ($raw <= $low) {
        $band = 0;
    } elsif ($raw >= $high) {
        $band = 4;
    } else {
        $band = 1 + int(($raw - $low) / ($high - $low) * 3);
        $band = 3 if $band > 3;
    }
    return { band => $band, color => $colors[$band] };
}

sub formatValue {
    my ($state, $cell) = @_;
    my $unit = $cell->{unit};
    if (ref $state ne 'HASH') {
        return { value => '--', unit => $unit, ok => 0, raw => undef, color => undef };
    }
    my $attr = $state->{attributes} || {};
    $unit = $attr->{unit_of_measurement}
        if $unit eq '' && defined $attr->{unit_of_measurement};
    my $raw = $state->{state};
    if (!defined $raw || $raw eq '' || lc($raw) eq 'unknown' || lc($raw) eq 'unavailable') {
        return { value => '--', unit => $unit, ok => 0, raw => undef, color => undef };
    }
    my $num = _numOrUndef($raw);
    if (defined $num) {
        return {
            value => sprintf('%.*f', $cell->{decimals}, $num),
            unit  => $unit,
            ok    => 1,
            raw   => $num,
            color => colorForValue($num, $cell->{low}, $cell->{high}),
        };
    }
    return { value => $raw, unit => $unit, ok => 1, raw => undef, color => undef };
}

sub resolveHAConfig {
    my ($url, $token, $env) = @_;
    $url   = trim($url);
    $token = trim($token);
    if ($url ne '' && $token ne '') {
        $url =~ s{/$}{};
        return ($url, $token, 'custom');
    }
    if (defined $env->{SUPERVISOR_TOKEN} && $env->{SUPERVISOR_TOKEN} ne '') {
        return ('http://supervisor/core', $env->{SUPERVISOR_TOKEN}, 'supervisor');
    }
    return ('', '', 'unconfigured');
}

sub _parseIsoUtc {
    my ($s) = @_;
    return undef unless defined $s;
    return undef unless $s =~ /^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2}):(\d{2})/;
    my $epoch = eval { timegm($6, $5, $4, $3, $2 - 1, $1) };
    return defined $epoch ? $epoch : undef;
}

sub _percentile {
    my ($sorted, $p) = @_;
    my $n = scalar @$sorted;
    return undef unless $n;
    my $rank = int($p * $n + 0.999999);
    $rank = 1 if $rank < 1;
    $rank = $n if $rank > $n;
    return $sorted->[$rank - 1];
}

sub cheapCountdown {
    my ($state, $now) = @_;
    $now = time() unless defined $now;
    return undef unless ref $state eq 'HASH';

    my $attr = $state->{attributes} || {};
    my @intervals;
    for my $key (qw(raw_today raw_tomorrow)) {
        my $series = $attr->{$key};
        next unless ref $series eq 'ARRAY';
        for my $point (@$series) {
            next unless ref $point eq 'HASH';
            my $start = _parseIsoUtc($point->{start});
            my $end   = _parseIsoUtc($point->{end});
            my $value = _numOrUndef($point->{value});
            next unless defined $start && defined $end && defined $value;
            next unless $end > $start;
            push @intervals, { start => $start, end => $end, value => $value };
        }
    }
    return undef unless @intervals;
    @intervals = sort { $a->{start} <=> $b->{start} } @intervals;

    my @values = sort { $a <=> $b } map { $_->{value} } @intervals;
    my $lowCut  = _percentile(\@values, 0.33);
    my $highCut = _percentile(\@values, 0.66);

    for my $iv (@intervals) {
        $iv->{band} = colorForValue($iv->{value}, $lowCut, $highCut) || 'orange';
    }

    my $idx = -1;
    for my $i (0 .. $#intervals) {
        if ($intervals[$i]{start} <= $now && $now < $intervals[$i]{end}) {
            $idx = $i;
            last;
        }
    }
    return undef if $idx < 0;

    my $current = $intervals[$idx];

    if ($current->{band} eq 'green') {
        my $runEnd = $current->{end};
        for my $i ($idx + 1 .. $#intervals) {
            my $iv = $intervals[$i];
            last if $iv->{band} ne 'green';
            last if $iv->{start} > $runEnd;
            $runEnd = $iv->{end} if $iv->{end} > $runEnd;
        }
        return {
            minutes => int(($runEnd - $now) / 60 + 0.5),
            band    => 'green',
            color   => 'green',
            low     => $lowCut,
            high    => $highCut,
        };
    }

    for my $i ($idx + 1 .. $#intervals) {
        my $iv = $intervals[$i];
        next if $iv->{start} <= $now;
        if ($iv->{band} eq 'green') {
            return {
                minutes => int(($iv->{start} - $now) / 60 + 0.5),
                band    => $current->{band},
                color   => $current->{band},
                low     => $lowCut,
                high    => $highCut,
            };
        }
    }

    return {
        minutes => undef,
        band    => $current->{band},
        color   => $current->{band},
        low     => $lowCut,
        high    => $highCut,
    };
}

1;
