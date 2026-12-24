use strict;
use warnings;
use Test::More;
use Time::Local qw(timegm);
use lib 'server-plugin';

# The project keeps the deployable folder directly under server-plugin.
# Load it by path, then import from its LMS package name.
require 'HAQuadrant/Util.pm';
Plugins::HAQuadrant::Util->import(qw(
    trim sanitizeRotation sanitizeThreshold parseScreensConfig formatValue
    colorForValue backgroundColorForValue wattsonLevelForValue
    resolveHAConfig cheapCountdown
));

is(trim('  a b  '), 'a b', 'trim');
is(trim(undef), '', 'trim undef');

is(sanitizeRotation(10), 10, 'rotation kept');
is(sanitizeRotation(1), 3, 'rotation clamped low');
is(sanitizeRotation(999), 300, 'rotation clamped high');
is(sanitizeRotation('abc'), 10, 'rotation fallback');
is(sanitizeThreshold('30', 70), 30, 'threshold kept');
is(sanitizeThreshold('-1', 30), 0, 'threshold clamped low');
is(sanitizeThreshold('101', 70), 100, 'threshold clamped high');
is(sanitizeThreshold('abc', 70), 70, 'threshold fallback');

my $cfg = <<'EOF';
# comment
sensor.a | A | % | 0 | 33 | 66
sensor.b | B | min | 0
---
sensor.c | C
sensor.d | D
sensor.e | E
sensor.f | F
EOF
my $screens = parseScreensConfig($cfg);
is(scalar @$screens, 2, 'two screens');
is(scalar @{ $screens->[0]{cells} }, 2, 'first screen two cells');
is(scalar @{ $screens->[1]{cells} }, 4, 'second screen capped at four');
is($screens->[0]{cells}[0]{label}, 'A', 'label parsed');
is($screens->[0]{cells}[0]{low}, 33, 'low parsed');
is($screens->[0]{cells}[0]{high}, 66, 'high parsed');
is($screens->[0]{cells}[1]{decimals}, 0, 'decimals parsed');
is($screens->[0]{cells}[1]{low}, undef, 'missing low is undef');
is($screens->[1]{cells}[0]{decimals}, 1, 'default decimals 1');
is($screens->[1]{cells}[0]{unit}, '', 'missing unit normalized to empty string');
is($screens->[1]{cells}[0]{label}, 'C', 'short cell line keeps its label');

my $clockScreens = parseScreensConfig("clock\n---\nsensor.a | A\n");
is(scalar @$clockScreens, 2, 'clock and quadrant screens');
is($clockScreens->[0]{type}, 'clock', 'clock screen type');
is(scalar @{ $clockScreens->[0]{cells} }, 0, 'clock has no quadrant cells');
is($clockScreens->[1]{type}, 'quadrants', 'quadrant screen type');

my $modeScreens = parseScreensConfig(<<'EOF');
quadrants
sensor.a | A
---
wattson
sensor.power | Power | W | 0 | 300 | 3000
sensor.ignored | Ignored
---
energy
sensor.electricity | Stroom | EUR | 2
sensor.gas | Gas | EUR | 2
sensor.balance | Saldo | EUR | 2
sensor.temperature | Buiten | C | 1
sensor.ignored | Ignored
EOF
is(scalar @$modeScreens, 3, 'quadrants wattson and energy screens parse');
is($modeScreens->[0]{type}, 'quadrants', 'explicit quadrant screen type');
is($modeScreens->[1]{type}, 'wattson', 'wattson screen type');
is(scalar @{ $modeScreens->[1]{cells} }, 1, 'wattson accepts one power cell');
is($modeScreens->[2]{type}, 'energy', 'energy screen type');
is(scalar @{ $modeScreens->[2]{cells} }, 4, 'energy accepts four role cells');
is($modeScreens->[2]{cells}[3]{label}, 'Buiten', 'energy fourth cell is temperature');

is(colorForValue(20, 33, 66), 'green', 'green below low');
is(colorForValue(50, 33, 66), 'orange', 'orange between');
is(colorForValue(90, 33, 66), 'red', 'red above high');
is(colorForValue(50, undef, undef), undef, 'no thresholds no color');
is(colorForValue(undef, 33, 66), undef, 'no value no color');
is(colorForValue(10, 33, undef), 'green', 'single low green');
is(colorForValue(40, 33, undef), 'red', 'single low red');

is(backgroundColorForValue(0, 30, 70), 'red', 'background red at zero');
is(backgroundColorForValue(30, 30, 70), 'red', 'background red at red threshold');
is(backgroundColorForValue(50, 30, 70), 'orange', 'background orange between thresholds');
is(backgroundColorForValue(70, 30, 70), 'green', 'background green at green threshold');
is(backgroundColorForValue(100, 30, 70), 'green', 'background green at hundred');
is(backgroundColorForValue('unknown', 30, 70), undef, 'background unavailable sensor');
is(backgroundColorForValue(50, 70, 30), undef, 'background invalid threshold order');

my $level = wattsonLevelForValue(200, 300, 3000);
is($level->{band}, 0, 'wattson below low uses band zero');
is($level->{color}, 'blue', 'wattson below low is blue');
$level = wattsonLevelForValue(300, 300, 3000);
is($level->{color}, 'blue', 'wattson low boundary is blue');
$level = wattsonLevelForValue(301, 300, 3000);
is($level->{band}, 1, 'wattson just above low uses band one');
is($level->{color}, 'cyan', 'wattson just above low is cyan');
$level = wattsonLevelForValue(1650, 300, 3000);
is($level->{band}, 2, 'wattson midpoint uses band two');
is($level->{color}, 'purple', 'wattson midpoint is purple');
$level = wattsonLevelForValue(2999, 300, 3000);
is($level->{band}, 3, 'wattson near high uses band three');
is($level->{color}, 'magenta', 'wattson near high is magenta');
$level = wattsonLevelForValue(3000, 300, 3000);
is($level->{band}, 4, 'wattson high boundary uses band four');
is($level->{color}, 'red', 'wattson high boundary is red');
is(wattsonLevelForValue(500, undef, undef)->{color}, 'cyan', 'wattson default thresholds');
is(wattsonLevelForValue(500, 3000, 300), undef, 'wattson invalid threshold order');
is(wattsonLevelForValue('unknown', 300, 3000), undef, 'wattson unavailable value');

my $cell = { unit => '', decimals => 1, low => undef, high => undef };
my $f = formatValue({ state => '12.34', attributes => { unit_of_measurement => 'W' } }, $cell);
is($f->{value}, '12.3', 'numeric formatted');
is($f->{unit}, 'W', 'unit from attributes');
ok($f->{ok}, 'ok flag');
is(formatValue(undef, $cell)->{value}, '--', 'missing state placeholder');
is(formatValue({ state => 'unavailable' }, $cell)->{ok}, 0, 'unavailable not ok');
is(formatValue({ state => 'on' }, $cell)->{value}, 'on', 'text state passed through');

my ($url, $token, $mode) = resolveHAConfig('', '', { SUPERVISOR_TOKEN => 'abc' });
is($url, 'http://supervisor/core', 'supervisor url');
is($token, 'abc', 'supervisor token');
is($mode, 'supervisor', 'supervisor mode');
($url, $token, $mode) = resolveHAConfig('http://ha.local:8123/', 'tok', {});
is($url, 'http://ha.local:8123', 'custom url trailing slash removed');
is($mode, 'custom', 'custom mode');
($url, $token, $mode) = resolveHAConfig('', '', {});
is($mode, 'unconfigured', 'unconfigured mode');

# Intervals on 2026-12-20 with values 3, 4, 1, 2.
# Sorted values 1,2,3,4 -> low cut 2, high cut 3.
# Bands: 3 orange, 4 red, 1 green, 2 green.
my $state = {
    attributes => {
        raw_today => [
            { start => '2026-12-20T00:00:00Z', end => '2026-12-20T00:15:00Z', value => 3 },
            { start => '2026-12-20T00:15:00Z', end => '2026-12-20T00:30:00Z', value => 4 },
            { start => '2026-12-20T00:30:00Z', end => '2026-12-20T00:45:00Z', value => 1 },
            { start => '2026-12-20T00:45:00Z', end => '2026-12-20T01:00:00Z', value => 2 },
        ],
    },
};

my $cd = cheapCountdown($state, timegm(0, 20, 0, 20, 11, 2026));
is($cd->{color}, 'red', 'countdown red while expensive');
is($cd->{minutes}, 10, 'minutes until next green block');

$cd = cheapCountdown($state, timegm(0, 10, 0, 20, 11, 2026));
is($cd->{color}, 'orange', 'countdown orange while medium');
is($cd->{minutes}, 20, 'minutes from orange to green');

$cd = cheapCountdown($state, timegm(0, 35, 0, 20, 11, 2026));
is($cd->{color}, 'green', 'countdown green while cheap');
is($cd->{minutes}, 25, 'minutes until green block ends');

ok(!defined cheapCountdown($state, timegm(0, 0, 5, 20, 11, 2026)), 'no current interval');
ok(!defined cheapCountdown(undef, timegm(0, 0, 0, 20, 11, 2026)), 'no state');
ok(!defined cheapCountdown({ attributes => {} }, timegm(0, 0, 0, 20, 11, 2026)), 'no series');

done_testing();
