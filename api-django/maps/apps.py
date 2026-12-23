from django.apps import AppConfig
from django.contrib.admin import apps as admin_apps


class MapsConfig(AppConfig):
    default = True
    name = "maps"
    verbose_name = "ترياق"


class MapsAdminConfig(admin_apps.AdminConfig):
    """Django's admin, served by our staff site (was the Filament panel at /admin)."""
    default = False
    default_site = "maps.staff.StaffSite"
