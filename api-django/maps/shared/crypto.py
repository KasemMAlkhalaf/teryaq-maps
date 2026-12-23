"""Laravel-compatible secrets: bcrypt passwords ($2y$) and Sanctum tokens ("id|secret", sha256 stored)."""
import hashlib
import hmac as _hmac
import os
import secrets
import string
import zlib

import bcrypt
from django.conf import settings


def hash_password(plain):
    rounds = int(os.environ.get("BCRYPT_ROUNDS", "4" if settings.TESTING else "12"))
    return bcrypt.hashpw(str(plain).encode()[:72], bcrypt.gensalt(rounds)).decode().replace("$2b$", "$2y$", 1)


def check_password(plain, hashed):
    if not hashed or plain is None:
        return False
    try:
        return bcrypt.checkpw(str(plain).encode()[:72], hashed.replace("$2y$", "$2b$", 1).encode())
    except ValueError:
        return False


def equals(a, b):
    return _hmac.compare_digest(str(a or ""), str(b or ""))


def hmac_with(secret, value):
    return _hmac.new(str(secret).encode(), str(value).encode(), hashlib.sha256).hexdigest()


def sha256(value):
    return hashlib.sha256(str(value).encode()).hexdigest()


_ALNUM = string.ascii_letters + string.digits


def new_token_secret():
    """Sanctum 4: 40 random characters plus their crc32b checksum."""
    body = "".join(secrets.choice(_ALNUM) for _ in range(40))
    return body + format(zlib.crc32(body.encode()) & 0xFFFFFFFF, "08x")
