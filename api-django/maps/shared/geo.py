"""Distances and city travel times (was App.Support.Geo)."""
import math

from django.conf import settings

from .php import php_round


def distance(lat1, lng1, lat2, lng2):
    """Great-circle distance in meters."""
    r = 6371000
    d_lat = math.radians(lat2 - lat1)
    d_lng = math.radians(lng2 - lng1)
    a = math.sin(d_lat / 2) ** 2 + math.cos(math.radians(lat1)) * math.cos(math.radians(lat2)) * math.sin(d_lng / 2) ** 2
    return 2 * r * math.asin(min(1, math.sqrt(a)))


def city_eta(meters):
    """Seconds for a car to cover a straight-line distance in the city."""
    speed = settings.TAXI["city_speed_kmh"] / 3.6
    return int(max(60, php_round(meters * 1.3 / speed)))
