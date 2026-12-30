use strict;
use warnings;
use Test::More;
use JSON::PP qw(encode_json);
use lib 'server-plugin';

# Minimal LMS shims let this test execute the real plugin compile/load path
# without requiring a running Lyrion server on the development machine.
BEGIN {
    $INC{'Slim/Plugin/Base.pm'} = __FILE__;
    package Slim::Plugin::Base;
    our $VERSION = 1;
    sub import { }
}

BEGIN {
    $INC{'Slim/Control/Request.pm'} = __FILE__;
    package Slim::Control::Request;
    our $VERSION = 1;
    sub import { }
}

BEGIN {
    $INC{'Slim/Networking/SimpleAsyncHTTP.pm'} = __FILE__;
    package Slim::Networking::SimpleAsyncHTTP;
    our $VERSION = 1;
    our @REQUESTS;
    sub import { }
    sub new {
        my ($class, $success, $error, $options) = @_;
        return bless {
            success => $success,
            error   => $error,
            options => $options,
        }, $class;
    }
    sub get {
        my ($self, $url, @headers) = @_;
        $self->{url} = $url;
        $self->{headers} = \@headers;
        push @REQUESTS, $self;
    }
}

BEGIN {
    $INC{'Slim/Utils/Log.pm'} = __FILE__;
    package Slim::Utils::Log;
    our $VERSION = 1;
    sub import { }
    sub addLogCategory {
        return bless {}, 'Slim::Utils::Log';
    }
}

BEGIN {
    $INC{'Slim/Utils/Strings.pm'} = __FILE__;
    package Slim::Utils::Strings;
    our %STRINGS = (
        PLUGIN_HAQUADRANT => 'HA Quadrant Screensaver',
        PLUGIN_HAQUADRANT_DESC => 'Localized description',
        PLUGIN_HAQUADRANT_COST_WARNING => 'Duur als je zo doorgaat',
        PLUGIN_HAQUADRANT_COUNTDOWN_DAY => '%dd',
        PLUGIN_HAQUADRANT_COUNTDOWN_HOUR => '%du',
        PLUGIN_HAQUADRANT_COUNTDOWN_MINUTE => '%d min',
    );
    sub string {
        my ($token) = @_;
        return defined $STRINGS{$token} ? $STRINGS{$token} : $token;
    }
    sub import {
        my $caller = caller;
        no strict 'refs';
        *{$caller . '::string'} = \&string;
    }
}

BEGIN {
    $INC{'Slim/Utils/Prefs.pm'} = __FILE__;
    package Slim::Utils::Prefs;
    our $VERSION = 1;
    our %VALUES;
    sub preferences {
        return bless {}, 'Slim::Utils::Prefs';
    }
    sub get {
        my ($self, $key) = @_;
        return $VALUES{$key};
    }
    sub import {
        my $caller = caller;
        no strict 'refs';
        *{$caller . '::preferences'} = \&preferences;
    }
}

BEGIN {
    $INC{'Slim/Web/Pages.pm'} = __FILE__;
    package Slim::Web::Pages;
    our $VERSION = 1;
    sub import { }
}

package main;

# LMS defines this before loading plugins.
sub WEBUI () { 1 }

# Match the installed LMS module name to this checkout's deployable path.
require 'HAQuadrant/Util.pm';
$INC{'Plugins/HAQuadrant/Util.pm'} = __FILE__;

require 'HAQuadrant/Plugin.pm';

ok(
    Plugins::HAQuadrant::Plugin->can('initPlugin'),
    'Plugin.pm compiles and loads with LMS modules'
);
like(
    Plugins::HAQuadrant::Plugin::_appletZipPath(),
    qr/(?:^|\/)AppletDist\/HAQuadrant\.zip$/,
    'dirname builds the applet zip path'
);

my $extensions = Plugins::HAQuadrant::Plugin::getJiveExtensions({
    type => 'applet', target => 'fab4', pt => [],
});
is($extensions->[0]{title}, 'HA Quadrant Screensaver',
    'installer title uses the localization API');
is($extensions->[0]{desc}, 'Localized description',
    'installer description uses the localization API');
my $localizedXml = Plugins::HAQuadrant::Plugin::buildRepoXml(
    'localhost:9000', '1.2.3', 'abc123',
);
like($localizedXml, qr/<title lang="NL">HA Quadrant-screensaver<\/title>/,
    'legacy repository XML includes a Dutch title');
like($localizedXml, qr/<desc lang="NL">Vier roterende schermtypes:/,
    'legacy repository XML includes a Dutch description');

{
    package Local::AdviceRequest;
    sub new { bless { results => {}, done => 0 }, shift }
    sub addResult { $_[0]{results}{$_[1]} = $_[2] }
    sub setStatusDone { $_[0]{done} = 1 }
    sub setStatusProcessing { $_[0]{processing} = 1 }
    sub setStatusBadDispatch { $_[0]{badDispatch} = 1 }
    sub isNotQuery { return 0 }
}

{
    package Local::HTTPResponse;
    sub new { bless { body => $_[1] }, $_[0] }
    sub content { return $_[0]{body} }
}

sub adviceIsoUtc {
    my ($epoch) = @_;
    my @t = gmtime($epoch);
    return sprintf('%04d-%02d-%02dT%02d:%02d:%02dZ',
        $t[5] + 1900, $t[4] + 1, $t[3], $t[2], $t[1], $t[0]);
}

my $adviceIds = Plugins::HAQuadrant::Util::forecastEntityIds(
    'sensor.meterkast_energy_price_forecast_eu_nl_price_forecast_series'
);
my $adviceStart = time() + 3600;
my $adviceEnd = $adviceStart + 3600;
my %adviceStates = (
    $adviceIds->{retail_active} => { state => 'off', attributes => {} },
    $adviceIds->{retail_start}  => { state => adviceIsoUtc($adviceStart), attributes => {} },
    $adviceIds->{retail_end}    => { state => adviceIsoUtc($adviceEnd), attributes => {} },
);
my $adviceScreens = [{
    type  => 'quadrants',
    cells => [{
        entity       => 'virtual.price_advice',
        label        => 'Stroom',
        unit         => '',
        source       => 'sensor.forecast',
        forecast_ids => $adviceIds,
    }],
}];
my $adviceRequest = Local::AdviceRequest->new();
Plugins::HAQuadrant::Plugin::_respond(
    $adviceRequest, $adviceScreens, 10, 'custom', \%adviceStates, { entity => '' },
);
my $adviceCell = $adviceRequest->{results}{screens}[0]{cells}[0];
is($adviceCell->{advice}, 'expensive', 'plugin responds with expensive advice');
is($adviceCell->{value}, 'Duur', 'older applets receive a readable Dutch fallback value');
like($adviceCell->{unit}, qr/^over \d+ min$/, 'older applets receive a Dutch countdown fallback');
is($adviceCell->{ok}, 1, 'valid advice is marked ok');
is($adviceCell->{color}, 'red', 'plugin responds with expensive color');
is($adviceCell->{source_mode}, 'retail', 'plugin responds with selected price mode');
is($adviceRequest->{results}{clock_background}, 'red',
    'clock automatically follows valid price advice');
ok(!defined $adviceRequest->{results}{price_level},
    'no numeric score is invented without a score entity');
is($adviceCell->{window_start}, $adviceStart, 'plugin responds with window start epoch');
ok($adviceCell->{minutes} >= 59 && $adviceCell->{minutes} <= 60,
    'plugin responds with actionable countdown minutes');
ok($adviceRequest->{done}, 'advice response completes normally');

my %overrideStates = (
    %adviceStates,
    'sensor.clock' => { state => '50', attributes => {} },
);
my $overrideRequest = Local::AdviceRequest->new();
Plugins::HAQuadrant::Plugin::_respond(
    $overrideRequest, $adviceScreens, 10, 'custom', \%overrideStates,
    { entity => 'sensor.clock', red_max => 30, green_min => 70 },
);
is($overrideRequest->{results}{clock_background}, 'orange',
    'explicit clock sensor overrides automatic price advice');
is($overrideRequest->{results}{price_level}, 50,
    'explicit override also supplies the numeric relative price');
is($overrideRequest->{results}{screens}[0]{cells}[0]{color}, 'red',
    'clock override does not change the advice cell color');

my %levelStates = (
    %adviceStates,
    $adviceIds->{price_level} => { state => '65', attributes => {} },
);
my $levelRequest = Local::AdviceRequest->new();
Plugins::HAQuadrant::Plugin::_respond(
    $levelRequest, $adviceScreens, 10, 'custom', \%levelStates,
    {
        entity => '',
        price_level_entity => $adviceIds->{price_level},
        red_max => 30,
        green_min => 70,
    },
);
is($levelRequest->{results}{price_level}, 65,
    'derived combined score supplies the numeric relative price');
is($levelRequest->{results}{clock_background}, 'orange',
    'legacy clock band follows the numeric score instead of advice');
is($levelRequest->{results}{screens}[0]{cells}[0]{color}, 'red',
    'numeric score does not rewrite the independent advice cell');

$levelStates{$adviceIds->{price_level}}{state} = '101';
my $invalidLevelRequest = Local::AdviceRequest->new();
Plugins::HAQuadrant::Plugin::_respond(
    $invalidLevelRequest, $adviceScreens, 10, 'custom', \%levelStates,
    {
        entity => '',
        price_level_entity => $adviceIds->{price_level},
        red_max => 30,
        green_min => 70,
    },
);
ok(!defined $invalidLevelRequest->{results}{price_level},
    'out-of-range derived score is not clamped into a fake value');
is($invalidLevelRequest->{results}{clock_background}, 'red',
    'invalid derived score retains the documented advice fallback');

# Explicit per-cell config color: wins over derived colors and is flagged so
# the applet can prefer it over the shared price background.
my %colorStates = (
    'sensor.cost' => { state => '1.234', attributes => {} },
    'sensor.power' => { state => '680', attributes => {} },
);
my $colorScreens = [{
    type  => 'quadrants',
    cells => [
        {
            entity => 'sensor.cost', label => 'Huidige kosten', unit => 'EUR',
            decimals => 2, source => 'sensor.cost',
            low => 0, high => 1, color => 'cyan',
        },
        {
            entity => 'sensor.power', label => 'Vermogen', unit => 'W',
            decimals => 0, source => 'sensor.power',
            low => 0, high => 1000,
        },
    ],
}, {
    type  => 'clock',
    cells => [
        {
            entity => 'sensor.power', label => 'Vermogen', unit => 'W',
            decimals => 0, source => 'sensor.power',
            low => 500, high => 1500,
        },
    ],
}];
my $colorRequest = Local::AdviceRequest->new();
Plugins::HAQuadrant::Plugin::_respond(
    $colorRequest, $colorScreens, 10, 'custom', \%colorStates, { entity => '' },
);
my $colorCells = $colorRequest->{results}{screens}[0]{cells};
is($colorCells->[0]{color}, 'cyan',
    'explicit config color wins over the derived threshold color');
is($colorCells->[0]{color_override}, 1,
    'explicit config color is flagged for the applet');
is($colorCells->[0]{value}, '1,23',
    'color override does not change the formatted value');
ok(!defined $colorCells->[1]{color_override},
    'cell without a config color carries no override flag');
is($colorCells->[1]{color}, 'orange',
    'cell without a config color keeps its derived threshold color');
my $colorClockCell = $colorRequest->{results}{screens}[1]{cells}[0];
is($colorClockCell->{color}, 'orange',
    'plugin derives threshold colors for clock fields too');
ok(!defined $colorClockCell->{color_override},
    'threshold-derived clock color carries no override flag');

my $costScreens = [{
    type  => 'quadrants',
    cells => [{
        entity              => 'virtual.current_cost',
        label               => 'Kosten nu',
        unit                => '',
        decimals            => 2,
        low                 => undef,
        high                => undef,
        power_entity        => 'sensor.power',
        retail_price_entity => 'sensor.retail',
    }],
}];
my %costStates = (
    'sensor.power' => {
        state => '2000', attributes => { unit_of_measurement => 'W' },
    },
    'sensor.retail' => {
        state => '0.25', attributes => { unit_of_measurement => 'EUR/kWh' },
    },
);
my $costRequest = Local::AdviceRequest->new();
Plugins::HAQuadrant::Plugin::_respond(
    $costRequest, $costScreens, 10, 'custom', \%costStates, { entity => '' },
);
my $costCell = $costRequest->{results}{screens}[0]{cells}[0];
is($costCell->{value}, '0,50', 'plugin calculates current usage cost in EUR/hour');
is($costCell->{unit}, 'EUR/uur', 'plugin supplies the Dutch cost unit');
is($costCell->{ok}, 1, 'valid current usage cost is marked ok');
ok($costRequest->{done}, 'current usage cost response completes normally');

$costStates{'sensor.retail'}{attributes}{unit_of_measurement} = 'EUR/MWh';
my $invalidCostRequest = Local::AdviceRequest->new();
Plugins::HAQuadrant::Plugin::_respond(
    $invalidCostRequest, $costScreens, 10, 'custom', \%costStates, { entity => '' },
);
my $invalidCostCell = $invalidCostRequest->{results}{screens}[0]{cells}[0];
is($invalidCostCell->{value}, '--', 'wrong price unit uses the documented fallback');
is($invalidCostCell->{unit}, 'EUR/uur', 'fallback retains the cost unit');
is($invalidCostCell->{ok}, 0, 'invalid current usage cost is not marked ok');

my %warningStates = (
    'sensor.power' => {
        state => '2000', attributes => { unit_of_measurement => 'W' },
    },
    'sensor.retail' => {
        state => '0.25', attributes => { unit_of_measurement => 'EUR/kWh' },
    },
    'sensor.score' => { state => '30', attributes => {} },
);
my $warningBackground = {
    entity => '',
    price_level_entity => 'sensor.score',
    red_max => 30,
    green_min => 70,
};
my $warningRequest = Local::AdviceRequest->new();
Plugins::HAQuadrant::Plugin::_respond(
    $warningRequest, $costScreens, 10, 'custom', \%warningStates, $warningBackground,
);
my $warningCell = $warningRequest->{results}{screens}[0]{cells}[0];
is($warningCell->{value}, '0,50', 'warning keeps the calculated cost visible');
is($warningCell->{unit}, 'EUR/uur · Duur als je zo doorgaat',
    'red relative price explicitly warns that continuing is expensive');
is($warningCell->{color}, 'red', 'warning also uses the semantic red accent');
is($warningCell->{cost_warning}, 1, 'warning is exposed as structured cell metadata');

$warningStates{'sensor.score'}{state} = '31';
my $boundaryRequest = Local::AdviceRequest->new();
Plugins::HAQuadrant::Plugin::_respond(
    $boundaryRequest, $costScreens, 10, 'custom', \%warningStates, $warningBackground,
);
my $boundaryCell = $boundaryRequest->{results}{screens}[0]{cells}[0];
is($boundaryCell->{unit}, 'EUR/uur', 'orange score does not show the expensive warning');
ok(!defined $boundaryCell->{cost_warning}, 'orange score has no warning metadata');

$warningStates{'sensor.score'}{state} = '0';
$warningStates{'sensor.power'}{state} = 'unknown';
my $invalidWarningRequest = Local::AdviceRequest->new();
Plugins::HAQuadrant::Plugin::_respond(
    $invalidWarningRequest, $costScreens, 10, 'custom', \%warningStates, $warningBackground,
);
my $invalidWarningCell = $invalidWarningRequest->{results}{screens}[0]{cells}[0];
is($invalidWarningCell->{value}, '--', 'invalid cost retains its placeholder during a red score');
is($invalidWarningCell->{unit}, 'EUR/uur',
    'invalid cost does not claim that continuing is expensive');
ok(!defined $invalidWarningCell->{cost_warning}, 'invalid cost has no warning metadata');

$warningStates{'sensor.power'}{state} = '0';
my $zeroWarningRequest = Local::AdviceRequest->new();
Plugins::HAQuadrant::Plugin::_respond(
    $zeroWarningRequest, $costScreens, 10, 'custom', \%warningStates, $warningBackground,
);
my $zeroWarningCell = $zeroWarningRequest->{results}{screens}[0]{cells}[0];
is($zeroWarningCell->{value}, '0,00', 'zero consumption keeps a valid zero cost');
is($zeroWarningCell->{unit}, 'EUR/uur', 'zero cost does not warn about continuing');
ok(!defined $zeroWarningCell->{cost_warning}, 'zero cost has no warning metadata');

$warningStates{'sensor.power'}{state} = '2000';
$warningStates{'sensor.retail'}{state} = '-0.25';
my $creditWarningRequest = Local::AdviceRequest->new();
Plugins::HAQuadrant::Plugin::_respond(
    $creditWarningRequest, $costScreens, 10, 'custom', \%warningStates, $warningBackground,
);
my $creditWarningCell = $creditWarningRequest->{results}{screens}[0]{cells}[0];
is($creditWarningCell->{value}, '-0,50', 'negative retail price remains a visible credit');
is($creditWarningCell->{unit}, 'EUR/uur', 'a credit does not warn about expensive continuing');
ok(!defined $creditWarningCell->{cost_warning}, 'a credit has no warning metadata');

$warningStates{'sensor.retail'}{state} = '0.25';
$warningStates{'sensor.power'}{state} = '2000';
$warningStates{'sensor.score'}{state} = '65';
$warningStates{'sensor.clock'} = { state => '0', attributes => {} };
my $overrideWarningBackground = {
    entity => 'sensor.clock',
    price_level_entity => 'sensor.score',
    red_max => 30,
    green_min => 70,
};
my $overrideWarningRequest = Local::AdviceRequest->new();
Plugins::HAQuadrant::Plugin::_respond(
    $overrideWarningRequest, $costScreens, 10, 'custom', \%warningStates,
    $overrideWarningBackground,
);
my $overrideWarningCell = $overrideWarningRequest->{results}{screens}[0]{cells}[0];
is($overrideWarningCell->{unit}, 'EUR/uur',
    'clock color override does not invent an expensive-cost warning');
is($overrideWarningRequest->{results}{price_level}, 0,
    'clock override still controls the independent display score');

my $malformedScreens = [{
    type  => 'quadrants',
    cells => [
        {
            entity   => 'sensor.bad',
            label    => 'Bad',
            unit     => '',
            decimals => 1,
            low      => undef,
            high     => undef,
            source   => 'sensor.bad',
        },
        {
            entity       => 'virtual.price_advice',
            label        => 'Stroom',
            unit         => '',
            source       => 'sensor.bad',
            forecast_ids => {},
        },
    ],
}];
my %malformedStates = (
    'sensor.bad' => { state => '12.34', attributes => [] },
);
my $malformedRequest = Local::AdviceRequest->new();
Plugins::HAQuadrant::Plugin::_respond(
    $malformedRequest, $malformedScreens, 10, 'custom', \%malformedStates, { entity => '' },
);
my @malformedCells = @{ $malformedRequest->{results}{screens}[0]{cells} };
is($malformedCells[0]{value}, '12,3', 'malformed attributes do not abort a normal cell');
is($malformedCells[1]{value}, '--', 'malformed series attributes produce no advice');
is($malformedCells[1]{ok}, 0, 'malformed advice uses the documented fallback');
ok(!defined $malformedRequest->{results}{clock_background},
    'malformed price data leaves the clock background black');
ok(!defined $malformedRequest->{results}{price_level},
    'malformed price data does not invent a numeric score');
ok($malformedRequest->{done}, 'malformed HA attributes still complete the response');

my $legacyNow = time();
my $legacyState = {
    attributes => {
        raw_today => [
            { start => adviceIsoUtc($legacyNow - 7200), end => adviceIsoUtc($legacyNow - 3600), value => 4 },
            { start => adviceIsoUtc($legacyNow - 3600), end => adviceIsoUtc($legacyNow + 1800), value => 3 },
            { start => adviceIsoUtc($legacyNow + 1800), end => adviceIsoUtc($legacyNow + 5400), value => 1 },
            { start => adviceIsoUtc($legacyNow + 5400), end => adviceIsoUtc($legacyNow + 9000), value => 2 },
        ],
    },
};
my $legacyScreens = [{
    type => 'quadrants',
    cells => [{
        entity => 'virtual.cheap_countdown',
        label => 'Cheap power',
        unit => '',
        source => 'sensor.forecast',
    }],
}];
my %legacyStates = ('sensor.forecast' => $legacyState);
my $legacyRequest = Local::AdviceRequest->new();
Plugins::HAQuadrant::Plugin::_respond(
    $legacyRequest, $legacyScreens, 10, 'custom', \%legacyStates, { entity => '' },
);
is($legacyRequest->{results}{screens}[0]{cells}[0]{color}, 'orange',
    'legacy countdown preserves its medium price band');
is($legacyRequest->{results}{clock_background}, 'orange',
    'clock falls back to the legacy countdown color');

{
    local %Slim::Utils::Prefs::VALUES = (
        ha_url => 'http://ha.invalid',
        ha_token => 'synthetic-test-token',
        rotation_seconds => 10,
        forecast_entity => 'sensor.meterkast_energy_price_forecast_eu_nl_price_forecast_series',
        clock_background_entity => '',
        clock_red_max => 30,
        clock_green_min => 70,
        screens_config => <<'EOF',
quadrants
virtual.price_advice | Stroom | | 0
sensor.power | Power | W | 1
EOF
    );
    local @Slim::Networking::SimpleAsyncHTTP::REQUESTS;
    my $asyncRequest = Local::AdviceRequest->new();
    Plugins::HAQuadrant::Plugin::handleScreensRequest($asyncRequest);
    ok($asyncRequest->{processing}, 'async request enters the processing state');
    is(scalar @Slim::Networking::SimpleAsyncHTTP::REQUESTS, 10,
        'advice fetches its series, eight related entities and one normal cell');

    my %requested = map { $_->{url} => 1 }
        @Slim::Networking::SimpleAsyncHTTP::REQUESTS;
    for my $key (sort keys %$adviceIds) {
        ok($requested{'http://ha.invalid/api/states/' . $adviceIds->{$key}},
            "async request includes derived $key entity");
    }
    ok($requested{'http://ha.invalid/api/states/sensor.meterkast_energy_price_forecast_eu_nl_price_forecast_series'},
        'async request includes the configured forecast series');
    ok($requested{'http://ha.invalid/api/states/sensor.power'},
        'async request includes the normal sensor cell');

    my $asyncStart = time() + 3600;
    my $asyncEnd = $asyncStart + 3600;
    for my $http (@Slim::Networking::SimpleAsyncHTTP::REQUESTS) {
        my ($entity) = $http->{url} =~ m{/api/states/(.+)$};
        my %state = (state => 'unknown', attributes => {});
        if ($entity eq $adviceIds->{retail_active}) {
            $state{state} = 'off';
        } elsif ($entity eq $adviceIds->{retail_start}) {
            $state{state} = adviceIsoUtc($asyncStart);
        } elsif ($entity eq $adviceIds->{retail_end}) {
            $state{state} = adviceIsoUtc($asyncEnd);
        } elsif ($entity eq $adviceIds->{price_level}) {
            $state{state} = '65';
        } elsif ($entity eq 'sensor.power') {
            %state = (state => '12.34', attributes => []);
        }
        my $response = Local::HTTPResponse->new(encode_json(\%state));
        my $success = $http->{success};
        $success->($response);
    }

    ok($asyncRequest->{done}, 'async request completes after the final entity callback');
    my @asyncCells = @{ $asyncRequest->{results}{screens}[0]{cells} };
    is($asyncCells[0]{source_mode}, 'retail', 'async response selects the retail window');
    is($asyncRequest->{results}{clock_background}, 'orange',
        'async legacy clock band follows the combined score');
    is($asyncRequest->{results}{price_level}, 65,
        'async response preserves the numeric combined score');
    is($asyncCells[0]{window_start}, $asyncStart,
        'async response preserves the retail start boundary');
    is($asyncCells[1]{value}, '12,3', 'async response formats a normal cell');
    is($asyncCells[1]{unit}, 'W', 'async response preserves the configured unit');
}

{
    local %Slim::Utils::Prefs::VALUES = (
        ha_url => 'http://ha.invalid',
        ha_token => 'synthetic-test-token',
        rotation_seconds => 10,
        forecast_entity => 'sensor.meterkast_energy_price_forecast_eu_nl_price_forecast_series',
        power_entity => 'sensor.power',
        clock_background_entity => '',
        clock_red_max => 30,
        clock_green_min => 70,
        screens_config => <<'EOF',
quadrants
virtual.current_cost | Kosten nu | | 2
sensor.power | Huidig gebruik | W | 0
sensor.meterkast_energy_price_forecast_eu_nl_current_retail_price | Prijs nu | | 4
EOF
    );
    local @Slim::Networking::SimpleAsyncHTTP::REQUESTS;
    my $request = Local::AdviceRequest->new();
    Plugins::HAQuadrant::Plugin::handleScreensRequest($request);
    is(scalar @Slim::Networking::SimpleAsyncHTTP::REQUESTS, 3,
        'usage and cost share power and retail fetches without duplicates');
    my %requested = map { $_->{url} => 1 }
        @Slim::Networking::SimpleAsyncHTTP::REQUESTS;
    ok($requested{'http://ha.invalid/api/states/sensor.power'},
        'async cost request includes the configured power entity');
    ok($requested{'http://ha.invalid/api/states/sensor.meterkast_energy_price_forecast_eu_nl_current_retail_price'},
        'async cost request includes the derived retail price once');
    ok($requested{'http://ha.invalid/api/states/' . $adviceIds->{price_level}},
        'async cost request preserves the independent clock score fetch');

    for my $http (@Slim::Networking::SimpleAsyncHTTP::REQUESTS) {
        my ($entity) = $http->{url} =~ m{/api/states/(.+)$};
        my %state = (state => 'unknown', attributes => {});
        if ($entity eq 'sensor.power') {
            %state = (state => '2000', attributes => { unit_of_measurement => 'W' });
        } elsif ($entity eq 'sensor.meterkast_energy_price_forecast_eu_nl_current_retail_price') {
            %state = (state => '0.25', attributes => { unit_of_measurement => 'EUR/kWh' });
        } elsif ($entity eq $adviceIds->{price_level}) {
            $state{state} = '65';
        }
        my $success = $http->{success};
        $success->(Local::HTTPResponse->new(encode_json(\%state)));
    }
    ok($request->{done}, 'async current cost response completes');
    my @cells = @{ $request->{results}{screens}[0]{cells} };
    is($cells[0]{value}, '0,50', 'async response calculates the current cost');
    is($cells[0]{unit}, 'EUR/uur', 'async response supplies the cost unit');
    is($cells[1]{label}, 'Huidig gebruik', 'async response includes the Dutch usage label');
    is($cells[1]{value}, '2000', 'async response includes current usage in watts');
    is($cells[1]{unit}, 'W', 'async response supplies the watt unit');
    is($cells[2]{value}, '0,2500', 'shared retail state also formats the visible price cell with a comma');
    is($request->{results}{price_level}, 65, 'async cost response preserves the clock score');

    delete $Slim::Utils::Prefs::VALUES{power_entity};
    @Slim::Networking::SimpleAsyncHTTP::REQUESTS = ();
    my $fallbackRequest = Local::AdviceRequest->new();
    Plugins::HAQuadrant::Plugin::handleScreensRequest($fallbackRequest);
    my %fallbackRequested = map { $_->{url} => 1 }
        @Slim::Networking::SimpleAsyncHTTP::REQUESTS;
    ok($fallbackRequested{'http://ha.invalid/api/states/sensor.electricity_meter_power_consumption'},
        'missing power preference uses the compatible default entity');
    for my $http (@Slim::Networking::SimpleAsyncHTTP::REQUESTS) {
        my $success = $http->{success};
        $success->(Local::HTTPResponse->new(encode_json({
            state => 'unknown', attributes => {},
        })));
    }
    ok($fallbackRequest->{done}, 'default-power fallback response completes');
    is($fallbackRequest->{results}{screens}[0]{cells}[0]{value}, '--',
        'missing default-power data retains the cost fallback');
}

{
    local %Slim::Utils::Prefs::VALUES = (
        ha_url => 'http://ha.invalid',
        ha_token => 'synthetic-test-token',
        rotation_seconds => 10,
        forecast_entity => 'sensor.meterkast_energy_price_forecast_eu_nl_price_forecast_series',
        power_entity => 'sensor.power',
        clock_background_entity => '',
        clock_red_max => 30,
        clock_green_min => 70,
        screens_config => <<'EOF',
clock
sensor.power | Huidig verbruik | W | 0
sensor.solar | Huidige zonneopbrengst | W | 0
---
quadrants
sensor.power | Huidig gebruik | W | 0
EOF
    );
    local @Slim::Networking::SimpleAsyncHTTP::REQUESTS;
    my $request = Local::AdviceRequest->new();
    Plugins::HAQuadrant::Plugin::handleScreensRequest($request);
    is(scalar @Slim::Networking::SimpleAsyncHTTP::REQUESTS, 3,
        'clock fields and quadrant usage share one power fetch');
    my %requested = map { $_->{url} => 1 }
        @Slim::Networking::SimpleAsyncHTTP::REQUESTS;
    ok($requested{'http://ha.invalid/api/states/sensor.power'},
        'clock and quadrant consumption use the same entity');
    ok($requested{'http://ha.invalid/api/states/sensor.solar'},
        'clock solar field fetches solar production');
    ok($requested{'http://ha.invalid/api/states/' . $adviceIds->{price_level}},
        'clock fields retain the independent price score fetch');

    for my $http (@Slim::Networking::SimpleAsyncHTTP::REQUESTS) {
        my ($entity) = $http->{url} =~ m{/api/states/(.+)$};
        my %state = (state => 'unknown', attributes => {});
        if ($entity eq 'sensor.power') {
            %state = (state => '2000', attributes => { unit_of_measurement => 'W' });
        } elsif ($entity eq 'sensor.solar') {
            %state = (state => '3200', attributes => { unit_of_measurement => 'W' });
        } elsif ($entity eq $adviceIds->{price_level}) {
            $state{state} = '65';
        }
        my $success = $http->{success};
        $success->(Local::HTTPResponse->new(encode_json(\%state)));
    }
    ok($request->{done}, 'async clock-field response completes');
    my @clockCells = @{ $request->{results}{screens}[0]{cells} };
    is(scalar @clockCells, 2, 'async response returns two clock fields');
    is($clockCells[0]{label}, 'Huidig verbruik', 'async clock usage label');
    is($clockCells[0]{value}, '2000', 'async clock usage value');
    is($clockCells[0]{unit}, 'W', 'async clock usage unit');
    is($clockCells[1]{label}, 'Huidige zonneopbrengst', 'async clock solar label');
    is($clockCells[1]{value}, '3200', 'async clock solar value');
    is($clockCells[1]{unit}, 'W', 'async clock solar unit');
    is($request->{results}{screens}[1]{cells}[0]{value}, '2000',
        'shared consumption also renders on quadrants');
}

# Datetime sensor states render as localized countdowns instead of the raw
# ISO timestamp: days and hours only when they apply, minutes always.
my $dtNow = time();
my $dtScreens = [{
    type  => 'quadrants',
    cells => [
        {
            entity => 'sensor.window_end', label => 'Tot', unit => '',
            decimals => 0, source => 'sensor.window_end',
        },
        {
            entity => 'sensor.window_soon', label => 'Straks', unit => '',
            decimals => 0, source => 'sensor.window_soon',
        },
        {
            entity => 'sensor.window_past', label => 'Voorbij', unit => '',
            decimals => 0, source => 'sensor.window_past',
        },
        {
            entity => 'sensor.window_colored', label => 'Kleur', unit => '',
            decimals => 0, source => 'sensor.window_colored', color => 'cyan',
        },
    ],
}, {
    type  => 'clock',
    cells => [
        {
            entity => 'sensor.window_end', label => 'Tot', unit => '',
            decimals => 0, source => 'sensor.window_end',
        },
        {
            entity => 'sensor.window_text', label => 'Tekst', unit => '',
            decimals => 0, source => 'sensor.window_text',
        },
    ],
}, {
    type  => 'quadrants',
    cells => [
        {
            entity => 'sensor.window_broken', label => 'Kapot', unit => '',
            decimals => 0, source => 'sensor.window_broken',
        },
    ],
}];
my %dtStates = (
    'sensor.window_end' => {
        state => adviceIsoUtc($dtNow + 2 * 86400 + 5 * 3600 + 30 * 60),
        attributes => { device_class => 'timestamp' },
    },
    'sensor.window_soon' => {
        state => adviceIsoUtc($dtNow + 45 * 60),
        attributes => {},
    },
    'sensor.window_past' => {
        state => adviceIsoUtc($dtNow - 3600),
        attributes => { device_class => 'timestamp' },
    },
    'sensor.window_colored' => {
        state => adviceIsoUtc($dtNow + 3600),
        attributes => { device_class => 'timestamp' },
    },
    'sensor.window_text' => { state => 'not-a-datetime', attributes => {} },
    'sensor.window_broken' => {
        state => '15-01-2026 12:00',
        attributes => { device_class => 'timestamp' },
    },
);
my $dtRequest = Local::AdviceRequest->new();
Plugins::HAQuadrant::Plugin::_respond(
    $dtRequest, $dtScreens, 10, 'custom', \%dtStates, { entity => '' },
);
my $dtCells = $dtRequest->{results}{screens}[0]{cells};
like($dtCells->[0]{value}, qr/^2d 5u (29|30|31) min$/,
    'datetime cell shows a days-hours-minutes countdown');
is($dtCells->[0]{ok}, 1, 'datetime countdown is marked ok');
like($dtCells->[1]{value}, qr/^4[45] min$/,
    'under an hour the countdown shows minutes only');
unlike($dtCells->[1]{value}, qr/[du]/,
    'no day or hour component appears under an hour');
is($dtCells->[1]{ok}, 1,
    'an ISO state without device class still counts down');
is($dtCells->[2]{value}, '0 min',
    'a past datetime clamps to a zero countdown');
like($dtCells->[3]{value}, qr/^(1u 0|59) min$/,
    'an hour boundary countdown keeps hours and minutes');
is($dtCells->[3]{color}, 'cyan',
    'config color override still applies to a countdown cell');
is($dtCells->[3]{color_override}, 1,
    'config color override flag survives on a countdown cell');
my $dtClockCells = $dtRequest->{results}{screens}[1]{cells};
like($dtClockCells->[0]{value}, qr/^2d 5u (29|30|31) min$/,
    'clock fields render datetime countdowns too');
is($dtClockCells->[1]{value}, 'not-a-datetime',
    'non-datetime text still passes through raw');
is($dtClockCells->[1]{ok}, 1, 'raw text cells keep their ok flag');
my $dtBrokenCell = $dtRequest->{results}{screens}[2]{cells}[0];
is($dtBrokenCell->{value}, '--',
    'a malformed timestamp device class uses the documented fallback');
is($dtBrokenCell->{ok}, 0,
    'a malformed timestamp device class is not marked ok');
ok($dtRequest->{done}, 'datetime response completes normally');

done_testing();
