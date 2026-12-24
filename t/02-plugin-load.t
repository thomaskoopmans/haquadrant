use strict;
use warnings;
use Test::More;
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
    sub import { }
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
    $INC{'Slim/Utils/Prefs.pm'} = __FILE__;
    package Slim::Utils::Prefs;
    our $VERSION = 1;
    sub preferences {
        return bless {}, 'Slim::Utils::Prefs';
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

done_testing();
