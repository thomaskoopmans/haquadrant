package Plugins::HAQuadrant::Settings;

use strict;
use warnings;
use base qw(Slim::Web::Settings);

use Slim::Utils::Prefs;
use Plugins::HAQuadrant::Util ();

my $prefs = preferences('plugin.haquadrant');

sub name {
    return Slim::Web::HTTP::CSRF->protectName('PLUGIN_HAQUADRANT');
}

sub page {
    return Slim::Web::HTTP::CSRF->protectURI('plugins/HAQuadrant/settings/basic.html');
}

sub prefs {
    return (
        $prefs,
        qw(ha_url ha_token rotation_seconds forecast_entity power_entity screens_config
           clock_background_entity clock_red_max clock_green_min),
    );
}

sub handler {
    my ($class, $client, $params, $callback, @args) = @_;

    if ($params->{saveSettings}) {
        if (defined $params->{pref_rotation_seconds}) {
            $params->{pref_rotation_seconds} =
                Plugins::HAQuadrant::Util::sanitizeRotation($params->{pref_rotation_seconds});
        }
        if (defined $params->{pref_clock_red_max}) {
            $params->{pref_clock_red_max} =
                Plugins::HAQuadrant::Util::sanitizeThreshold($params->{pref_clock_red_max}, 30);
        }
        if (defined $params->{pref_clock_green_min}) {
            $params->{pref_clock_green_min} =
                Plugins::HAQuadrant::Util::sanitizeThreshold($params->{pref_clock_green_min}, 70);
        }
    }

    my ($baseUrl, $token, $mode) = Plugins::HAQuadrant::Util::resolveHAConfig(
        $prefs->get('ha_url'),
        $prefs->get('ha_token'),
        \%ENV,
    );
    $params->{ha_mode} = $mode;

    my $host = $params->{host} || 'localhost:9000';
    $params->{local_repo_url} = "http://${host}/plugins/HAQuadrant/repo.xml";

    return $class->SUPER::handler($client, $params, $callback, @args);
}

1;
