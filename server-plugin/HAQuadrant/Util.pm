package Plugins::HAQuadrant::Util;

use strict;
use warnings;
use Exporter 'import';
use Time::Local qw(timegm);

our @EXPORT_OK = qw(
    trim sanitizeRotation sanitizeThreshold parseScreensConfig formatValue
    colorForValue backgroundColorForValue relativePriceLevel wattsonLevelForValue
    resolveHAConfig cheapCountdown priceAdvice forecastEntityIds
    forecastRetailPriceEntity currentUsageCost
    parseHADatetime countdownParts formatCountdownText
    $VIRTUAL_COUNTDOWN $VIRTUAL_PRICE_ADVICE $VIRTUAL_CURRENT_COST
);

our $VIRTUAL_COUNTDOWN = 'virtual.cheap_countdown';
our $VIRTUAL_PRICE_ADVICE = 'virtual.price_advice';
our $VIRTUAL_CURRENT_COST = 'virtual.current_cost';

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

# Color names the applet can render (mirrors the COLORS/BG_COLORS tables in
# HAQuadrantUtil.lua). A config line may name one of these in any trailing
# field to force that cell's color.
my %VALID_CELL_COLORS = map { $_ => 1 } qw(
    green orange red blue cyan purple magenta
    value label stale bg panel panelAlt border divider accent clockText
    energyLabel energyPanel energyPanelAlt energyBorder electric gas gaugeOff
);
# Users may type any case, but the applet resolves color tokens
# case-sensitively, so look up case-insensitively and return the canonical
# mixed-case name (panelAlt, clockText, ...).
my %CELL_COLOR_LOOKUP = map { lc($_) => $_ } keys %VALID_CELL_COLORS;

sub _cellColorName {
    my ($value) = @_;
    return undef unless defined $value && !ref $value;
    return $CELL_COLOR_LOOKUP{lc trim($value)};
}

# Trailing cell fields after entity|label|unit|decimals. Numeric fields keep
# their positional low/high meaning (field 5 is low, field 6 is high), a
# valid color name in any trailing field sets the explicit cell color, and
# the literal keyword "color" takes the color name from the next field.
# Unknown names are ignored, so existing lines parse exactly as before.
sub _parseCellOptions {
    my (@fields) = @_;
    my ($low, $high, $color);
    my $expectColor = 0;
    for my $i (0 .. $#fields) {
        my $field = $fields[$i];
        next if $field eq '';
        if ($expectColor) {
            $expectColor = 0;
            $color = _cellColorName($field) unless defined $color;
            next;
        }
        if (lc($field) eq 'color') {
            $expectColor = 1;
            next;
        }
        my $name = _cellColorName($field);
        if (defined $name) {
            $color = $name unless defined $color;
            next;
        }
        my $position = $i + 5;
        if ($position == 5) {
            $low = _numOrUndef($field);
        } elsif ($position == 6) {
            $high = _numOrUndef($field);
        }
    }
    return ($low, $high, $color);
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
        my $maxCells = $current->{type} eq 'wattson' ? 1
            : $current->{type} eq 'clock' ? 2 : 4;
        next if @{ $current->{cells} } >= $maxCells;

        my @fields = map { trim($_) } split /\|/, $line, -1;
        push @fields, '' while @fields < 7;
        my ($entity, $label, $unit, $decimals) = @fields;
        next unless $entity ne '' && $entity ne '-';
        # Clock fields are normal sensor cells only. Structured virtual
        # layouts must not become raw clock, Wattson or Energy values.
        next if $current->{type} eq 'clock' && $entity =~ /^virtual\./;
        next if $current->{type} ne 'quadrants'
            && ($entity eq $VIRTUAL_PRICE_ADVICE || $entity eq $VIRTUAL_CURRENT_COST);

        my ($low, $high, $color) = _parseCellOptions(@fields[4 .. $#fields]);
        push @{ $current->{cells} }, {
            entity   => $entity,
            label    => $label,
            unit     => $unit,
            decimals => ($decimals =~ /^\d+$/) ? 0 + $decimals : 1,
            low      => $low,
            high     => $high,
            color    => $color,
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

sub relativePriceLevel {
    my ($raw) = @_;
    return undef if ref $raw;
    my $value = _numOrUndef($raw);
    return undef unless defined $value && $value >= 0 && $value <= 100;
    return 0 + $value;
}

sub backgroundColorForValue {
    my ($raw, $redMax, $greenMin) = @_;
    $raw      = relativePriceLevel($raw);
    $redMax   = _numOrUndef($redMax);
    $greenMin = _numOrUndef($greenMin);
    return undef unless defined $raw && defined $redMax && defined $greenMin;
    return undef if $redMax >= $greenMin;

    # Higher values mean cheaper electricity: 0 is expensive, 100 is cheap.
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
    my $attr = ref $state->{attributes} eq 'HASH' ? $state->{attributes} : {};
    my $attrUnit = $attr->{unit_of_measurement};
    $unit = $attrUnit
        if $unit eq '' && defined $attrUnit && !ref $attrUnit;
    my $raw = $state->{state};
    if (ref $raw || !defined $raw || $raw eq '' || lc($raw) eq 'unknown' || lc($raw) eq 'unavailable') {
        return { value => '--', unit => $unit, ok => 0, raw => undef, color => undef };
    }
    my $num = _numOrUndef($raw);
    if (defined $num) {
        my $value = sprintf('%.*f', $cell->{decimals}, $num);
        # Dutch UI convention: use a comma as the decimal separator. Keep the
        # numeric raw value untouched for thresholds and calculated cells.
        $value =~ s/\./,/;
        return {
            value => $value,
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
    return undef unless defined $s && !ref $s;
    $s = trim($s);
    return undef unless $s =~ /^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2}):(\d{2})(?:\.\d+)?(Z|[+-]\d{2}:?\d{2})?$/i;
    my ($year, $month, $day, $hour, $minute, $second, $zone) =
        ($1, $2, $3, $4, $5, $6, $7);
    my $epoch = eval { timegm($second, $minute, $hour, $day, $month - 1, $year) };
    return undef unless defined $epoch;
    return $epoch if !defined $zone || uc($zone) eq 'Z';
    return undef unless $zone =~ /^([+-])(\d{2}):?(\d{2})$/;
    my ($sign, $hours, $minutes) = ($1, 0 + $2, 0 + $3);
    return undef if $hours > 23 || $minutes > 59;
    my $offset = $hours * 3600 + $minutes * 60;
    $epoch -= $sign eq '+' ? $offset : -$offset;
    return $epoch;
}

# Public wrapper for cell states: a Home Assistant datetime sensor reports an
# ISO 8601 timestamp, which parseHADatetime turns into a UTC epoch.
sub parseHADatetime {
    my ($s) = @_;
    return _parseIsoUtc($s);
}

# Countdown display contract: days appear only when at least a day remains,
# hours only when at least an hour remains, and minutes always show. Rounding
# follows the existing countdown convention (half-up on whole minutes).
sub countdownParts {
    my ($remainingSeconds) = @_;
    my $seconds = _numOrUndef($remainingSeconds);
    $seconds = 0 unless defined $seconds && $seconds > 0;
    my $totalMinutes = int($seconds / 60 + 0.5);
    my $days    = int($totalMinutes / 1440);
    my $hours   = int(($totalMinutes % 1440) / 60);
    my $minutes = $totalMinutes % 60;
    return ($days, $hours, $minutes);
}

# Composes the localized countdown text from the parts. The caller supplies
# the localized sprintf formats so this helper stays free of LMS imports.
sub formatCountdownText {
    my ($days, $hours, $minutes, $dayFormat, $hourFormat, $minuteFormat) = @_;
    $dayFormat    = '%dd'    unless defined $dayFormat    && $dayFormat ne '';
    $hourFormat   = '%dh'    unless defined $hourFormat   && $hourFormat ne '';
    $minuteFormat = '%d min' unless defined $minuteFormat && $minuteFormat ne '';
    my @parts;
    push @parts, sprintf($dayFormat, $days) if $days > 0;
    push @parts, sprintf($hourFormat, $hours) if $days > 0 || $hours > 0;
    push @parts, sprintf($minuteFormat, $minutes);
    return join(' ', @parts);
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

    my $attr = ref $state->{attributes} eq 'HASH' ? $state->{attributes} : {};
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
    # One point or a flat series cannot identify a cheaper window. Do not
    # turn incomplete or uninformative data into an always-cheap advice.
    return undef unless defined $lowCut && defined $highCut && $lowCut < $highCut;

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
            minutes    => int(($runEnd - $now) / 60 + 0.5),
            band       => 'green',
            color      => 'green',
            low        => $lowCut,
            high       => $highCut,
            window_end => $runEnd,
        };
    }

    for my $i ($idx + 1 .. $#intervals) {
        my $iv = $intervals[$i];
        next if $iv->{start} <= $now;
        if ($iv->{band} eq 'green') {
            return {
                minutes      => int(($iv->{start} - $now) / 60 + 0.5),
                band         => $current->{band},
                color        => $current->{band},
                low          => $lowCut,
                high         => $highCut,
                window_start => $iv->{start},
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

# Related entities are derived from the configured price-series entity. This
# keeps the default meterkast configuration working without hard-coding a
# second set of preferences, while other prefixes can use the same integration.
sub _forecastPrefix {
    my ($forecastEntity) = @_;
    return undef unless defined $forecastEntity && !ref $forecastEntity;
    $forecastEntity = trim($forecastEntity);
    return undef unless $forecastEntity =~ /^sensor\.(.+)_price_forecast_series$/;
    my $prefix = $1;
    return undef unless $prefix =~ /^[a-z0-9_]+$/i;
    return $prefix;
}

sub forecastRetailPriceEntity {
    my ($forecastEntity) = @_;
    my $prefix = _forecastPrefix($forecastEntity);
    return defined $prefix ? "sensor.${prefix}_current_retail_price" : '';
}

sub forecastEntityIds {
    my ($forecastEntity) = @_;
    my $prefix = _forecastPrefix($forecastEntity);
    return {} unless defined $prefix;
    return {
        market_active    => "binary_sensor.${prefix}_cheapest_window_active",
        market_remaining => "sensor.${prefix}_cheapest_window_remaining",
        market_start     => "sensor.${prefix}_cheapest_window_start",
        market_end       => "sensor.${prefix}_cheapest_window_end",
        retail_active    => "binary_sensor.${prefix}_cheapest_window_active_retail",
        retail_start     => "sensor.${prefix}_cheapest_window_start_retail",
        retail_end       => "sensor.${prefix}_cheapest_window_end_retail",
        price_level      => "sensor.${prefix}_combined_score_now",
    };
}

sub _stateFor {
    my ($states, $id) = @_;
    return undef unless defined $id && ref $states eq 'HASH';
    my $state = $states->{$id};
    return ref $state eq 'HASH' ? $state : undef;
}

sub _usableState {
    my ($state) = @_;
    return 0 unless ref $state eq 'HASH';
    my $raw = $state->{state};
    return 0 unless defined $raw && !ref $raw;
    $raw = trim($raw);
    return 0 if $raw eq '' || lc($raw) eq 'unknown' || lc($raw) eq 'unavailable';
    return 1;
}

sub _binaryState {
    my ($state) = @_;
    return undef unless _usableState($state);
    my $raw = lc(trim($state->{state}));
    return 1 if $raw eq 'on' || $raw eq 'true' || $raw eq '1';
    return 0 if $raw eq 'off' || $raw eq 'false' || $raw eq '0';
    return undef;
}

sub _numberState {
    my ($state) = @_;
    return undef unless _usableState($state);
    return _numOrUndef($state->{state});
}

sub _stateUnit {
    my ($state) = @_;
    return undef unless _usableState($state);
    my $attr = ref $state->{attributes} eq 'HASH' ? $state->{attributes} : {};
    my $unit = $attr->{unit_of_measurement};
    return undef unless defined $unit && !ref $unit;
    $unit = trim($unit);
    return length $unit ? $unit : undef;
}

# Return EUR/hour for a consumption power state and a retail price state.
# Units are checked instead of assumed: W and kW are normalized to watts,
# while the retail price must explicitly be EUR/kWh. Negative consumption is
# not a valid usage input; negative retail prices remain meaningful credits.
sub currentUsageCost {
    my ($powerState, $priceState) = @_;
    my $power = _numberState($powerState);
    my $price = _numberState($priceState);
    my $powerUnit = _stateUnit($powerState);
    my $priceUnit = _stateUnit($priceState);
    return undef unless defined $power && defined $price;
    return undef unless defined $powerUnit && defined $priceUnit;
    return undef unless lc($priceUnit) eq 'eur/kwh';

    my $watts;
    if (lc($powerUnit) eq 'w') {
        $watts = $power;
    } elsif (lc($powerUnit) eq 'kw') {
        $watts = $power * 1000;
    } else {
        return undef;
    }
    return undef if $watts < 0;
    return $watts * $price / 1000;
}

sub _timestampState {
    my ($state) = @_;
    return undef unless _usableState($state);
    return _parseIsoUtc($state->{state});
}

sub _directWindow {
    my ($states, $ids, $mode, $now) = @_;
    my $start = _timestampState(_stateFor($states, $ids->{"${mode}_start"}));
    my $end   = _timestampState(_stateFor($states, $ids->{"${mode}_end"}));
    my $activeFlag = _binaryState(_stateFor($states, $ids->{"${mode}_active"}));
    my $remaining = $mode eq 'market'
        ? _numberState(_stateFor($states, $ids->{market_remaining}))
        : undef;
    $remaining = undef if defined $remaining && $remaining < 0;

    if (defined $start && defined $end) {
        return undef if $end <= $start || $end <= $now;
        # The integration computes active from these timestamps. Prefer them
        # over a potentially stale binary flag when both are present.
        return {
            mode      => $mode,
            start     => $start,
            end       => $end,
            active    => ($start <= $now && $now < $end) ? 1 : 0,
            remaining => $remaining,
        };
    }

    # An active binary sensor plus a future end or remaining duration is
    # enough for a cheap-now result. Preserve a known end so it wins over a
    # stale remaining sensor. An inactive flag without a start cannot provide
    # a trustworthy countdown; let the other mode or series fallback handle it.
    return undef unless defined $activeFlag && $activeFlag;
    return undef if defined $end && $end <= $now;
    return undef unless defined $end || defined $remaining;
    return {
        mode      => $mode,
        start     => undef,
        end       => $end,
        active    => 1,
        remaining => $remaining,
    };
}

# Return a small, renderer-independent advice structure. Retail is preferred
# when its window is usable; market is the automatic fallback. The optional
# legacy state keeps existing raw_today/raw_tomorrow configurations working.
sub priceAdvice {
    my ($states, $now, $ids, $legacyState) = @_;
    $now = time() unless defined $now;
    return undef unless ref $states eq 'HASH' && ref $ids eq 'HASH';

    for my $mode (qw(retail market)) {
        my $window = _directWindow($states, $ids, $mode, $now);
        next unless $window;
        my $minutes;
        if ($window->{active}) {
            if (defined $window->{end}) {
                $minutes = int(($window->{end} - $now) / 60 + 0.5);
            } else {
                $minutes = $window->{remaining};
            }
            return {
                advice       => 'cheap',
                color        => 'green',
                minutes      => $minutes,
                window_start => $window->{start},
                window_end   => $window->{end},
                source_mode  => $mode,
            };
        }
        if (defined $window->{start} && $window->{start} > $now) {
            $minutes = int(($window->{start} - $now) / 60 + 0.5);
        }
        return {
            advice       => 'expensive',
            color        => 'red',
            minutes      => $minutes,
            window_start => $window->{start},
            window_end   => $window->{end},
            source_mode  => $mode,
        };
    }

    return undef unless ref $legacyState eq 'HASH';
    my $countdown = cheapCountdown($legacyState, $now);
    return undef unless $countdown;
    my $cheap = defined $countdown->{band} && $countdown->{band} eq 'green';
    return {
        advice       => $cheap ? 'cheap' : 'expensive',
        color        => $countdown->{color},
        minutes      => $countdown->{minutes},
        window_start => $countdown->{window_start},
        window_end   => $countdown->{window_end},
        source_mode  => 'series',
        legacy_band  => $countdown->{band},
    };
}

1;
