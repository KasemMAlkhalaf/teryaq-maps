"""The demo transit network (approximate, labelled تجريبي), or --clear it (was teryaq:transit-demo)."""
from django.core.management.base import BaseCommand

from maps import network


class Command(BaseCommand):
    help = "Load (or --clear) a demo transit network"

    def add_arguments(self, parser):
        parser.add_argument("--clear", action="store_true")

    def handle(self, *args, **opts):
        if opts["clear"]:
            network.clear()
            self.stdout.write("Demo transit data removed.")
            return
        self.stdout.write(f"Seeded {network.seed()}.")
        self.stdout.write("Run transit_simulate to keep the demo vehicles moving.")
