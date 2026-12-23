"""Errors as Laravel's default handler renders them for api/* requests."""
import logging

from django.http import HttpResponse

from .php import compact, pretty

log = logging.getLogger("maps")


class ApiError(Exception):
    status = 500
    message = "Server Error"
    pretty = True

    def __init__(self, message=None, status=None, headers=None):
        super().__init__(message or self.message)
        if message is not None:
            self.message = message
        if status is not None:
            self.status = status
        self.headers = headers or {}

    def body(self):
        return {"message": self.message}


class HttpError(ApiError):
    """abort($status, $message)."""

    def __init__(self, status, message=""):
        super().__init__(message, status)


class ServerError(ApiError):
    pass


class Unauthenticated(ApiError):
    status = 401
    message = "Unauthenticated."
    pretty = False


class ModelNotFound(ApiError):
    status = 404

    def __init__(self, model, key):
        super().__init__(f"No query results for model [App\\Models\\{model}] {key}")


class RouteNotFound(ApiError):
    status = 404

    def __init__(self, path):
        super().__init__(f"The route {path.lstrip('/')} could not be found.")


class MethodNotAllowed(ApiError):
    status = 405

    def __init__(self, request, methods):
        allowed = []
        for m in methods:
            allowed.append(m)
            if m == "GET":
                allowed.append("HEAD")
        super().__init__(f"The {request.method} method is not supported for route {request.path.strip('/')}. "
                         f"Supported methods: {', '.join(allowed)}.", headers={"Allow": ", ".join(allowed)})


class TooManyAttempts(ApiError):
    status = 429
    message = "Too Many Attempts."


class ValidationFailed(ApiError):
    status = 422
    pretty = False

    def __init__(self, errors):
        self.errors = errors
        messages = [m for ms in errors.values() for m in ms]
        summary = messages[0] if messages else "The given data was invalid."
        if len(messages) > 1:
            n = len(messages) - 1
            summary += f" (and {n} more {'error' if n == 1 else 'errors'})"
        super().__init__(summary)

    @classmethod
    def one(cls, field, message):
        return cls({field: [message]})

    def body(self):
        return {"message": self.message, "errors": self.errors}


def render(exc):
    if not isinstance(exc, ApiError):
        log.exception("Unhandled error", exc_info=exc)
        exc = ServerError()
    text = pretty(exc.body()) if exc.pretty else compact(exc.body())
    resp = HttpResponse(text.encode(), status=exc.status, content_type="application/json")
    for k, v in exc.headers.items():
        resp[k] = str(v)
    return resp
