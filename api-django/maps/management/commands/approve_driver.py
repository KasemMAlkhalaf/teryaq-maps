"""Approve (or --suspend) a taxi driver by phone number (was taxi:approve-driver)."""
from django.core.management.base import BaseCommand, CommandError

from maps.models import Driver, User
from maps.shared import phone
from maps.shared.clock import now


class Command(BaseCommand):
    help = "Approve (or --suspend) a Teryaq Taxi driver by phone number"

    def add_arguments(self, parser):
        parser.add_argument("phone")
        parser.add_argument("--suspend", action="store_true")

    def handle(self, *args, **opts):
        user = User.objects.filter(phone=phone.normalize(opts["phone"]) or opts["phone"]).first()
        driver = Driver.objects.filter(user_id=user.id).first() if user else None
        if driver is None:
            raise CommandError("No driver application for this phone number.")
        suspend = opts["suspend"]
        driver.change(status=Driver.SUSPENDED if suspend else Driver.APPROVED, approved_at=None if suspend else now(),
                      is_online=False if suspend else driver.is_online)
        self.stdout.write(("Suspended " if suspend else "Approved ") + f"{user.name} ({driver.vehicle_make} {driver.plate_number}).")
