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
    colorForValue backgroundColorForValue relativePriceLevel wattsonLevelForValue
    resolveHAConfig cheapCountdown priceAdvice forecastEntityIds
    forecastRetailPriceEntity currentUsageCost
    parseHADatetime countdownParts formatCountdownText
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
is(scalar @{ $clockScreens->[0]{cells} }, 0, 'legacy clock without cells stays empty');
is($clockScreens->[1]{type}, 'quadrants', 'quadrant screen type');

my $clockCells = parseScreensConfig(<<'EOF');
clock
sensor.power | Huidig verbruik | W | 0
sensor.solar | Huidige zonneopbrengst | W | 0
sensor.ignored | Ignored | W | 0
EOF
is(scalar @{ $clockCells->[0]{cells} }, 2, 'clock accepts at most two fields');
is($clockCells->[0]{cells}[0]{entity}, 'sensor.power', 'clock first field entity');
is($clockCells->[0]{cells}[0]{label}, 'Huidig verbruik', 'clock usage label');
is($clockCells->[0]{cells}[0]{unit}, 'W', 'clock usage unit');
is($clockCells->[0]{cells}[0]{decimals}, 0, 'clock usage decimals');
is($clockCells->[0]{cells}[1]{entity}, 'sensor.solar', 'clock second field entity');
is($clockCells->[0]{cells}[1]{label}, 'Huidige zonneopbrengst', 'clock solar label');
my $clockVirtual = parseScreensConfig(<<'EOF');
clock
virtual.price_advice | Stroom | | 0
virtual.current_cost | Kosten nu | | 2
virtual.cheap_countdown | Cheap power | min | 0
sensor.power | Huidig verbruik | W | 0
EOF
is(scalar @{ $clockVirtual->[0]{cells} }, 1, 'structured virtual cells are rejected on clock');
is($clockVirtual->[0]{cells}[0]{entity}, 'sensor.power', 'normal clock cell survives virtual rejection');

# The configuration that reported the one-minute crash on the Touch: a clock
# screen plus a quadrants screen whose third cell is a timestamp entity shown
# as minutes. The plugin must pass the timestamp through as raw text (the
# applet then fits or drops it) instead of dying or inventing a number.
my $reportedConfig = parseScreensConfig(<<'EOF');
clock
sensor.electricity_meter_power_consumption | Huidig verbruik | W | 0
sensor.electricity_meter_power_production | Huidige zonneopbrengst | W | 0
---
quadrants
sensor.electricity_meter_power_consumption | Huidig verbruik | W | 0
sensor.electricity_meter_power_production | Huidige zonneopbrengst | W | 0
sensor.meterkast_energy_price_forecast_eu_nl_combined_window_start | Cheap power | min | 0
EOF
is(scalar @$reportedConfig, 2, 'reported config parses two screens');
is($reportedConfig->[0]{type}, 'clock', 'reported config first screen is clock');
is(scalar @{ $reportedConfig->[0]{cells} }, 2, 'reported clock has two cells');
is($reportedConfig->[1]{type}, 'quadrants', 'reported config second screen is quadrants');
is(scalar @{ $reportedConfig->[1]{cells} }, 3, 'reported quadrants has three cells');
is($reportedConfig->[1]{cells}[2]{entity},
    'sensor.meterkast_energy_price_forecast_eu_nl_combined_window_start',
    'reported timestamp cell entity kept');
is($reportedConfig->[1]{cells}[2]{unit}, 'min', 'reported timestamp cell unit');
is($reportedConfig->[1]{cells}[2]{decimals}, 0, 'reported timestamp cell decimals');

# Explicit per-cell color override in the config line. A valid color name in
# any trailing field sets the color; the keyword "color" takes the name from
# the next field; numeric fields keep their positional low/high meaning.
my $colorConfig = parseScreensConfig(<<'EOF');
quadrants
sensor.meterkast_electricity_meter_current_energy_cost | Huidige kosten | EUR | 2 | green
sensor.a | A | W | 0 | color | red
sensor.b | B | W | 0 | 100 | 200 | blue
sensor.c | C | W | 0 | 100 | 200
EOF
is(scalar @{ $colorConfig->[0]{cells} }, 4, 'color config parses four cells');
my $cc = $colorConfig->[0]{cells};
is($cc->[0]{color}, 'green', 'color name in the low position sets the override');
is($cc->[0]{low}, undef, 'color name does not become a low threshold');
is($cc->[0]{decimals}, 2, 'color line keeps its decimals');
is($cc->[0]{entity}, 'sensor.meterkast_electricity_meter_current_energy_cost',
    'color line keeps its entity');
is($cc->[1]{color}, 'red', 'color keyword takes the name from the next field');
is($cc->[2]{color}, 'blue', 'color name after low and high sets the override');
is($cc->[2]{low}, 100, 'color line keeps its low threshold');
is($cc->[2]{high}, 200, 'color line keeps its high threshold');
is($cc->[3]{color}, undef, 'line without a color name has no override');
is($cc->[3]{low}, 100, 'plain line keeps its low threshold');
is($cc->[3]{high}, 200, 'plain line keeps its high threshold');

my $colorEdge = parseScreensConfig(<<'EOF');
quadrants
sensor.d | D | W | 0 | | 200
sensor.e | E | W | 0 | notacolor
sensor.f | F | W | 0 | GREEN
sensor.g | G | W | 0 | color
EOF
my $ce = $colorEdge->[0]{cells};
is($ce->[0]{low}, undef, 'empty low stays undef with a high threshold');
is($ce->[0]{high}, 200, 'positional high survives an empty low');
is($ce->[0]{color}, undef, 'empty low does not invent a color');
is($ce->[1]{color}, undef, 'unknown color name is ignored');
is($ce->[1]{low}, undef, 'unknown name does not become a threshold');
is($ce->[2]{color}, 'green', 'color names are case-insensitive');
is($ce->[3]{color}, undef, 'trailing color keyword without a name is ignored');

# Mixed-case applet tokens must survive the round trip: the plugin returns
# the canonical name because the applet resolves color tokens
# case-sensitively.
my $colorCase = parseScreensConfig(<<'EOF');
quadrants
sensor.h | H | W | 0 | panelAlt
sensor.i | I | W | 0 | CLOCKTEXT
sensor.j | J | W | 0 | GaugeOff
sensor.k | K | W | 0 | energyPanelAlt
EOF
my $ccase = $colorCase->[0]{cells};
is($ccase->[0]{color}, 'panelAlt', 'mixed-case token keeps its canonical case');
is($ccase->[1]{color}, 'clockText', 'uppercase input maps to the canonical token');
is($ccase->[2]{color}, 'gaugeOff', 'capitalized input maps to the canonical token');
is($ccase->[3]{color}, 'energyPanelAlt', 'energy token keeps its canonical case');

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
is(join(',', map { $_->{label} } @{ $modeScreens->[2]{cells} }),
    'Stroom,Gas,Saldo,Buiten',
    'energy keeps left primary, right primary, balance, temperature order');

open my $forecastFh, '<', 'examples/forecast.conf' or die $!;
my $forecastText = do { local $/; <$forecastFh> };
close $forecastFh;
my $forecastScreens = parseScreensConfig($forecastText);
is(scalar @$forecastScreens, 2, 'actionable default has clock and one price screen');
is($forecastScreens->[0]{type}, 'clock', 'forecast default starts with clock');
is(scalar @{ $forecastScreens->[0]{cells} }, 2, 'forecast default clock has two fields');
is($forecastScreens->[0]{cells}[0]{entity}, 'sensor.electricity_meter_power_consumption',
    'default clock shows current consumption');
is($forecastScreens->[0]{cells}[0]{label}, 'Huidig verbruik', 'default clock usage label is Dutch');
is($forecastScreens->[0]{cells}[0]{unit}, 'W', 'default clock usage is watts');
is($forecastScreens->[0]{cells}[0]{decimals}, 0, 'default clock usage has whole watts');
is($forecastScreens->[0]{cells}[1]{entity}, 'sensor.electricity_meter_power_production',
    'default clock shows current solar production');
is($forecastScreens->[0]{cells}[1]{label}, 'Huidige zonneopbrengst', 'default clock solar label is Dutch');
is($forecastScreens->[0]{cells}[1]{unit}, 'W', 'default clock solar production is watts');
is($forecastScreens->[0]{cells}[1]{decimals}, 0, 'default clock solar production has whole watts');
is(scalar @{ $forecastScreens->[1]{cells} }, 4, 'forecast action screen has four cells');
is($forecastScreens->[1]{cells}[0]{entity}, 'virtual.price_advice',
    'forecast action screen uses new advice cell');
is($forecastScreens->[1]{cells}[1]{entity},
    'sensor.meterkast_energy_price_forecast_eu_nl_current_retail_price',
    'actionable default includes the current retail price');
is($forecastScreens->[1]{cells}[1]{unit}, '', 'forecast price unit comes from HA');
is($forecastScreens->[1]{cells}[1]{decimals}, 4, 'forecast price uses four decimals');
is($forecastScreens->[1]{cells}[2]{entity}, 'sensor.electricity_meter_power_consumption',
    'actionable default replaces active tariff with current usage');
is($forecastScreens->[1]{cells}[2]{label}, 'Huidig gebruik',
    'current usage has a Dutch label');
is($forecastScreens->[1]{cells}[2]{unit}, 'W',
    'current usage is displayed in watts');
is($forecastScreens->[1]{cells}[2]{decimals}, 0,
    'current usage defaults to whole watts');
is($forecastScreens->[1]{cells}[3]{entity}, 'virtual.current_cost',
    'actionable default includes current usage cost');
is($forecastScreens->[1]{cells}[3]{label}, 'Kosten nu',
    'current usage cost has a Dutch actionable label');
is($forecastScreens->[1]{cells}[3]{decimals}, 2,
    'current usage cost uses two decimals');
is($forecastScreens->[1]{cells}[3]{unit}, '',
    'current usage cost supplies its localized unit');

open my $forecastAllFh, '<', 'examples/forecast-all.conf' or die $!;
my $forecastAllText = do { local $/; <$forecastAllFh> };
close $forecastAllFh;
my $forecastAllScreens = parseScreensConfig($forecastAllText);
is(scalar @$forecastAllScreens, 18, 'full forecast example has eighteen screens');
is($forecastAllScreens->[0]{type}, 'clock', 'full forecast example starts with clock');
my @expectedForecastEntities = qw(
    binary_sensor.meterkast_energy_price_forecast_eu_nl_cheapest_window_active
    binary_sensor.meterkast_energy_price_forecast_eu_nl_cheapest_window_active_retail
    binary_sensor.meterkast_energy_price_forecast_eu_nl_combined_window_active
    binary_sensor.meterkast_energy_price_forecast_eu_nl_greenest_window_active
    binary_sensor.meterkast_energy_price_forecast_eu_nl_published_prices_missing
    sensor.daily_power_production
    sensor.electricity_meter_active_tariff
    sensor.electricity_meter_current_phase_l1
    sensor.electricity_meter_current_phase_l2
    sensor.electricity_meter_current_phase_l3
    sensor.electricity_meter_energy_consumption_tarif_1
    sensor.electricity_meter_energy_consumption_tarif_2
    sensor.electricity_meter_energy_production_tarif_1
    sensor.electricity_meter_energy_production_tarif_2
    sensor.electricity_meter_power_consumption
    sensor.electricity_meter_power_consumption_phase_l1
    sensor.electricity_meter_power_consumption_phase_l2
    sensor.electricity_meter_power_consumption_phase_l3
    sensor.electricity_meter_power_production
    sensor.electricity_meter_power_production_phase_l1
    sensor.electricity_meter_power_production_phase_l2
    sensor.electricity_meter_power_production_phase_l3
    sensor.electricity_meter_voltage_phase_l1
    sensor.electricity_meter_voltage_phase_l2
    sensor.electricity_meter_voltage_phase_l3
    sensor.electricity_meter_voltage_sags_phase_l1
    sensor.electricity_meter_voltage_sags_phase_l2
    sensor.electricity_meter_voltage_sags_phase_l3
    sensor.electricity_meter_voltage_swells_phase_l1
    sensor.electricity_meter_voltage_swells_phase_l2
    sensor.electricity_meter_voltage_swells_phase_l3
    sensor.energy_grid_electricity_meter_power_consumption_electricity_meter_power_production_net_power
    sensor.meterkast_energy_price_forecast_eu_nl_allowed_horizon
    sensor.meterkast_energy_price_forecast_eu_nl_api_key_status
    sensor.meterkast_energy_price_forecast_eu_nl_cheaper_day_decision
    sensor.meterkast_energy_price_forecast_eu_nl_cheapest_window_average_price
    sensor.meterkast_energy_price_forecast_eu_nl_cheapest_window_average_retail_price
    sensor.meterkast_energy_price_forecast_eu_nl_cheapest_window_end
    sensor.meterkast_energy_price_forecast_eu_nl_cheapest_window_end_retail
    sensor.meterkast_energy_price_forecast_eu_nl_cheapest_window_remaining
    sensor.meterkast_energy_price_forecast_eu_nl_cheapest_window_start
    sensor.meterkast_energy_price_forecast_eu_nl_cheapest_window_start_retail
    sensor.meterkast_energy_price_forecast_eu_nl_co2_forecast_series
    sensor.meterkast_energy_price_forecast_eu_nl_combined_score_now
    sensor.meterkast_energy_price_forecast_eu_nl_combined_window_end
    sensor.meterkast_energy_price_forecast_eu_nl_combined_window_start
    sensor.meterkast_energy_price_forecast_eu_nl_current_co2_intensity
    sensor.meterkast_energy_price_forecast_eu_nl_current_price
    sensor.meterkast_energy_price_forecast_eu_nl_current_retail_price
    sensor.meterkast_energy_price_forecast_eu_nl_forecast_accuracy
    sensor.meterkast_energy_price_forecast_eu_nl_forecast_quality
    sensor.meterkast_energy_price_forecast_eu_nl_greenest_window_average_co2
    sensor.meterkast_energy_price_forecast_eu_nl_greenest_window_end
    sensor.meterkast_energy_price_forecast_eu_nl_greenest_window_remaining
    sensor.meterkast_energy_price_forecast_eu_nl_greenest_window_start
    sensor.meterkast_energy_price_forecast_eu_nl_last_api_update
    sensor.meterkast_energy_price_forecast_eu_nl_price_forecast_series
    sensor.meterkast_energy_price_forecast_eu_nl_price_source
    sensor.meterkast_energy_price_forecast_eu_nl_used_horizon
);
my @fullForecastEntities;
my $fullAdviceCells = 0;
my $maxQuadrantCells = 0;
for my $screen (@$forecastAllScreens) {
    next unless $screen->{type} eq 'quadrants';
    my $cellCount = scalar @{ $screen->{cells} };
    $maxQuadrantCells = $cellCount if $cellCount > $maxQuadrantCells;
    for my $cell (@{ $screen->{cells} }) {
        $fullAdviceCells++ if $cell->{entity} eq 'virtual.price_advice';
        push @fullForecastEntities, $cell->{entity}
            if $cell->{entity} =~ /^(?:sensor|binary_sensor)\./;
    }
}
ok($maxQuadrantCells <= 4, 'full forecast screens never exceed four cells');
is($fullAdviceCells, 1, 'full forecast example adds one localized advice cell');
is_deeply([sort @fullForecastEntities], \@expectedForecastEntities,
    'all 59 supplied entities are active exactly once in the full example');

my $restrictedAdvice = parseScreensConfig(
    "wattson\nvirtual.price_advice | Stroom | | 0\n---\nenergy\nvirtual.price_advice | Stroom | | 0\n"
);
is(scalar @{ $restrictedAdvice->[0]{cells} }, 0,
    'price advice is rejected on wattson');
is(scalar @{ $restrictedAdvice->[1]{cells} }, 0,
    'price advice is rejected on energy');

my $restrictedCost = parseScreensConfig(
    "wattson\nvirtual.current_cost | Kosten nu | | 2\n---\nenergy\nvirtual.current_cost | Kosten nu | | 2\n"
);
is(scalar @{ $restrictedCost->[0]{cells} }, 0,
    'current cost is rejected on wattson');
is(scalar @{ $restrictedCost->[1]{cells} }, 0,
    'current cost is rejected on energy');

is(colorForValue(20, 33, 66), 'green', 'green below low');
is(colorForValue(50, 33, 66), 'orange', 'orange between');
is(colorForValue(90, 33, 66), 'red', 'red above high');
is(colorForValue(50, undef, undef), undef, 'no thresholds no color');
is(colorForValue(undef, 33, 66), undef, 'no value no color');
is(colorForValue(10, 33, undef), 'green', 'single low green');
is(colorForValue(40, 33, undef), 'red', 'single low red');

is(relativePriceLevel(0), 0, 'relative price accepts expensive zero');
is(relativePriceLevel(50), 50, 'relative price accepts midpoint');
is(relativePriceLevel(100), 100, 'relative price accepts cheap hundred');
is(relativePriceLevel('65'), 65, 'relative price accepts a numeric HA string');
is(relativePriceLevel('65.5'), 65.5, 'relative price preserves fractions');
ok(!defined relativePriceLevel(-1), 'relative price rejects below zero');
ok(!defined relativePriceLevel(101), 'relative price rejects above hundred');
ok(!defined relativePriceLevel('unknown'), 'relative price rejects unknown');
ok(!defined relativePriceLevel([]), 'relative price rejects malformed input');

is(backgroundColorForValue(0, 30, 70), 'red', 'background red at zero');
is(backgroundColorForValue(30, 30, 70), 'red', 'background red at red threshold');
is(backgroundColorForValue(50, 30, 70), 'orange', 'background orange between thresholds');
is(backgroundColorForValue(70, 30, 70), 'green', 'background green at green threshold');
is(backgroundColorForValue(100, 30, 70), 'green', 'background green at hundred');
is(backgroundColorForValue('unknown', 30, 70), undef, 'background unavailable sensor');
ok(!defined backgroundColorForValue(-1, 30, 70), 'background rejects below zero');
ok(!defined backgroundColorForValue(101, 30, 70), 'background rejects above hundred');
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

# Keep the semantic sequence stable when the Lua palette or gauge geometry
# changes. The renderer maps these names to its modern RGBA colors.
my @wattsonValues = (200, 301, 1650, 2999, 3000);
my @wattsonLevels = map { wattsonLevelForValue($_, 300, 3000) } @wattsonValues;
is(join(',', map { $_->{band} } @wattsonLevels), '0,1,2,3,4',
    'wattson semantic band sequence remains zero through four');
is(join(',', map { $_->{color} } @wattsonLevels),
    'blue,cyan,purple,magenta,red',
    'wattson semantic color sequence remains synchronized');

my $cell = { unit => '', decimals => 1, low => undef, high => undef };
my $f = formatValue({ state => '12.34', attributes => { unit_of_measurement => 'W' } }, $cell);
is($f->{value}, '12,3', 'numeric formatted');
is($f->{unit}, 'W', 'unit from attributes');
ok($f->{ok}, 'ok flag');
my $commaCell = { unit => '', decimals => 4, low => undef, high => undef };
is(formatValue({ state => '0.1234', attributes => {} }, $commaCell)->{value},
    '0,1234', 'Dutch decimal comma is used for numeric display');
$commaCell->{decimals} = 2;
is(formatValue({ state => '-0.5', attributes => {} }, $commaCell)->{value},
    '-0,50', 'Dutch decimal comma preserves negative values');
is(formatValue(undef, $cell)->{value}, '--', 'missing state placeholder');
is(formatValue({ state => 'unavailable' }, $cell)->{ok}, 0, 'unavailable not ok');
is(formatValue({ state => 'on' }, $cell)->{value}, 'on', 'text state passed through');
my $tsCell = { unit => 'min', decimals => 0, low => undef, high => undef };
# formatValue itself still passes text through; the plugin intercepts ISO
# datetime states before formatValue and renders them as countdowns
# (covered in t/02-plugin-load.t).
my $tsFormatted = formatValue(
    { state => '2026-12-28 16:00:00+01:00', attributes => {} }, $tsCell,
);
is($tsFormatted->{value}, '2026-12-28 16:00:00+01:00',
    'timestamp entity state passes through as raw text');
is($tsFormatted->{unit}, 'min', 'timestamp cell keeps its configured unit');
ok($tsFormatted->{ok}, 'timestamp cell is ok');
is($tsFormatted->{color}, undef, 'timestamp cell has no threshold color');
for my $badAttributes ([], 'broken', 42) {
    my $formatted = formatValue({ state => '12.34', attributes => $badAttributes }, $cell);
    is($formatted->{value}, '12,3', 'malformed attributes do not abort formatting');
    is($formatted->{unit}, '', 'malformed attributes do not invent a unit');
}
my $malformedRaw = formatValue({ state => [], attributes => {} }, $cell);
is($malformedRaw->{value}, '--', 'non-scalar HA state uses the placeholder');
is($malformedRaw->{ok}, 0, 'non-scalar HA state is not ok');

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
is($cd->{window_start}, timegm(0, 30, 0, 20, 11, 2026),
    'expensive series includes the next green window start');

$cd = cheapCountdown($state, timegm(0, 10, 0, 20, 11, 2026));
is($cd->{color}, 'orange', 'countdown orange while medium');
is($cd->{minutes}, 20, 'minutes from orange to green');
is($cd->{window_start}, timegm(0, 30, 0, 20, 11, 2026),
    'orange series also includes the next green window start');

$cd = cheapCountdown($state, timegm(0, 35, 0, 20, 11, 2026));
is($cd->{color}, 'green', 'countdown green while cheap');
is($cd->{minutes}, 25, 'minutes until green block ends');
is($cd->{window_end}, timegm(0, 0, 1, 20, 11, 2026),
    'cheap series includes the contiguous green run end');

ok(!defined cheapCountdown($state, timegm(0, 0, 5, 20, 11, 2026)), 'no current interval');
ok(!defined cheapCountdown(undef, timegm(0, 0, 0, 20, 11, 2026)), 'no state');
ok(!defined cheapCountdown({ attributes => {} }, timegm(0, 0, 0, 20, 11, 2026)), 'no series');
ok(!defined cheapCountdown({ attributes => [] }, timegm(0, 0, 0, 20, 11, 2026)),
    'malformed series attributes fall back safely');
my $singlePointState = {
    attributes => {
        raw_today => [
            { start => '2026-12-20T00:00:00Z', end => '2026-12-20T01:00:00Z', value => 99 },
        ],
    },
};
ok(!defined cheapCountdown($singlePointState, timegm(0, 20, 0, 20, 11, 2026)),
    'one price point cannot invent cheap advice');
my $flatSeriesState = {
    attributes => {
        raw_today => [
            { start => '2026-12-20T00:00:00Z', end => '2026-12-20T00:30:00Z', value => 5 },
            { start => '2026-12-20T00:30:00Z', end => '2026-12-20T01:00:00Z', value => 5 },
        ],
    },
};
ok(!defined cheapCountdown($flatSeriesState, timegm(0, 20, 0, 20, 11, 2026)),
    'a flat series has no measurable cheap window');
ok(!defined priceAdvice({}, timegm(0, 20, 0, 20, 11, 2026), {}, $singlePointState),
    'single-point series produces no price advice');

sub haState {
    my ($value) = @_;
    return { state => $value, attributes => {} };
}

sub unitState {
    my ($value, $unit) = @_;
    return { state => $value, attributes => { unit_of_measurement => $unit } };
}

is(currentUsageCost(unitState('2000', 'W'), unitState('0.25', 'EUR/kWh')),
    0.5, '2000 W at 0.25 EUR/kWh costs 0.50 EUR per hour');
is(currentUsageCost(unitState('2', 'kW'), unitState('0.25', 'EUR/kWh')),
    0.5, 'kW consumption is normalized to watts');
is(currentUsageCost(unitState('0', 'W'), unitState('0.25', 'EUR/kWh')),
    0, 'zero consumption has a valid zero cost');
is(currentUsageCost(unitState('2000', 'W'), unitState('-0.25', 'EUR/kWh')),
    -0.5, 'negative retail prices remain visible as credits');
ok(!defined currentUsageCost(undef, unitState('0.25', 'EUR/kWh')),
    'missing power state has no cost fallback value');
ok(!defined currentUsageCost(unitState('unknown', 'W'), unitState('0.25', 'EUR/kWh')),
    'unknown power state has no cost fallback value');
ok(!defined currentUsageCost(unitState('2000', ''), unitState('0.25', 'EUR/kWh')),
    'missing power unit is not guessed');
ok(!defined currentUsageCost(unitState('2000', 'V'), unitState('0.25', 'EUR/kWh')),
    'wrong power unit is rejected');
ok(!defined currentUsageCost(unitState('-1', 'W'), unitState('0.25', 'EUR/kWh')),
    'negative consumption is rejected');
ok(!defined currentUsageCost(unitState('2000', 'W'), unitState('0.25', 'EUR/MWh')),
    'wrong retail price unit is rejected');
ok(!defined currentUsageCost(unitState('2000', 'W'), unitState('unavailable', 'EUR/kWh')),
    'unavailable retail price has no cost fallback value');
ok(!defined currentUsageCost({ state => [], attributes => {} }, unitState('0.25', 'EUR/kWh')),
    'malformed power state has no cost fallback value');

my $ids = forecastEntityIds('sensor.meterkast_energy_price_forecast_eu_nl_price_forecast_series');
is($ids->{market_active}, 'binary_sensor.meterkast_energy_price_forecast_eu_nl_cheapest_window_active',
    'forecast market active entity default');
is($ids->{retail_start}, 'sensor.meterkast_energy_price_forecast_eu_nl_cheapest_window_start_retail',
    'forecast retail start entity default');
is($ids->{market_remaining}, 'sensor.meterkast_energy_price_forecast_eu_nl_cheapest_window_remaining',
    'forecast remaining entity default');
is($ids->{price_level}, 'sensor.meterkast_energy_price_forecast_eu_nl_combined_score_now',
    'forecast derives the relative cheapness score');
is(forecastRetailPriceEntity('sensor.meterkast_energy_price_forecast_eu_nl_price_forecast_series'),
    'sensor.meterkast_energy_price_forecast_eu_nl_current_retail_price',
    'forecast derives the current retail price entity');
is(forecastRetailPriceEntity('sensor.unrelated'), '',
    'unrelated forecast entity has no retail price entity');
is_deeply(forecastEntityIds('sensor.unrelated'), {}, 'unrelated forecast entity has no derived IDs');
{
    no warnings 'once';
    is($Plugins::HAQuadrant::Util::VIRTUAL_PRICE_ADVICE, 'virtual.price_advice',
        'new advice cell keeps legacy countdown separate');
    is($Plugins::HAQuadrant::Util::VIRTUAL_CURRENT_COST, 'virtual.current_cost',
        'current cost has its own virtual cell');
}

my $adviceNow = timegm(0, 0, 12, 20, 11, 2026);
my %adviceStates;
$adviceStates{$ids->{retail_active}} = haState('off');
$adviceStates{$ids->{retail_start}} = haState('2026-12-20T13:30:00+01:00');
$adviceStates{$ids->{retail_end}} = haState('2026-12-20T14:30:00+01:00');
my $advice = priceAdvice(\%adviceStates, $adviceNow, $ids);
is($advice->{advice}, 'expensive', 'retail upcoming window is expensive now');
is($advice->{minutes}, 30, 'retail countdown uses timezone-correct start');
is($advice->{source_mode}, 'retail', 'complete retail window is preferred');
is($advice->{color}, 'red', 'expensive advice is red');
is($advice->{window_start}, timegm(0, 30, 12, 20, 11, 2026),
    'retail start epoch includes +01 offset');

$adviceStates{$ids->{retail_active}} = haState('on');
$adviceStates{$ids->{retail_start}} = haState('2026-12-20T12:30:00+01:00');
$adviceStates{$ids->{retail_end}} = haState('2026-12-20T13:30:00+01:00');
$advice = priceAdvice(\%adviceStates, $adviceNow, $ids);
is($advice->{advice}, 'cheap', 'active retail window is cheap');
is($advice->{minutes}, 30, 'active retail countdown uses its end timestamp');
is($advice->{color}, 'green', 'cheap advice is green');

for my $key (qw(retail_active retail_start retail_end)) {
    delete $adviceStates{$ids->{$key}};
}
$adviceStates{$ids->{market_active}} = haState('off');
$adviceStates{$ids->{market_start}} = haState('2026-12-20T13:00:00Z');
$adviceStates{$ids->{market_end}} = haState('2026-12-20T14:00:00Z');
$advice = priceAdvice(\%adviceStates, $adviceNow, $ids);
is($advice->{source_mode}, 'market', 'market is fallback when retail is missing');
is($advice->{minutes}, 60, 'market fallback counts to its start');

$adviceStates{$ids->{market_active}} = haState('on');
$adviceStates{$ids->{market_start}} = haState('2026-12-20T11:30:00Z');
$adviceStates{$ids->{market_end}} = haState('2026-12-20T12:45:00Z');
$adviceStates{$ids->{market_remaining}} = haState('20');
$advice = priceAdvice(\%adviceStates, $adviceNow, $ids);
is($advice->{minutes}, 45, 'known end timestamp wins over stale remaining sensor');

delete $adviceStates{$ids->{market_start}};
$advice = priceAdvice(\%adviceStates, $adviceNow, $ids);
is($advice->{advice}, 'cheap', 'binary active plus a known end supports cheap fallback');
is($advice->{minutes}, 45, 'known end wins when the start timestamp is missing');
is($advice->{window_end}, timegm(0, 45, 12, 20, 11, 2026),
    'binary fallback preserves the valid end boundary');

delete $adviceStates{$ids->{market_end}};
$advice = priceAdvice(\%adviceStates, $adviceNow, $ids);
is($advice->{advice}, 'cheap', 'binary active plus remaining supports cheap fallback');
is($advice->{minutes}, 20, 'remaining sensor is used when end is missing');
ok(!defined $advice->{window_end}, 'missing end does not invent a boundary');

$adviceStates{$ids->{market_active}} = haState('off');
delete $adviceStates{$ids->{market_remaining}};
ok(!defined priceAdvice(\%adviceStates, $adviceNow, $ids),
    'inactive binary without start does not invent a countdown');

$adviceStates{$ids->{market_active}} = haState('on');
$adviceStates{$ids->{market_start}} = haState('2026-12-20T10:00:00Z');
$adviceStates{$ids->{market_end}} = haState('2026-12-20T11:00:00Z');
ok(!defined priceAdvice(\%adviceStates, $adviceNow, $ids),
    'past window is stale rather than cheap now');

$adviceStates{$ids->{market_start}} = haState('not-a-time');
$adviceStates{$ids->{market_end}} = haState('unknown');
ok(!defined priceAdvice(\%adviceStates, $adviceNow, $ids),
    'malformed direct values fall back safely');

my %conflictStates;
$conflictStates{$ids->{retail_active}} = haState('off');
$conflictStates{$ids->{retail_start}} = haState('2026-12-20T13:30:00+01:00');
$conflictStates{$ids->{retail_end}} = haState('2026-12-20T14:30:00+01:00');
$conflictStates{$ids->{market_active}} = haState('on');
$conflictStates{$ids->{market_start}} = haState('2026-12-20T11:30:00Z');
$conflictStates{$ids->{market_end}} = haState('2026-12-20T12:45:00Z');
my $conflictAdvice = priceAdvice(\%conflictStates, $adviceNow, $ids);
is($conflictAdvice->{source_mode}, 'retail',
    'complete retail window wins even when the market window is active');
is($conflictAdvice->{advice}, 'expensive',
    'retail preference deliberately waits for the retail cheap window');
is($conflictAdvice->{minutes}, 30,
    'retail preference keeps the retail countdown in a conflict');

$advice = priceAdvice({}, timegm(0, 20, 0, 20, 11, 2026), $ids, $state);
is($advice->{source_mode}, 'series', 'legacy series remains a fallback');
is($advice->{advice}, 'expensive', 'legacy expensive band maps to advice');
is($advice->{color}, 'red', 'legacy red band keeps its price color');
is($advice->{minutes}, 10, 'legacy countdown minutes are preserved');
is($advice->{window_start}, timegm(0, 30, 0, 20, 11, 2026),
    'series advice exposes the next cheap window start');
$advice = priceAdvice({}, timegm(0, 10, 0, 20, 11, 2026), $ids, $state);
is($advice->{advice}, 'expensive', 'legacy orange band still means wait');
is($advice->{color}, 'orange', 'legacy orange band preserves medium price color');
is($advice->{legacy_band}, 'orange', 'legacy band remains available to callers');
$advice = priceAdvice({}, timegm(0, 35, 0, 20, 11, 2026), $ids, $state);
is($advice->{advice}, 'cheap', 'legacy green band maps to cheap advice');
is($advice->{color}, 'green', 'legacy green band keeps its cheap color');
is($advice->{minutes}, 25, 'legacy cheap remaining minutes are preserved');
is($advice->{window_end}, timegm(0, 0, 1, 20, 11, 2026),
    'series advice exposes the cheap window end');

# Datetime countdown helpers: parsing, decomposition and composition stay
# pure so the display rules are testable without LMS.
my $utcNoon = timegm(0, 0, 12, 15, 0, 2026);
is(parseHADatetime('2026-01-15T12:00:00Z'), $utcNoon,
    'ISO datetime with Z parses to a UTC epoch');
is(parseHADatetime('2026-01-15T13:00:00+01:00'), $utcNoon,
    'positive zone offset normalizes to UTC');
is(parseHADatetime('2026-01-15T06:30:00-05:30'), $utcNoon,
    'negative half-hour offset normalizes to UTC');
is(parseHADatetime('2026-01-15 12:00:00+00:00'), $utcNoon,
    'space separator with numeric zone parses');
is(parseHADatetime('2026-01-15T12:00:00.123Z'), $utcNoon,
    'fractional seconds parse');
ok(!defined parseHADatetime('2026-01-15'),
    'a date without time is not a datetime state');
ok(!defined parseHADatetime('12.34'), 'a numeric state is not a datetime');
ok(!defined parseHADatetime('unknown'), 'unknown is not a datetime');
ok(!defined parseHADatetime(undef), 'a missing state is not a datetime');
ok(!defined parseHADatetime('2026-13-15T12:00:00Z'),
    'an invalid month is rejected');

is_deeply([countdownParts(45 * 60)], [0, 0, 45],
    'under an hour decomposes to minutes only');
is_deeply([countdownParts(30)], [0, 0, 1],
    'minute rounding is half-up');
is_deeply([countdownParts(5 * 3600 + 30 * 60)], [0, 5, 30],
    'hours and minutes decompose without days');
is_deeply([countdownParts(2 * 86400 + 5 * 3600 + 30 * 60)], [2, 5, 30],
    'days hours and minutes decompose together');
is_deeply([countdownParts(86400)], [1, 0, 0],
    'exactly one day decomposes to a day boundary');
is_deeply([countdownParts(0)], [0, 0, 0], 'zero remaining clamps to zero');
is_deeply([countdownParts(-3600)], [0, 0, 0], 'past moments clamp to zero');
is_deeply([countdownParts(undef)], [0, 0, 0], 'missing input clamps to zero');
is_deeply([countdownParts('abc')], [0, 0, 0], 'non-numeric input clamps to zero');

is(formatCountdownText(2, 5, 30, '%dd', '%du', '%d min'), '2d 5u 30 min',
    'Dutch countdown shows days hours and minutes');
is(formatCountdownText(2, 5, 30, '%dd', '%dh', '%d min'), '2d 5h 30 min',
    'English countdown uses the localized hour suffix');
is(formatCountdownText(0, 5, 30, '%dd', '%du', '%d min'), '5u 30 min',
    'days are omitted under one day');
is(formatCountdownText(0, 0, 45, '%dd', '%du', '%d min'), '45 min',
    'hours are omitted under one hour');
is(formatCountdownText(1, 0, 0, '%dd', '%du', '%d min'), '1d 0u 0 min',
    'zero hours and minutes still show at a day boundary');
is(formatCountdownText(0, 1, 0, '%dd', '%du', '%d min'), '1u 0 min',
    'zero minutes still show at an hour boundary');
is(formatCountdownText(0, 0, 0, '%dd', '%du', '%d min'), '0 min',
    'a zero countdown shows minutes only');
is(formatCountdownText(0, 5, 30, undef, undef, undef), '5h 30 min',
    'missing formats fall back to the English defaults');

done_testing();
