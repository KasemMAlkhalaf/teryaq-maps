"""Demo drivers and rides for the panel, or --clear them (was teryaq:demo). Admin: 0999900000 / admin1234."""
from django.conf import settings
from django.core.management.base import BaseCommand, CommandError

from maps import demo


class Command(BaseCommand):
    help = "Load (or --clear) demo data for the admin panel"

    def add_arguments(self, parser):
        parser.add_argument("--clear", action="store_true")

    def handle(self, *args, **opts):
        if settings.APP_ENV == "production":
            raise CommandError("Not in production.")
        removed = demo.clear()
        if opts["clear"]:
            self.stdout.write(f"Removed {removed} demo accounts and their rides.")
            return
        self.stdout.write(demo.seed())
