from django.contrib import admin
from django.db import connection
from django.http import HttpResponse
from django.urls import include, path

from maps.shared.errors import RouteNotFound, ServerError, render


def up(request):
    """Laravel's /up health route, plus a database check for the container healthcheck."""
    try:
        with connection.cursor() as c:
            c.execute("SELECT 1")
    except Exception:  # noqa: BLE001
        return HttpResponse('{"status":"down"}', status=503, content_type="application/json")
    return HttpResponse('{"status":"up"}', content_type="application/json")


urlpatterns = [
    path("up", up),
    path("admin/", admin.site.urls),
    path("api/", include("maps.urls")),
]


def handler404(request, exception=None):
    return render(RouteNotFound(request.path))


def handler500(request):
    return render(ServerError())
