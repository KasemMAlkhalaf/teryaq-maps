"""Token sign-up and sign-in for the apps (was AuthController + Sanctum)."""
from .models import PersonalAccessToken, User
from .shared import crypto, phone
from .shared.clock import iso
from .shared.errors import ValidationFailed
from .shared.http import endpoint, inputs, route
from .shared.php import no_content, respond
from .shared.validation import validate

REGISTER_RULES = {
    "name": ["required", "string", "min:2", "max:100"],
    "phone": ["required", "string", "regex:" + phone.PATTERN, "unique:users,phone"],
    # At least one letter (any script, Arabic included) and one digit.
    "password": ["required", "string", "min:8", "max:100", r"regex:/^(?=.*\pL)(?=.*\d).+$/u"],
}
REGISTER_MESSAGES = {
    "name.required": "الاسم مطلوب.",
    "name.min": "الاسم قصير جدًا.",
    "name.max": "الاسم طويل جدًا.",
    "phone.required": "رقم الهاتف مطلوب.",
    "phone.regex": "أدخل رقم موبايل سوري صحيح، مثل 0912345678.",
    "phone.unique": "يوجد حساب مسجّل بهذا الرقم.",
    "password.required": "كلمة المرور مطلوبة.",
    "password.min": "كلمة المرور يجب أن تكون 8 أحرف على الأقل.",
    "password.max": "كلمة المرور طويلة جدًا.",
    "password.regex": "كلمة المرور يجب أن تحتوي على أحرف وأرقام معًا.",
}
BAD_LOGIN = "رقم الهاتف أو كلمة المرور غير صحيحة."
SUSPENDED = "حسابك موقوف. تواصل مع ترياق."


def present(user):
    return {"id": user.id, "name": user.name, "phone": user.phone, "created_at": iso(user.created_at)}


def issue_token(user, name):
    secret = crypto.new_token_secret()
    row = PersonalAccessToken.objects.create(
        tokenable_type=PersonalAccessToken.USER_TYPE, tokenable_id=user.id, name=name,
        token=crypto.sha256(secret), abilities='["*"]')
    return f"{row.id}|{secret}"


def _with_token(request, user, status=200):
    agent = request.META.get("HTTP_USER_AGENT", "").encode()[:100].decode("utf-8", "ignore")
    return respond({"user": present(user), "token": issue_token(user, agent or "app")}, status)


def _phone_input(request):
    data = inputs(request)
    data["phone"] = phone.normalize(data.get("phone")) or data.get("phone")
    return data


@endpoint(throttle=10)
def register(request):
    data = _phone_input(request)
    validate(data, REGISTER_RULES, REGISTER_MESSAGES)
    user = User(name=data["name"], phone=data["phone"])
    user.set_password(data["password"])
    user.save()
    return _with_token(request, user, 201)


@endpoint(throttle=10)
def login(request):
    data = _phone_input(request)
    validate(data, {"phone": ["required", "string"], "password": ["required", "string"]},
             {"phone.required": "رقم الهاتف مطلوب.", "password.required": "كلمة المرور مطلوبة."})
    user = User.objects.filter(phone=data["phone"]).first()
    # Same message either way, so the API doesn't reveal which numbers have accounts.
    if user is None or not user.check_password(data["password"]):
        raise ValidationFailed.one("phone", BAD_LOGIN)
    if user.is_suspended():
        raise ValidationFailed.one("phone", SUSPENDED)
    return _with_token(request, user)


@endpoint(auth=True)
def me(request):
    return respond({"user": present(request.api_user)})


@endpoint(auth=True)
def logout(request):
    PersonalAccessToken.objects.filter(pk=request.api_user.current_token.pk).delete()
    return no_content()


register_view = route(POST=register)
login_view = route(POST=login)
me_view = route(GET=me)
logout_view = route(POST=logout)
