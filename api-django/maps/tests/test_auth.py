from maps.models import User
from maps.shared import phone

from .base import ApiTest, make_user


class AuthTest(ApiTest):
    def test_register_normalizes_phone_and_returns_token(self):
        r = self.post_json("/api/auth/register", {"name": " قاسم ", "phone": "0912 345 678", "password": "secret123"})
        self.assertEqual(r.status_code, 201)
        self.assertEqual(self.path(r, "user.name"), "قاسم")
        self.assertEqual(self.path(r, "user.phone"), "+963912345678")
        self.assertIn("token", r.json())
        self.assertNotIn("password", r.json()["user"])
        self.assertTrue(User.objects.filter(phone="+963912345678").exists())

    def test_register_rejects_duplicates_in_any_format(self):
        make_user(phone="+963912345678")
        r = self.post_json("/api/auth/register", {"name": "Someone", "phone": "00963912345678", "password": "secret123"})
        self.assertEqual(r.status_code, 422)
        self.assertEqual(self.path(r, "errors.phone.0"), "يوجد حساب مسجّل بهذا الرقم.")

    def test_register_validates_in_arabic(self):
        r = self.post_json("/api/auth/register", {"name": "Someone", "phone": "0112345678", "password": "onlyletters"})
        self.assertEqual(r.status_code, 422)
        self.assertEqual(self.path(r, "errors.phone.0"), "أدخل رقم موبايل سوري صحيح، مثل 0912345678.")
        self.assertEqual(self.path(r, "errors.password.0"), "كلمة المرور يجب أن تحتوي على أحرف وأرقام معًا.")
        self.assertEqual(r.json()["message"], "أدخل رقم موبايل سوري صحيح، مثل 0912345678. (and 1 more error)")

    def test_login_with_any_phone_format(self):
        make_user(phone="+963933111222", password="secret123")
        r = self.post_json("/api/auth/login", {"phone": "+963 933 111 222", "password": "secret123"})
        self.assertEqual(r.status_code, 200)
        self.assertEqual(set(r.json()["user"]), {"id", "name", "phone", "created_at"})
        self.assertRegex(r.json()["token"], r"^\d+\|[A-Za-z0-9]{40}[0-9a-f]{8}$")

    def test_login_failure_does_not_reveal_whether_number_exists(self):
        make_user(phone="+963933111222", password="secret123")
        msg = "رقم الهاتف أو كلمة المرور غير صحيحة."
        for number in ("0933111222", "0999999999"):
            r = self.post_json("/api/auth/login", {"phone": number, "password": "wrong"})
            self.assertEqual(r.status_code, 422)
            self.assertEqual(self.path(r, "errors.phone.0"), msg)

    def test_me_and_logout_with_token(self):
        token = self.post_json("/api/auth/register", {"name": "قاسم", "phone": "0912345678", "password": "secret123"}).json()["token"]
        self.token = token
        self.assertEqual(self.path(self.get_json("/api/auth/me"), "user.phone"), "+963912345678")
        self.assertEqual(self.post_json("/api/auth/logout").status_code, 204)
        self.assertEqual(self.get_json("/api/auth/me").status_code, 401)

    def test_me_requires_auth(self):
        r = self.get_json("/api/auth/me")
        self.assertEqual(r.status_code, 401)
        self.assertEqual(r.content, b'{"message":"Unauthenticated."}')

    def test_suspended_accounts_are_refused(self):
        user = make_user(phone="+963933111222", password="secret123")
        self.acting_as(user)
        user.suspend("test")
        self.assertEqual(self.get_json("/api/auth/me").status_code, 401)  # tokens are gone
        self.token = None
        r = self.post_json("/api/auth/login", {"phone": "0933111222", "password": "secret123"})
        self.assertEqual(self.path(r, "errors.phone.0"), "حسابك موقوف. تواصل مع ترياق.")

    def test_phone_normalization(self):
        for value in ["0912345678", "912345678", "+963912345678", "00963912345678", "963-91-234-5678", "٠٩١٢٣٤٥٦٧٨"]:
            self.assertEqual(phone.normalize(value), "+963912345678", value)
        for value in ["0112345678", "09123", "+962791234567", "abc", ""]:
            self.assertIsNone(phone.normalize(value), value)

    def test_laravel_error_formats(self):
        r = self.get_json("/api/nope")
        self.assertEqual(r.status_code, 404)
        self.assertEqual(r.content.decode(), '{\n    "message": "The route api/nope could not be found."\n}')
        r = self.client.delete("/api/transit/lines")
        self.assertEqual(r.status_code, 405)
        self.assertIn("Supported methods: GET, HEAD.", r.json()["message"])
        r = self.get_json("/api/transit/lines/99999")
        self.assertEqual(r.json()["message"], "No query results for model [App\\Models\\TransitLine] 99999")
        self.assertEqual(r["X-RateLimit-Limit"], "120")
        self.assertEqual(self.get_json("/api/transit/lines/abc").json(), {"message": "Server Error"})

    def test_throttle_is_one_counter_per_client(self):
        for _ in range(10):
            self.post_json("/api/auth/login", {"phone": "0933111222", "password": "x"})
        r = self.post_json("/api/auth/register", {})
        self.assertEqual(r.status_code, 429)
        self.assertEqual(r.json(), {"message": "Too Many Attempts."})
        self.assertIn("Retry-After", r)
