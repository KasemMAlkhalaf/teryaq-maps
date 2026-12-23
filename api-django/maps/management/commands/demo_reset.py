"""The nightly demo reset (was `migrate:fresh && teryaq:demo && teryaq:transit-demo`)."""
from django.conf import settings
from django.core.management import call_command
from django.core.management.base import BaseCommand, CommandError
from django.db import connection


class Command(BaseCommand):
    help = "Drop every table, recreate the schema and load the demo data. Refused in production."

    def handle(self, *args, **opts):
        if settings.APP_ENV == "production":
            raise CommandError("demo_reset is refused in production.")
        with connection.cursor() as c:
            c.execute("DROP SCHEMA public CASCADE; CREATE SCHEMA public;")
        call_command("migrate", interactive=False, verbosity=0)
        call_command("createcachetable", verbosity=0)
        call_command("teryaq_demo")
        call_command("transit_demo")
