from django.urls import re_path

from . import accounts, taxi, transit
from .shared.http import route


def r(pattern, view):
    return re_path(r"^" + pattern + r"/?$", view)


urlpatterns = [
    r("auth/register", accounts.register_view),
    r("auth/login", accounts.login_view),
    r("auth/me", accounts.me_view),
    r("auth/logout", accounts.logout_view),

    r("taxi/quote", route(POST=taxi.quote)),
    r("taxi/rides", route(POST=taxi.store)),
    r("taxi/rides/current", route(GET=taxi.current)),
    r("taxi/rides/(?P<ride>[^/]+)", route(GET=taxi.show)),
    r("taxi/rides/(?P<ride>[^/]+)/cancel", route(POST=taxi.cancel)),
    r("taxi/rides/(?P<ride>[^/]+)/rate", route(POST=taxi.rate)),
    r("taxi/rides/(?P<ride>[^/]+)/messages", route(GET=taxi.messages_list, POST=taxi.messages_send)),

    r("driver", route(GET=taxi.driver_show, POST=taxi.driver_register)),
    r("driver/availability", route(POST=taxi.availability)),
    r("driver/location", route(POST=taxi.location)),
    r("driver/rides/available", route(GET=taxi.available)),
    r("driver/rides/current", route(GET=taxi.driver_current)),
    r("driver/rides/(?P<ride>[^/]+)/accept", route(POST=taxi.accept)),
    r("driver/rides/(?P<ride>[^/]+)/arrived", route(POST=taxi.arrived)),
    r("driver/rides/(?P<ride>[^/]+)/start", route(POST=taxi.start)),
    r("driver/rides/(?P<ride>[^/]+)/complete", route(POST=taxi.complete)),
    r("driver/rides/(?P<ride>[^/]+)/release", route(POST=taxi.release)),

    r("transit/stops/nearby", route(GET=transit.nearby)),
    r("transit/stops/(?P<stop>[^/]+)", route(GET=transit.stop)),
    r("transit/lines", route(GET=transit.lines)),
    r("transit/lines/(?P<line>[^/]+)", route(GET=transit.line)),
    r("transit/cities", route(GET=transit.cities)),
    r("transit/trips", route(GET=transit.trips)),
    r("transit/plan", route(GET=transit.plan)),
    r("transit/tracker", route(GET=transit.tracker)),
    r("transit/tracker/location", route(POST=transit.tracker_location)),

    r("payments/teryaq-bank/webhook", route(POST=taxi.webhook)),
]
