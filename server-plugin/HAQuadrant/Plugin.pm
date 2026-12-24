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
use Slim::Utils::Prefs;
use Slim::Web::Pages;

use Plugins::HAQuadrant::Util qw(
    parseScreensConfig formatValue resolveHAConfig sanitizeRotation
    backgroundColorForValue wattsonLevelForValue cheapCountdown $VIRTUAL_COUNTDOWN
);

our $VERSION = '1.2.2';

my $log = Slim::Utils::Log->addLogCategory({
    category     => 'plugin.haquadrant',
    defaultLevel => 'INFO',
    description  => 'PLUGIN_HAQUADRANT',
});

my $prefs = preferences('plugin.haquadrant');

my $DEFAULT_CONFIG = <<'EOF';
# Screen types: quadrants (default), clock, wattson and energy.
# --- starts another screen. Wattson takes max 1 cell; quadrants and Energy max 4.
# Clock takes no cells. Energy order: left primary, right primary, balance, temperature.
# One cell per line: entity | label | unit | decimals | low | high
# virtual.cheap_countdown shows minutes until cheap power ends or starts.
clock
---
sensor.current_percentage_in_electricity_price_range | Price now | % | 0
virtual.cheap_countdown | Cheap power | min | 0
EOF

sub initPlugin {
    my $class = shift;

    $prefs->init({
        ha_url           => '',
        ha_token         => '',
        rotation_seconds      => 10,
        forecast_entity       => 'sensor.meterkast_energy_price_forecast_eu_nl_price_forecast_series',
        clock_background_entity => 'sensor.current_percentage_in_electricity_price_range',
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
    my $clockBackground = {
        entity    => $prefs->get('clock_background_entity') || '',
        red_max   => $prefs->get('clock_red_max'),
        green_min => $prefs->get('clock_green_min'),
    };

    my %sourceOf;
    $sourceOf{ $clockBackground->{entity} } = 1
        if $clockBackground->{entity} ne '';

    for my $screen (@$screens) {
        for my $cell (@{ $screen->{cells} }) {
            my $source = $cell->{entity} eq $VIRTUAL_COUNTDOWN
                ? $forecastEntity
                : $cell->{entity};
            $cell->{source} = $source;
            $sourceOf{$source} = 1 if $source ne '';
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
    for my $screen (@$screens) {
        my $screenType = $screen->{type} || 'quadrants';
        my @cells;
        for my $cell (@{ $screen->{cells} }) {
            my $state = $cell->{source} ? $states->{ $cell->{source} } : undef;

            if ($cell->{entity} eq $VIRTUAL_COUNTDOWN) {
                my $cd = cheapCountdown($state);
                my $hasMinutes = $cd && defined $cd->{minutes};
                push @cells, {
                    label => $cell->{label},
                    value => $hasMinutes ? sprintf('%d', $cd->{minutes}) : '--',
                    unit  => $cell->{unit} ne '' ? $cell->{unit} : 'min',
                    ok    => $hasMinutes ? 1 : 0,
                    color => $cd ? $cd->{color} : undef,
                };
                next;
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
        push @outScreens, {
            type  => $screenType,
            cells => \@cells,
        };
    }

    my $clockBackgroundColor;
    if ($clockBackground->{entity} ne '') {
        my $state = $states->{ $clockBackground->{entity} };
        my $raw = ref $state eq 'HASH' ? $state->{state} : undef;
        $clockBackgroundColor = backgroundColorForValue(
            $raw,
            $clockBackground->{red_max},
            $clockBackground->{green_min},
        );
    }

    $request->addResult('rotation',        0 + $rotation);
    $request->addResult('mode',            $mode);
    $request->addResult('screens',         \@outScreens);
    $request->addResult('clock_background', $clockBackgroundColor);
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
                title   => 'HA Quadrant Screensaver',
                desc    => 'Four large-screen layouts: quadrants, clock, Wattson power colors and a photo-inspired Home Assistant energy dashboard.',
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
      <desc lang="EN">Four rotating screen types: quadrants, a price-colored clock, a Wattson power display and a large Home Assistant energy dashboard for reading at two meters.</desc>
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
        my $msg = "HAQuadrant.zip not found in AppletDist. Run scripts/build.sh first.\n";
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
