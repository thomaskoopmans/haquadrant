package Plugins::HAQuadrant::Plugin;

use strict;
use warnings;
use base qw(Slim::Plugin::Base);

use File::Basename qw(dirname);
use File::Spec::Functions qw(catfile);
use Digest::SHA qw(sha1_hex);
use JSON::PP qw(decode_json);

use Slim::Control::Request;
use Slim::Networking::SimpleAsyncHTTP;
use Slim::Utils::Log;
use Slim::Utils::Strings qw(string);
use Slim::Utils::Prefs;
use Slim::Web::Pages;

use Plugins::HAQuadrant::Util qw(
    trim parseScreensConfig formatValue resolveHAConfig sanitizeRotation
    backgroundColorForValue relativePriceLevel wattsonLevelForValue
    cheapCountdown priceAdvice forecastEntityIds forecastRetailPriceEntity
    currentUsageCost parseHADatetime countdownParts formatCountdownText
    $VIRTUAL_COUNTDOWN $VIRTUAL_PRICE_ADVICE $VIRTUAL_CURRENT_COST
);

our $VERSION = '1.2.12';

my $log = Slim::Utils::Log->addLogCategory({
    category     => 'plugin.haquadrant',
    defaultLevel => 'INFO',
    description  => 'PLUGIN_HAQUADRANT',
});

my $prefs = preferences('plugin.haquadrant');

my $DEFAULT_CONFIG = <<'EOF';
# Actionable standaard voor niet-technische gebruikers: prijsadvies, verbruik, zonneopbrengst, kosten en prijscontext.
# Schermtypes: quadrants (standaard), clock, wattson en energy.
# --- begint een nieuw scherm. Wattson max 1 cel; clock max 2; quadrants en Energy max 4.
# Clock toont maximaal 2 velden in de onderste marge. Energy-volgorde: primaire cel links, primaire cel rechts, saldo, temperatuur.
# Eén cel per regel: entity | label | unit | decimals | low | high | color.
# Lege eenheden gebruiken het Home Assistant-unitattribuut. virtual.price_advice toont
# Goedkoop/Duur, de aftelling en de venstergrens; de oudere
# virtual.cheap_countdown blijft beschikbaar voor bestaande configuraties.
# virtual.current_cost rekent het ingestelde verbruik (W of kW) maal de door de
# forecast afgeleide retailprijs (EUR/kWh) om naar EUR/uur.
# Ontbrekende, onbekende, niet-beschikbare en misvormde statussen tonen de gedocumenteerde -- fallback.
# Optionele technische referentie: examples/forecast-all.conf; dit is niet de standaard.
clock
sensor.electricity_meter_power_consumption | Huidig verbruik | W | 0
sensor.electricity_meter_power_production | Huidige zonneopbrengst | W | 0
---
quadrants
virtual.price_advice | Stroom | | 0
sensor.meterkast_energy_price_forecast_eu_nl_current_retail_price | Prijs nu | | 4
sensor.electricity_meter_power_consumption | Huidig gebruik | W | 0
virtual.current_cost | Kosten nu | | 2
EOF

sub initPlugin {
    my $class = shift;

    $prefs->init({
        ha_url           => '',
        ha_token         => '',
        rotation_seconds      => 10,
        forecast_entity       => 'sensor.meterkast_energy_price_forecast_eu_nl_price_forecast_series',
        power_entity          => 'sensor.electricity_meter_power_consumption',
        clock_background_entity => '',
        clock_red_max         => 30,
        clock_green_min       => 70,
        screens_config        => $DEFAULT_CONFIG,
    });

    Slim::Control::Request::addDispatch(
        ['haquadrant', 'screens'],
        [0, 1, 0, \&handleScreensRequest],
    );

    Slim::Web::Pages->addPageFunction(
        qr/^plugins\/HAQuadrant\/repo\.xml$/,
        \&handleRepoXml,
    );
    Slim::Web::Pages->addPageFunction(
        qr/^plugins\/HAQuadrant\/HAQuadrant\.zip$/,
        \&handleAppletZip,
    );

    eval {
        require Slim::Control::Jive;
        Slim::Control::Jive::registerExtensionProvider('haquadrant', \&getJiveExtensions);
    };

    if (main::WEBUI) {
        require Plugins::HAQuadrant::Settings;
        Plugins::HAQuadrant::Settings->new;
    }
}

sub getDisplayName {
    return 'PLUGIN_HAQUADRANT';
}

sub handleScreensRequest {
    my ($request) = @_;

    if ($request->isNotQuery([['haquadrant'], ['screens']])) {
        $request->setStatusBadDispatch();
        return;
    }

    my $rotation = sanitizeRotation($prefs->get('rotation_seconds'));
    my $screens  = parseScreensConfig($prefs->get('screens_config'));
    my ($baseUrl, $token, $mode) = resolveHAConfig(
        $prefs->get('ha_url'),
        $prefs->get('ha_token'),
        \%ENV,
    );

    my $forecastEntity = $prefs->get('forecast_entity') || '';
    my $forecastIds = forecastEntityIds($forecastEntity);
    my $powerEntity = trim(
        $prefs->get('power_entity') || 'sensor.electricity_meter_power_consumption'
    );
    my $retailPriceEntity = forecastRetailPriceEntity($forecastEntity);
    my $clockBackground = {
        entity           => $prefs->get('clock_background_entity') || '',
        price_level_entity => $forecastIds->{price_level} || '',
        red_max          => $prefs->get('clock_red_max'),
        green_min        => $prefs->get('clock_green_min'),
    };

    my %sourceOf;
    $sourceOf{ $clockBackground->{entity} } = 1
        if $clockBackground->{entity} ne '';
    $sourceOf{ $clockBackground->{price_level_entity} } = 1
        if $clockBackground->{price_level_entity} ne '';

    for my $screen (@$screens) {
        for my $cell (@{ $screen->{cells} }) {
            if ($cell->{entity} eq $VIRTUAL_CURRENT_COST) {
                $cell->{source} = '';
                $cell->{power_entity} = $powerEntity;
                $cell->{retail_price_entity} = $retailPriceEntity;
                if ($powerEntity ne '' && $retailPriceEntity ne '') {
                    $sourceOf{$powerEntity} = 1;
                    $sourceOf{$retailPriceEntity} = 1;
                }
                next;
            }

            my $isAdvice = $cell->{entity} eq $VIRTUAL_PRICE_ADVICE;
            my $source = ($cell->{entity} eq $VIRTUAL_COUNTDOWN || $isAdvice)
                ? $forecastEntity
                : $cell->{entity};
            $cell->{source} = $source;
            $sourceOf{$source} = 1 if $source ne '';
            if ($isAdvice) {
                $cell->{forecast_ids} = $forecastIds;
                for my $id (values %$forecastIds) {
                    $sourceOf{$id} = 1 if $id ne '';
                }
            }
        }
    }
    my @entities = sort keys %sourceOf;

    if ($mode eq 'unconfigured' || !@entities) {
        _respond($request, $screens, $rotation, $mode, {}, $clockBackground);
        return;
    }

    $request->setStatusProcessing();

    my %states;
    my $remaining = scalar @entities;
    my $finishOne = sub {
        $remaining--;
        _respond($request, $screens, $rotation, $mode, \%states, $clockBackground)
            if $remaining <= 0;
    };

    my @headers = (
        'Accept'        => 'application/json',
        'Cache-Control' => 'no-cache',
    );
    push @headers, ('Authorization' => "Bearer $token") if $token ne '';

    for my $entity (@entities) {
        my $http = Slim::Networking::SimpleAsyncHTTP->new(
            sub {
                my $resp = shift;
                my $data = eval { decode_json($resp->content) };
                $states{$entity} = ($@ || ref $data ne 'HASH') ? undef : $data;
                $finishOne->();
            },
            sub {
                my ($httpObj, $err) = @_;
                $log->warn("HA fetch failed for $entity: " . ($err || 'unknown'));
                $states{$entity} = undef;
                $finishOne->();
            },
            { cache => 0, timeout => 5 },
        );
        $http->get($baseUrl . '/api/states/' . $entity, @headers);
    }
}

sub _respond {
    my ($request, $screens, $rotation, $mode, $states, $clockBackground) = @_;

    my @outScreens;
    my ($adviceBackgroundColor, $countdownBackgroundColor);

    # The cost warning uses the derived relative-price score, not an explicit
    # clock-background override. This keeps the warning tied to the actual
    # forecast even when a user chooses a different clock color sensor.
    my $derivedPriceLevelEntity = $clockBackground->{price_level_entity} || '';
    my $derivedPriceLevel;
    if ($derivedPriceLevelEntity ne '') {
        my $derivedState = $states->{$derivedPriceLevelEntity};
        my $derivedRaw = ref $derivedState eq 'HASH' ? $derivedState->{state} : undef;
        $derivedPriceLevel = relativePriceLevel($derivedRaw);
    }

    for my $screen (@$screens) {
        my $screenType = $screen->{type} || 'quadrants';
        my @cells;
        for my $cell (@{ $screen->{cells} }) {
            my $state = $cell->{source} ? $states->{ $cell->{source} } : undef;

            if ($cell->{entity} eq $VIRTUAL_CURRENT_COST) {
                my $powerState = $cell->{power_entity}
                    ? $states->{ $cell->{power_entity} }
                    : undef;
                my $priceState = $cell->{retail_price_entity}
                    ? $states->{ $cell->{retail_price_entity} }
                    : undef;
                my $cost = currentUsageCost($powerState, $priceState);
                my $formatted = formatValue({
                    state => defined $cost ? $cost : 'unknown',
                    attributes => { unit_of_measurement => 'EUR/uur' },
                }, $cell);
                my $outCell = {
                    label => $cell->{label},
                    value => $formatted->{value},
                    unit  => $formatted->{unit},
                    ok    => $formatted->{ok},
                    color => $formatted->{color},
                };
                my $warningBand = defined $derivedPriceLevel
                    ? backgroundColorForValue(
                        $derivedPriceLevel,
                        $clockBackground->{red_max},
                        $clockBackground->{green_min},
                    )
                    : undef;
                if ($outCell->{ok} && defined $formatted->{raw}
                    && $formatted->{raw} > 0
                    && defined $warningBand && $warningBand eq 'red') {
                    my $warningText = string('PLUGIN_HAQUADRANT_COST_WARNING');
                    $warningText = 'Duur als je zo doorgaat'
                        if !defined $warningText || $warningText eq '';
                    $outCell->{unit} .= ' · ' . $warningText;
                    $outCell->{color} = 'red';
                    $outCell->{cost_warning} = 1;
                }
                push @cells, $outCell;
                next;
            }

            if ($cell->{entity} eq $VIRTUAL_PRICE_ADVICE) {
                my $advice = priceAdvice(
                    $states, undef, $cell->{forecast_ids} || {}, $state,
                );
                my $outCell = {
                    label => $cell->{label},
                    value => '--',
                    unit  => $cell->{unit},
                    ok    => 0,
                    color => undef,
                };
                if ($advice) {
                    my $cheap = $advice->{advice} eq 'cheap';
                    $outCell->{value} = $cheap ? 'Goedkoop' : 'Duur';
                    $outCell->{unit} = defined $advice->{minutes}
                        ? ($cheap
                            ? sprintf('nog %d min', $advice->{minutes})
                            : sprintf('over %d min', $advice->{minutes}))
                        : '';
                    $outCell->{ok} = 1;
                    $outCell->{color} = $advice->{color};
                    $adviceBackgroundColor = $advice->{color}
                        if !defined $adviceBackgroundColor && defined $advice->{color};
                    $outCell->{advice} = $advice->{advice};
                    $outCell->{source_mode} = $advice->{source_mode};
                    for my $key (qw(minutes window_start window_end)) {
                        $outCell->{$key} = 0 + $advice->{$key}
                            if defined $advice->{$key};
                    }
                }
                push @cells, $outCell;
                next;
            }

            if ($cell->{entity} eq $VIRTUAL_COUNTDOWN) {
                my $cd = cheapCountdown($state);
                my $hasMinutes = $cd && defined $cd->{minutes};
                $countdownBackgroundColor = $cd->{color}
                    if $cd && !defined $countdownBackgroundColor && defined $cd->{color};
                push @cells, {
                    label => $cell->{label},
                    value => $hasMinutes ? sprintf('%d', $cd->{minutes}) : '--',
                    unit  => $cell->{unit} ne '' ? $cell->{unit} : 'min',
                    ok    => $hasMinutes ? 1 : 0,
                    color => $cd ? $cd->{color} : undef,
                };
                next;
            }

            # A Home Assistant datetime sensor (device class timestamp)
            # reports an ISO 8601 state. Render a localized countdown to that
            # moment instead of the raw timestamp string: days and hours only
            # when they apply, minutes always. Past moments clamp to zero, and
            # a timestamp sensor with a malformed state keeps the documented
            # '--' fallback instead of showing raw text.
            my $stateAttrs =
                ref $state eq 'HASH' && ref $state->{attributes} eq 'HASH'
                ? $state->{attributes}
                : {};
            my $epoch = parseHADatetime(
                ref $state eq 'HASH' ? $state->{state} : undef,
            );
            if (defined $epoch) {
                my ($days, $hours, $minutes) = countdownParts($epoch - time());
                push @cells, {
                    label => $cell->{label},
                    value => formatCountdownText(
                        $days, $hours, $minutes,
                        string('PLUGIN_HAQUADRANT_COUNTDOWN_DAY'),
                        string('PLUGIN_HAQUADRANT_COUNTDOWN_HOUR'),
                        string('PLUGIN_HAQUADRANT_COUNTDOWN_MINUTE'),
                    ),
                    unit  => $cell->{unit},
                    ok    => 1,
                    color => undef,
                };
                next;
            }
            if (($stateAttrs->{device_class} || '') eq 'timestamp') {
                my $rawState = ref $state eq 'HASH' ? $state->{state} : undef;
                if (defined $rawState && $rawState ne ''
                    && lc($rawState) ne 'unknown'
                    && lc($rawState) ne 'unavailable') {
                    push @cells, {
                        label => $cell->{label},
                        value => '--',
                        unit  => $cell->{unit},
                        ok    => 0,
                        color => undef,
                    };
                    next;
                }
            }

            my $formatted = formatValue($state, $cell);
            my $outCell = {
                label => $cell->{label},
                value => $formatted->{value},
                unit  => $formatted->{unit},
                ok    => $formatted->{ok},
                color => $formatted->{color},
            };
            if ($screenType eq 'wattson') {
                my $level = wattsonLevelForValue(
                    $formatted->{raw}, $cell->{low}, $cell->{high},
                );
                $outCell->{color} = $level ? $level->{color} : undef;
                $outCell->{band}  = $level ? $level->{band} : undef;
            }
            push @cells, $outCell;
        }
        # An explicit config color wins over every derived color (thresholds,
        # Wattson bands, price advice) for that cell; the applet uses the
        # color_override flag to prefer it over the shared price background.
        for my $i (0 .. $#cells) {
            my $source = $screen->{cells}[$i];
            next unless ref $source eq 'HASH';
            my $override = $source->{color};
            next unless defined $override && $override ne '';
            $cells[$i]{color} = $override;
            $cells[$i]{color_override} = 1;
        }
        push @outScreens, {
            type  => $screenType,
            cells => \@cells,
        };
    }

    my ($clockBackgroundColor, $priceLevel);
    my $explicitEntity = $clockBackground->{entity} || '';
    my $priceLevelEntity = $explicitEntity ne ''
        ? $explicitEntity
        : ($clockBackground->{price_level_entity} || '');
    if ($priceLevelEntity ne '') {
        my $state = $states->{$priceLevelEntity};
        my $raw = ref $state eq 'HASH' ? $state->{state} : undef;
        $priceLevel = relativePriceLevel($raw);
        $clockBackgroundColor = backgroundColorForValue(
            $raw,
            $clockBackground->{red_max},
            $clockBackground->{green_min},
        ) if defined $priceLevel;
    }
    if ($explicitEntity eq '' && !defined $clockBackgroundColor) {
        # Missing derived scores retain the older advice fallback. An
        # explicit override never silently switches to a different sensor.
        $clockBackgroundColor = $adviceBackgroundColor;
        $clockBackgroundColor = $countdownBackgroundColor
            if !defined $clockBackgroundColor;
    }

    $request->addResult('rotation',        0 + $rotation);
    $request->addResult('mode',            $mode);
    $request->addResult('screens',         \@outScreens);
    $request->addResult('clock_background', $clockBackgroundColor);
    $request->addResult('price_level', defined $priceLevel ? 0 + $priceLevel : undef);
    $request->setStatusDone();
}

sub _appletZipPath {
    return catfile(dirname(__FILE__), 'AppletDist', 'HAQuadrant.zip');
}

sub _appletZipSha1 {
    my $zipPath = _appletZipPath();
    return undef unless -r $zipPath;

    open my $fh, '<:raw', $zipPath or return undef;
    local $/;
    my $bytes = <$fh>;
    close $fh;

    return sha1_hex($bytes);
}

sub getJiveExtensions {
    my ($args) = @_;
    my $cb = $args->{cb};
    my $pt = $args->{pt} || [];

    my @res;
    my $type   = $args->{type}   || '';
    my $target = $args->{target} || '';

    if ($type eq 'applet' && ($target eq '' || $target =~ /^(?:baby|fab4|jive|squeezeplay|jivelite)$/i)) {
        my $sha1 = _appletZipSha1();
        if (defined $sha1) {
            my $serverUrl = eval {
                require Slim::Utils::Network;
                Slim::Utils::Network::serverURL();
            } || 'http://localhost:9000';
            $serverUrl =~ s{/+$}{};

            push @res, {
                name    => 'HAQuadrant',
                title   => string('PLUGIN_HAQUADRANT'),
                desc    => string('PLUGIN_HAQUADRANT_DESC'),
                creator => 'thomaskoopmans',
                version => $VERSION,
                url     => $serverUrl . '/plugins/HAQuadrant/HAQuadrant.zip',
                relurl  => '/plugins/HAQuadrant/HAQuadrant.zip',
                sha     => $sha1,
            };
        }
    }

    if (ref($cb) eq 'CODE') {
        $cb->(@$pt, \@res);
    }

    return \@res;
}

sub buildRepoXml {
    my ($hostHeader, $version, $sha1) = @_;
    $hostHeader ||= 'localhost:9000';
    $version    ||= $VERSION;
    $sha1       ||= '';

    my $zipUrl = "http://${hostHeader}/plugins/HAQuadrant/HAQuadrant.zip";

    return <<"XML";
<?xml version="1.0" encoding="UTF-8"?>
<extensions>
  <applets>
    <applet name="HAQuadrant"
            creator="thomaskoopmans"
            minTarget="7.7"
            maxTarget="*"
            target="baby|fab4|jive|squeezeplay|jivelite"
            version="$version"
            url="$zipUrl"
            sha="$sha1">
      <title lang="EN">HA Quadrant Screensaver</title>
      <title lang="NL">HA Quadrant-screensaver</title>
      <desc lang="EN">Four rotating screen types: quadrants, a price-colored clock, a Wattson power display and a large Home Assistant energy dashboard, designed for reading at two meters.</desc>
      <desc lang="NL">Vier roterende schermtypes: quadranten, een klok die meekleurt met de stroomprijs, een Wattson-vermogensweergave en een groot Home Assistant-energiedashboard, ontworpen om op twee meter afstand te lezen.</desc>
    </applet>
  </applets>
</extensions>
XML
}

sub handleRepoXml {
    my ($client, $params, $callback, $httpClient, $response) = @_;

    my $zipPath = _appletZipPath();
    if (!-r $zipPath) {
        $response->code(404);
        $response->header('Content-Type' => 'text/plain; charset=utf-8');
        my $msg = string('PLUGIN_HAQUADRANT_ZIP_MISSING') . "\n";
        return \$msg;
    }

    open my $fh, '<:raw', $zipPath or do {
        $response->code(500);
        my $msg = "Failed to read HAQuadrant.zip\n";
        return \$msg;
    };
    local $/;
    my $bytes = <$fh>;
    close $fh;

    my $sha1 = sha1_hex($bytes);
    my $host = $params->{host} || '';
    if (!$host && $response && $response->request && $response->request->header('Host')) {
        $host = $response->request->header('Host');
    }
    $host ||= 'localhost:9000';

    my $xml = buildRepoXml($host, $VERSION, $sha1);
    $response->code(200);
    $response->header('Content-Type'  => 'application/xml; charset=utf-8');
    $response->header('Cache-Control' => 'no-cache');
    return \$xml;
}

sub handleAppletZip {
    my ($client, $params, $callback, $httpClient, $response) = @_;

    my $zipPath = _appletZipPath();
    if (!-r $zipPath) {
        $response->code(404);
        $response->header('Content-Type' => 'text/plain; charset=utf-8');
        my $msg = "HAQuadrant.zip not found.\n";
        return \$msg;
    }

    open my $fh, '<:raw', $zipPath or do {
        $response->code(500);
        my $msg = "Failed to open HAQuadrant.zip\n";
        return \$msg;
    };
    local $/;
    my $bytes = <$fh>;
    close $fh;

    $response->code(200);
    $response->header('Content-Type'  => 'application/zip');
    $response->header('Cache-Control' => 'no-cache');
    return \$bytes;
}

1;
