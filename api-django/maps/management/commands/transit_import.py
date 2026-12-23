"""Load a city's network from maps/data/<city>_transit.json (was teryaq:transit-import)."""
from pathlib import Path

from django.core.management.base import BaseCommand

from maps import network

DATA = Path(__file__).resolve().parents[2] / "data"


class Command(BaseCommand):
    help = "Import a city public-transport network"

    def add_arguments(self, parser):
        parser.add_argument("city", nargs="?", default="damascus")
        parser.add_argument("--vehicles", type=int, default=0, help="demo vehicles per line, for the simulator")
        parser.add_argument("--clear", action="store_true")

    def handle(self, *args, **opts):
        if opts["clear"]:
            network.clear_import()
            self.stdout.write("Imported city lines removed.")
            return
        r = network.import_file(DATA / f"{opts['city']}_transit.json", opts["vehicles"])
        self.stdout.write(f"Imported {r['lines']} lines ({r['approximate']} approximate), {r['stops']} stops, "
                          f"{r['vehicles']} demo vehicles.")
