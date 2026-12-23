"""Grant (or --revoke) panel access by phone number (was teryaq:make-admin)."""
from django.core.management.base import BaseCommand, CommandError

from maps.models import User
from maps.shared import phone


class Command(BaseCommand):
    help = "Grant (or --revoke) admin panel access by phone number"

    def add_arguments(self, parser):
        parser.add_argument("phone")
        parser.add_argument("--revoke", action="store_true")

    def handle(self, *args, **opts):
        user = User.objects.filter(phone=phone.normalize(opts["phone"]) or opts["phone"]).first()
        if user is None:
            raise CommandError("No account with this phone number. Sign up in the app first.")
        user.change(is_admin=not opts["revoke"])
        self.stdout.write(("Admin access granted to " if user.is_admin else "Admin access removed from ") + f"{user.name}.")
