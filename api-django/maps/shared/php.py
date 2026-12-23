"""PHP behaviours the API's numbers and JSON depend on."""
import json
from decimal import ROUND_HALF_UP, Decimal

from django.http import HttpResponse


def php_round(x, digits=0):
    """PHP round(): halves go away from zero (Python's round() goes to even). Returns a float."""
    q = Decimal(repr(float(x))).quantize(Decimal(1).scaleb(-digits), rounding=ROUND_HALF_UP)
    return float(q)


def _php(value):
    """json_encode without JSON_PRESERVE_ZERO_FRACTION writes 8.0 as 8."""
    if isinstance(value, float):
        return int(value) if value.is_integer() and abs(value) < 1e18 else value
    if isinstance(value, dict):
        return {k: _php(v) for k, v in value.items()}
    if isinstance(value, (list, tuple)):
        return [_php(v) for v in value]
    return value


def compact(data):
    """Laravel's response()->json(): escaped unicode and slashes, no spaces."""
    return json.dumps(_php(data), ensure_ascii=True, separators=(",", ":")).replace("/", "\\/")


def pretty(data):
    """Laravel's exception JSON: JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES."""
    return json.dumps(_php(data), ensure_ascii=True, indent=4)


def respond(data, status=200, headers=None):
    resp = HttpResponse(compact(data).encode(), status=status, content_type="application/json")
    for k, v in (headers or {}).items():
        resp[k] = str(v)
    return resp


def no_content():
    response = HttpResponse(status=204)
    del response["Content-Type"]   # Laravel's 204 carries none
    return response
