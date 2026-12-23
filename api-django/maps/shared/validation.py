"""Laravel's validator for the rules this API uses, with its messages and lookup order.

Every rule of a field runs (no bail), except that a failed `required` stops the field;
custom messages are found the way Laravel finds them (wildcards match one segment).
"""
import re
from datetime import datetime

from .errors import ValidationFailed

DEFAULTS = {
    "required": "The {attr} field is required.",
    "string": "The {attr} field must be a string.",
    "integer": "The {attr} field must be an integer.",
    "numeric": "The {attr} field must be a number.",
    "boolean": "The {attr} field must be true or false.",
    "array": "The {attr} field must be an array.",
    "min.numeric": "The {attr} field must be at least {0}.",
    "min.string": "The {attr} field must be at least {0} characters.",
    "min.array": "The {attr} field must have at least {0} items.",
    "max.numeric": "The {attr} field must not be greater than {0}.",
    "max.string": "The {attr} field must not be greater than {0} characters.",
    "max.array": "The {attr} field must not have more than {0} items.",
    "between.numeric": "The {attr} field must be between {0} and {1}.",
    "between.string": "The {attr} field must be between {0} and {1} characters.",
    "between.array": "The {attr} field must have between {0} and {1} items.",
    "in": "The selected {attr} is invalid.",
    "regex": "The {attr} field format is invalid.",
    "unique": "The {attr} has already been taken.",
    "date_format": "The {attr} field must match the format {0}.",
    "different": "The {attr} field and {other} must be different.",
}
SIZE_RULES = ("min", "max", "between")
_MISSING = object()
_NUM = re.compile(r"^\s*[+-]?(\d+(\.\d*)?|\.\d+)([eE][+-]?\d+)?\s*$")
_INT = re.compile(r"^\s*[+-]?\d+\s*$")


def is_numeric(v):
    if isinstance(v, bool):
        return False
    if isinstance(v, (int, float)):
        return True
    return isinstance(v, str) and bool(_NUM.match(v))


def is_integer(v):
    if isinstance(v, bool):
        return False
    if isinstance(v, int):
        return True
    if isinstance(v, float):
        return v.is_integer()
    return isinstance(v, str) and bool(_INT.match(v))


def dget(data, path, default=None):
    cur = data
    for seg in path.split("."):
        if isinstance(cur, dict) and seg in cur:
            cur = cur[seg]
        elif isinstance(cur, list) and seg.isdigit() and int(seg) < len(cur):
            cur = cur[int(seg)]
        else:
            return default
    return cur


def _message(messages, field, rule):
    keys = [f"{field}.{rule}", rule, field]
    for key in keys:
        for source, msg in messages.items():
            if "*" in source:
                pattern = re.escape(source).replace("\\*", "([^.]*)")
                if re.fullmatch(pattern, key):
                    return msg
            elif source == key:
                return msg
    return None


def _php_regex(pattern):
    body, _, flags = pattern[1:].rpartition("/")
    body = body.replace("\\pL", "[^\\W\\d_]")
    return re.compile(body, re.I if "i" in flags else 0)


def _date_format(value, fmt):
    py = fmt.replace("Y", "%Y").replace("m", "%m").replace("d", "%d").replace("H", "%H").replace("i", "%M").replace("s", "%S")
    try:
        return datetime.strptime(str(value), py).strftime(py) == str(value)
    except ValueError:
        return False


def validate(data, rules, messages=None):
    """rules: {"pickup.lat": ["required", "numeric", "between:32.2,37.4"]} or "a|b" strings;
    a callable rule (value, data) -> message|None stands for custom rules like unique."""
    messages = messages or {}
    errors = {}
    for field, spec in rules.items():
        rule_list = spec.split("|") if isinstance(spec, str) else list(spec)
        names = [r.split(":", 1)[0] for r in rule_list if isinstance(r, str)]
        value = dget(data, field, _MISSING)
        present = value is not _MISSING
        if not present:
            value = None
        numeric_rules = "numeric" in names or "integer" in names
        attr = field.replace("_", " ")

        def fail(rule, size_type=None, args=(), other=None):
            msg = _message(messages, field, rule)
            if msg is None:
                msg = DEFAULTS[f"{rule}.{size_type}" if size_type else rule].format(
                    *args, attr=attr, other=(other or "").replace("_", " "))
            errors.setdefault(field, []).append(msg)

        empty = value is None or (isinstance(value, str) and value.strip() == "") or value == [] or value == {}
        if "required" in names and empty:
            fail("required")
            continue
        if not present or (value is None and "nullable" in names):
            continue
        for rule in rule_list:
            if callable(rule):
                msg = rule(value, data)
                if msg:
                    errors.setdefault(field, []).append(msg)
                continue
            name, _, arg = rule.partition(":")
            args = arg.split(",") if arg else []
            bad = False
            if name in ("required", "nullable", "sometimes"):
                continue
            if name == "string":
                bad = not isinstance(value, str)
            elif name == "numeric":
                bad = not is_numeric(value)
            elif name == "integer":
                bad = not is_integer(value)
            elif name == "boolean":
                bad = value not in (True, False, 0, 1, "0", "1")
            elif name == "array":
                bad = not isinstance(value, (dict, list))
            elif name in SIZE_RULES:
                if numeric_rules and is_numeric(value):
                    size = float(value)
                elif isinstance(value, (dict, list)):
                    size = len(value)
                else:
                    size = len("" if value is None else str(value))
                if name == "min":
                    bad = size < float(args[0])
                elif name == "max":
                    bad = size > float(args[0])
                else:
                    bad = not (float(args[0]) <= size <= float(args[1]))
                if bad:
                    kind = "numeric" if numeric_rules else "array" if "array" in names else "string"
                    fail(name, kind, args)
                continue
            elif name == "in":
                bad = isinstance(value, (dict, list)) or ("1" if value is True else "" if value is False else str(value)) not in args
            elif name == "regex":
                bad = not isinstance(value, (str, int, float)) or isinstance(value, bool) or not _php_regex(arg).search(str(value))
            elif name == "unique":
                from django.db import connection
                table, column = args[0], args[1] if len(args) > 1 else field
                with connection.cursor() as c:
                    c.execute(f'SELECT count(*) FROM "{table}" WHERE "{column}" = %s', [value])
                    bad = c.fetchone()[0] > 0
            elif name == "date_format":
                bad = not isinstance(value, str) or not _date_format(value, arg)
                if bad:
                    fail(name, None, args)
                continue
            elif name == "different":
                bad = dget(data, args[0], _MISSING) == value
                if bad:
                    fail(name, None, args, other=args[0])
                continue
            else:
                raise ValueError(f"Unknown rule {name}")
            if bad:
                fail(name, None, args)
    if errors:
        raise ValidationFailed(errors)
