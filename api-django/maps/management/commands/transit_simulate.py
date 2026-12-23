"""Moves the demo vehicles along their lines like live GPS (was teryaq:transit-simulate).
The worker container runs this forever; Laravel's schedule had no jobs of its own."""
import logging
import time

from django.core.management.base import BaseCommand
from django.db import close_old_connections

from maps import network

log = logging.getLogger("maps")
STEP = 5  # seconds between updates


class Command(BaseCommand):
    help = "Simulate GPS for the demo transit vehicles"

    def add_arguments(self, parser):
        parser.add_argument("--speed", type=float, default=3, help="route minutes per real minute")
        parser.add_argument("--once", action="store_true")

    def handle(self, *args, **opts):
        while True:
            try:
                close_old_connections()
                moved = network.tick(opts["speed"] * STEP / 60)
            except Exception:  # noqa: BLE001 - a bad tick never stops the buses for good
                if opts["once"]:
                    raise
                log.exception("simulator tick failed")
                moved = 0
            if opts["once"]:
                self.stdout.write(f"Moved {moved} vehicles.")
                return
            time.sleep(STEP)
