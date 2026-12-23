"""Syrian mobile numbers, normalized to +9639XXXXXXXX (was App.Support.SyrianPhone)."""
import re

PATTERN = r"/^\+9639\d{8}$/"
_ARABIC = str.maketrans("٠١٢٣٤٥٦٧٨٩", "0123456789")


def normalize(value):
    if isinstance(value, bool) or not isinstance(value, (str, int)):
        return None
    value = str(value)
    digits = re.sub(r"[\s\-().]", "", value.translate(_ARABIC))
    m = re.fullmatch(r"(?:\+|00)?963(9\d{8})", digits) or re.fullmatch(r"0?(9\d{8})", digits)
    return "+963" + m.group(1) if m else None


def format(e164):
    m = re.fullmatch(r"\+963(9\d{2})(\d{3})(\d{3})", e164 or "")
    return f"0{m.group(1)} {m.group(2)} {m.group(3)}" if m else (e164 or "")


def display(e164):
    return "\u2066" + format(e164) + "\u2069"


def search_digits(text):
    digits = re.sub(r"\D", "", str(text).translate(_ARABIC))
    return re.sub(r"^(00)?963", "", digits).lstrip("0")
