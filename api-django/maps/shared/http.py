"""The Laravel route middleware, as one decorator:

    @endpoint(auth=True, throttle=120, bind={"ride": Ride})
    def show(request, ride): ...

Order as Laravel runs it: auth:sanctum, the throttle, route-model binding, then the
`active` check; errors are rendered as Laravel's handler renders them.
"""
import json
import re
from functools import wraps

from django.contrib.staticfiles import finders
from django.contrib.staticfiles.views import serve
from django.http import QueryDict
from django.views.decorators.csrf import csrf_exempt

from . import ratelimit
from .clock import now
from .errors import ApiError, HttpError, MethodNotAllowed, ModelNotFound, ServerError, Unauthenticated, render

NO_TRIM = {"password", "password_confirmation", "current_password"}
SUSPENDED = "حسابك موقوف. تواصل مع ترياق."
_BIGINT = 9223372036854775807


def _clean(value, key=None):
    """TrimStrings + ConvertEmptyStringsToNull."""
    if isinstance(value, str):
        if key not in NO_TRIM:
            value = value.strip()
        return None if value == "" else value
    if isinstance(value, list):
        return [_clean(v) for v in value]
    if isinstance(value, dict):
        return {k: _clean(v, k) for k, v in value.items()}
    return value


def _query(qd):
    data = {}
    for k in qd:
        vals = qd.getlist(k)
        if k.endswith("[]"):
            data[k[:-2]] = vals
        else:
            data[k] = vals[-1] if vals else None
    return data


def inputs(request):
    """$request->all(): the body over the query string, trimmed, '' as null."""
    if hasattr(request, "_inputs"):
        return request._inputs
    data = _query(request.GET)
    ctype = request.META.get("CONTENT_TYPE", "")
    if "json" in ctype:
        try:
            body = json.loads(request.body or b"null")
        except ValueError:
            body = None
        if isinstance(body, dict):
            data.update(body)
    elif request.method != "GET" and isinstance(request.POST, QueryDict):
        data.update(_query(request.POST))
    request._inputs = {k: _clean(v, k) for k, v in data.items()}
    return request._inputs


def boolean(request, name):
    """$request->boolean(): FILTER_VALIDATE_BOOLEAN."""
    v = inputs(request).get(name)
    if isinstance(v, bool):
        return v
    return str(v).strip().lower() in ("1", "true", "on", "yes") if v is not None else False


def header(request, name):
    return request.META.get("HTTP_" + name.upper().replace("-", "_")) or None


def token_user(request):
    from ..models import PersonalAccessToken, User
    from . import crypto

    auth = request.META.get("HTTP_AUTHORIZATION", "")
    if auth[:7].lower() != "bearer ":
        return None
    plain = auth[7:].strip()
    if not plain:
        return None
    if "|" in plain:
        token_id, secret = plain.split("|", 1)
        if not token_id.isdigit():
            return None
        row = PersonalAccessToken.objects.filter(pk=int(token_id)).first()
        if row is None or not crypto.equals(row.token, crypto.sha256(secret)):
            return None
    else:
        row = PersonalAccessToken.objects.filter(token=crypto.sha256(plain)).first()
        if row is None:
            return None
    if row.expires_at is not None and row.expires_at <= now() or row.tokenable_type != PersonalAccessToken.USER_TYPE:
        return None
    user = User.objects.filter(pk=row.tokenable_id).first()
    if user is None:
        return None
    t = now()
    PersonalAccessToken.objects.filter(pk=row.pk).update(last_used_at=t, updated_at=t)
    user.current_token = row
    return user


def find(model, key, **filters):
    """Implicit route-model binding (a non-number id is a database error there: 500)."""
    try:
        pk = int(key)
    except (TypeError, ValueError):
        raise ServerError()
    if not str(key).lstrip("-").isdigit() or abs(pk) > _BIGINT:
        raise ServerError()
    obj = model.objects.filter(pk=pk, **filters).first()
    if obj is None:
        raise ModelNotFound(model.__name__, key)
    return obj


def endpoint(auth=False, active=None, throttle=None, bind=None):
    active = auth if active is None else active

    def decorate(view):
        @wraps(view)
        def wrapped(request, **kwargs):
            limits = {}
            try:
                if auth:
                    user = token_user(request)
                    if user is None:
                        raise Unauthenticated()
                    request.api_user = user
                if throttle:
                    limits = ratelimit.hit(request, throttle)
                for name, model in (bind or {}).items():
                    kwargs[name] = find(model, kwargs[name])
                if active and request.api_user.is_suspended():
                    raise HttpError(403, SUSPENDED)
                resp = view(request, **kwargs)
            except ApiError as exc:
                resp = render(exc)
            except Exception as exc:  # noqa: BLE001 - Laravel's "Server Error"
                resp = render(exc)
            for k, v in limits.items():
                resp[k] = str(v)
            return resp

        return wrapped

    return decorate


def route(**handlers):
    """One URL, several methods: route(GET=show, POST=register); others get Laravel's 405."""
    views = {m.upper(): v for m, v in handlers.items()}

    @csrf_exempt
    def dispatch(request, **kwargs):
        method = request.method
        view = views.get(method) or (views.get("GET") if method == "HEAD" else None)
        if view is None:
            return render(MethodNotAllowed(request, list(views)))
        return view(request, **kwargs)

    return dispatch


class StaticAdminFiles:
    """Serves the admin's CSS/JS (no separate web server for them in the container)."""

    def __init__(self, get_response):
        self.get_response = get_response

    def __call__(self, request):
        if request.path.startswith("/static/") and request.method in ("GET", "HEAD"):
            path = request.path[len("/static/"):]
            if finders.find(path):
                resp = serve(request, path, insecure=True)
                resp["Cache-Control"] = "public, max-age=86400"
                return resp
        return self.get_response(request)
