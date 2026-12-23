"""The staff panel at /admin (was Filament): Django's admin in Arabic, for active admins only.

Same pages as before: dashboard, live map, taxi settings, users, drivers, rides, and the
public-transport lines (with their stops and timetable), stops and vehicles.
"""
import math
from datetime import timedelta

from django import forms
from django.contrib import admin, messages
from django.db.models import Avg, Count, Q, Sum
from django.http import HttpResponseRedirect, JsonResponse
from django.shortcuts import get_object_or_404
from django.template.response import TemplateResponse
from django.urls import path, reverse
from django.utils.html import format_html, format_html_join

from .models import (Driver, Ride, RideMessage, Setting, TransitDeparture, TransitLine, TransitLineStop, TransitStop, TransitVehicle,
                     User)
from .shared import phone
from .shared.clock import now
from .shared.php import php_round
from .taxi import fare_for


class PhoneBackend:
    """Staff sign in with their phone (any format) and password; only active admins."""

    def authenticate(self, request, username=None, password=None, **kwargs):
        number = phone.normalize(username) or username
        user = User.objects.filter(phone=number).first()
        if user is None or not user.check_password(password) or not user.is_staff:
            return None
        return user

    def get_user(self, user_id):
        user = User.objects.filter(pk=user_id).first()
        return user if user is not None and user.is_staff else None


def money(n):
    return f"{int(n or 0):,} ل.س"


def since(dt):
    if dt is None:
        return "—"
    s = int((now() - dt).total_seconds())
    if s < 60:
        return "الآن"
    if s < 3600:
        return f"قبل {s // 60} د"
    if s < 86400:
        return f"قبل {s // 3600} س"
    return f"قبل {s // 86400} يوم"


def badge(text, color):
    return format_html('<span class="tq-badge tq-{}">{}</span>', color, text)


# ------------------------------------------------------------------- site
class TaxiSettingsForm(forms.Form):
    base = forms.IntegerField(label="فتحة العداد (ل.س)", min_value=0, max_value=1_000_000)
    per_km = forms.IntegerField(label="سعر الكيلومتر (ل.س)", min_value=0, max_value=1_000_000)
    per_minute = forms.IntegerField(label="سعر الدقيقة (ل.س)", min_value=0, max_value=1_000_000)
    minimum = forms.IntegerField(label="الحد الأدنى للأجرة (ل.س)", min_value=0, max_value=1_000_000)
    round_to = forms.IntegerField(label="تقريب الأجرة لأقرب (ل.س)", min_value=1, max_value=10_000,
                                  help_text="مثلاً 5 أو 10، لتسهيل الفراطة.")
    dispatch_radius_km = forms.DecimalField(label="نصف قطر البحث عن سائقين (كم)", min_value=0.5, max_value=50,
                                            decimal_places=1, help_text="السائق بيشوف الطلبات اللي ضمن هالمسافة منه.")
    request_ttl_minutes = forms.IntegerField(label="مدة انتظار الطلب (دقيقة)", min_value=1, max_value=60,
                                             help_text="إذا ما قبل حدا الطلب خلال هالمدة بينلغى ويتبلّغ الراكب.")


FARE_KEYS = ("base", "per_km", "per_minute", "minimum", "round_to")


MODEL_ADMINS = []


def register(model):
    """Collects the model admins; maps/admin.py registers them on admin.site.

    Building admin.site imports this module (default_site), so registering
    here at import time would land on a site that is then thrown away."""
    def wrap(cls):
        MODEL_ADMINS.append((model, cls))
        return cls
    return wrap


class StaffSite(admin.AdminSite):
    site_header = "ترياق · الإدارة"
    site_title = "ترياق"
    index_title = "الرئيسية"
    index_template = "admin/teryaq_index.html"

    def has_permission(self, request):
        return bool(getattr(request.user, "is_staff", False))

    def get_urls(self):
        return [
            path("live-map/", self.admin_view(self.live_map), name="live_map"),
            path("live-map/data/", self.admin_view(self.live_map_data), name="live_map_data"),
            path("taxi-settings/", self.admin_view(self.taxi_settings), name="taxi_settings"),
            *super().get_urls(),
        ]

    def each_context(self, request):
        ctx = super().each_context(request)
        if self.has_permission(request):
            ctx["pending_drivers"] = Driver.objects.filter(status=Driver.PENDING).count()
        return ctx

    # ----- dashboard (TaxiStats, RidesChart, PendingDrivers, LatestRides)
    def index(self, request, extra_context=None):
        t = now()
        today = t.replace(hour=0, minute=0, second=0)
        rides_today = Ride.objects.filter(created_at__gte=today)
        completed_today = rides_today.filter(status=Ride.COMPLETED)
        live_drivers = Driver.objects.filter(status=Driver.APPROVED, is_online=True,
                                             location_updated_at__gt=t - timedelta(seconds=120)).count()
        pending = Driver.objects.filter(status=Driver.PENDING).count()
        avg = Ride.objects.filter(rating__isnull=False, completed_at__gte=t - timedelta(days=30)).aggregate(a=Avg("rating"))["a"]
        accepted = list(Ride.objects.filter(accepted_at__isnull=False, created_at__gte=t - timedelta(days=7))
                        .values_list("created_at", "accepted_at"))
        secs = sum(abs((b - a).total_seconds()) for a, b in accepted) / len(accepted) if accepted else None
        accept = "—" if secs is None else (f"{int(php_round(secs))} ث" if secs < 60 else f"{php_round(secs / 60, 1):g} د")
        active = Ride.objects.filter(status__in=Ride.ACTIVE).count()
        new_users = User.objects.filter(created_at__gte=t - timedelta(days=7)).count()
        stats = [
            ("رحلات اليوم", rides_today.count(), f"{completed_today.count()} مكتملة · {active} جارية الآن", "primary"),
            ("أجور اليوم", money(completed_today.aggregate(s=Sum("fare"))["s"]), "مجموع أجور الرحلات المكتملة", "success"),
            ("سائقون متصلون الآن", live_drivers,
             f"{pending} طلب سائق بانتظار الموافقة" if pending else "ما في طلبات سائقين معلّقة",
             "warning" if pending else "gray"),
            ("المستخدمون", User.objects.count(), f"+{new_users} هالأسبوع", "info"),
            ("رضا الركاب", f"★ {php_round(avg, 1):.1f}" if avg else "—", "متوسط تقييم آخر 30 يوم", "warning"),
            ("سرعة القبول", accept, "متوسط الوقت لحتى يقبل سائق الطلب (آخر 7 أيام)", "gray"),
        ]
        days = [(today - timedelta(days=d)).date() for d in range(13, -1, -1)]
        counts = {}
        for created, status in Ride.objects.filter(created_at__gte=today - timedelta(days=13)).values_list("created_at", "status"):
            counts[(created.date(), status)] = counts.get((created.date(), status), 0) + 1
        top = max([counts.get((d, s), 0) for d in days for s in (Ride.COMPLETED, Ride.CANCELLED)] + [1])
        chart = []
        for d in days:
            done, cancelled = counts.get((d, Ride.COMPLETED), 0), counts.get((d, Ride.CANCELLED), 0)
            chart.append({"label": d.strftime("%m-%d"), "done": done, "cancelled": cancelled,
                          "done_h": round(done * 100 / top), "cancelled_h": round(cancelled * 100 / top)})
        context = {
            "stats": stats,
            "chart": chart,
            "pending_list": Driver.objects.select_related("user").filter(status=Driver.PENDING).order_by("-created_at")[:5],
            "latest": Ride.objects.select_related("rider", "driver__user").order_by("-id")[:8],
            **(extra_context or {}),
        }
        return super().index(request, context)

    # ----- live map
    def live_map(self, request):
        return TemplateResponse(request, "admin/teryaq_live_map.html", {
            **self.each_context(request), "title": "الخريطة المباشرة", "data_url": reverse("admin:live_map_data"),
        })

    def live_map_data(self, request):
        Ride.expire_stale()
        t = now()
        busy = dict(Ride.objects.filter(status__in=Ride.DRIVER_ACTIVE).values_list("driver_id", "status"))
        drivers = [{
            "lat": d.lat, "lng": d.lng, "name": d.user.name, "plate": d.plate_number,
            "car": f"{d.vehicle_make} {d.vehicle_model}", "busy": d.id in busy,
            "ride": Ride.STATUS_LABELS[busy[d.id]] if d.id in busy else None,
        } for d in Driver.objects.select_related("user").filter(
            status=Driver.APPROVED, is_online=True, location_updated_at__gt=t - timedelta(seconds=120))]
        waiting = [{
            "id": r.id, "lat": r.pickup_lat, "lng": r.pickup_lng, "from": r.pickup_label, "to": r.dropoff_label,
            "fare": money(r.fare), "rider": r.rider.name, "waiting": since(r.created_at),
        } for r in Ride.objects.select_related("rider").filter(status=Ride.REQUESTED)]
        buses = [{
            "lat": v.lat, "lng": v.lng, "plate": v.plate_number,
            "line": v.line.name if v.line_id else "بدون خط", "color": v.line.color if v.line_id else "#7c3aed",
        } for v in TransitVehicle.objects.live().select_related("line")]
        return JsonResponse({"drivers": drivers, "requests": waiting, "buses": buses, "updated": t.strftime("%H:%M:%S")})

    # ----- taxi settings
    def taxi_settings(self, request):
        if request.method == "POST":
            form = TaxiSettingsForm(request.POST)
            if form.is_valid():
                d = form.cleaned_data
                Setting.put("taxi.fare", {k: int(d[k]) for k in FARE_KEYS})
                Setting.put("taxi.dispatch_radius_m", int(php_round(float(d["dispatch_radius_km"]) * 1000)))
                Setting.put("taxi.request_ttl_minutes", int(d["request_ttl_minutes"]))
                messages.success(request, "انحفظت الإعدادات. الطلبات الجديدة بتنحسب بالأسعار الجديدة. "
                                          f"مشوار 5 كم/15 د = {fare_for(5000, 900):,} ل.س")
                return HttpResponseRedirect(request.path)
        else:
            fare = Setting.fare()
            form = TaxiSettingsForm(initial={
                **{k: fare[k] for k in FARE_KEYS},
                "dispatch_radius_km": Setting.taxi("dispatch_radius_m") / 1000,
                "request_ttl_minutes": Setting.taxi("request_ttl_minutes"),
            })
        fare = Setting.fare()

        def example(km, minutes):
            step = max(1, int(fare["round_to"]))
            raw = fare["base"] + fare["per_km"] * km + fare["per_minute"] * minutes
            return max(fare["minimum"], math.ceil(raw / step) * step)

        return TemplateResponse(request, "admin/teryaq_taxi_settings.html", {
            **self.each_context(request), "title": "إعدادات التسعير والتكسي", "form": form,
            "preview": f"مشوار قصير (2 كم، 6 د): {example(2, 6):,} ل.س · مشوار متوسط (5 كم، 15 د): {example(5, 15):,} ل.س · "
                       f"مشوار طويل (12 كم، 30 د): {example(12, 30):,} ل.س",
        })


class ObjectButtons:
    """Buttons on a record's page, each a POST to <id>/<name>/ (Filament's record actions).
    object_buttons() returns (name, label, color, confirm text, asks for a reason)."""
    change_form_template = "admin/teryaq_change_form.html"
    buttons = ()

    def object_buttons(self, obj):
        return []

    def change_view(self, request, object_id, form_url="", extra_context=None):
        obj = self.get_object(request, object_id)
        extra = {"object_buttons": self.object_buttons(obj) if obj else [], **(extra_context or {})}
        return super().change_view(request, object_id, form_url, extra)

    def get_urls(self):
        opts = self.model._meta
        custom = [path(f"<path:object_id>/{name}/", self.admin_site.admin_view(self._button_view(name)),
                       name=f"{opts.app_label}_{opts.model_name}_{name}") for name in self.buttons]
        return custom + super().get_urls()

    def _button_view(self, name):
        def view(request, object_id):
            obj = get_object_or_404(self.model, pk=object_id)
            allowed = [b[0] for b in self.object_buttons(obj)]
            if request.method == "POST" and name in allowed:
                getattr(self, "do_" + name)(request, obj)
            opts = self.model._meta
            return HttpResponseRedirect(reverse(f"admin:{opts.app_label}_{opts.model_name}_change", args=[obj.pk]))
        return view


# ------------------------------------------------------------------ users
class UserForm(forms.ModelForm):
    new_password = forms.CharField(label="كلمة المرور", required=False, min_length=8,
                                   widget=forms.PasswordInput(render_value=False))

    class Meta:
        model = User
        fields = ["name", "phone", "is_admin"]
        labels = {"is_admin": "صلاحية الإدارة"}
        help_texts = {"is_admin": "بيقدر يفوت على لوحة الإدارة."}

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self.fields["phone"].widget.attrs["dir"] = "ltr"
        if self.instance.pk:
            self.fields["new_password"].help_text = "اتركها فاضية لتضل متل ما هي."
        else:
            self.fields["new_password"].required = True

    def clean_name(self):
        name = self.cleaned_data["name"].strip()
        if len(name) < 2:
            raise forms.ValidationError("الاسم قصير جدًا.")
        if len(name) > 100:
            raise forms.ValidationError("الاسم طويل جدًا.")
        return name

    def clean_phone(self):
        number = phone.normalize(self.cleaned_data["phone"])
        if not number:
            raise forms.ValidationError("أدخل رقم موبايل سوري صحيح، مثل 0912345678.")
        if User.objects.filter(phone=number).exclude(pk=self.instance.pk).exists():
            raise forms.ValidationError("يوجد حساب مسجّل بهذا الرقم.")
        return number

    def validate_unique(self):
        pass  # checked above, on the normalized number

    def save(self, commit=True):
        user = super().save(commit=False)
        if self.cleaned_data.get("new_password"):
            user.set_password(self.cleaned_data["new_password"])
        if commit:
            user.save()
        return user


class SuspendedFilter(admin.SimpleListFilter):
    title = "الحالة"
    parameter_name = "suspended"

    def lookups(self, request, model_admin):
        return [("1", "الموقوفون"), ("0", "الفعّالون")]

    def queryset(self, request, qs):
        if self.value() == "1":
            return qs.filter(suspended_at__isnull=False)
        if self.value() == "0":
            return qs.filter(suspended_at__isnull=True)
        return qs


class RoleFilter(admin.SimpleListFilter):
    title = "الدور"
    parameter_name = "role"

    def lookups(self, request, model_admin):
        return [("admin", "المدراء"), ("driver", "السائقون")]

    def queryset(self, request, qs):
        if self.value() == "admin":
            return qs.filter(is_admin=True)
        if self.value() == "driver":
            return qs.filter(driver__isnull=False)
        return qs


class RiderRidesInline(admin.TabularInline):
    model = Ride
    fk_name = "rider"
    verbose_name_plural = "رحلاته كراكب (آخر 20)"
    fields = ["link", "status_label", "route", "fare", "rating", "created_at"]
    readonly_fields = fields
    extra = 0
    max_num = 0
    can_delete = False

    def get_formset(self, request, obj=None, **kwargs):
        formset = super().get_formset(request, obj, **kwargs)
        fk = self.fk_name

        class Last20(formset):
            def get_queryset(self):
                qs = super().get_queryset()
                if self.instance is not None and self.instance.pk:
                    ids = list(Ride.objects.filter(**{fk + "_id": self.instance.pk}).order_by("-id")
                               .values_list("id", flat=True)[:20])
                    qs = qs.filter(id__in=ids).order_by("-id")
                return qs
        return Last20

    def has_add_permission(self, request, obj=None):
        return False

    def has_change_permission(self, request, obj=None):
        return False

    @admin.display(description="#")
    def link(self, ride):
        return format_html('<a href="{}">#{}</a>', reverse("admin:maps_ride_change", args=[ride.id]), ride.id)

    @admin.display(description="الحالة")
    def status_label(self, ride):
        return Ride.STATUS_LABELS.get(ride.status, ride.status)

    @admin.display(description="من ← إلى")
    def route(self, ride):
        return f"{ride.pickup_label} ← {ride.dropoff_label}"


@register(User)
class UserAdmin(ObjectButtons, admin.ModelAdmin):
    form = UserForm
    buttons = ("suspend", "unsuspend")
    list_display = ["name", "phone_display", "roles", "status", "rides_count", "created"]
    list_filter = [SuspendedFilter, RoleFilter]
    search_fields = ["name"]
    ordering = ["-created_at"]
    inlines = [RiderRidesInline]
    actions = ["suspend_selected", "unsuspend_selected"]
    readonly_fields = ["driver_link", "suspended_at", "suspension_reason", "created_at"]

    def get_fieldsets(self, request, obj=None):
        main = (None, {"fields": ["name", "phone", "new_password", "is_admin"]})
        if obj is None:
            return [main]
        return [main, ("الحالة", {"fields": ["driver_link", "suspended_at", "suspension_reason", "created_at"]})]

    def get_queryset(self, request):
        return super().get_queryset(request).annotate(n_rides=Count("rides", distinct=True),
                                                      has_driver=Count("driver", distinct=True))

    def get_form(self, request, obj=None, **kwargs):
        form = super().get_form(request, obj, **kwargs)
        if obj is not None and obj.pk == request.user.pk:
            form.base_fields["is_admin"].disabled = True  # an admin can't lock themselves out
            form.base_fields["is_admin"].help_text = "ما فيك تشيل الصلاحية عن حسابك."
        return form

    def get_inlines(self, request, obj):
        return self.inlines if obj else []

    def get_search_results(self, request, queryset, term):
        qs, distinct = super().get_search_results(request, queryset, term)
        digits = phone.search_digits(term)
        if digits:
            qs = qs | queryset.filter(phone__contains=digits)
        return qs, distinct

    def has_delete_permission(self, request, obj=None):
        return False

    def object_buttons(self, obj):
        if obj.is_suspended():
            return [("unsuspend", "إعادة التفعيل", "success", "رجّع الحساب فعّال؟", False)]
        return [("suspend", "إيقاف الحساب", "danger",
                 "بيطلع من التطبيق على كل الأجهزة وما بيقدر يرجع يفوت لحتى ترجعو.", True)]

    def do_suspend(self, request, user):
        if user.pk == request.user.pk:
            messages.error(request, "ما فيك توقف حسابك.")
            return
        user.suspend((request.POST.get("reason") or "").strip()[:255] or None)
        messages.success(request, "انوقف الحساب")

    def do_unsuspend(self, request, user):
        user.unsuspend()
        messages.success(request, "رجع الحساب فعّال")

    @admin.action(description="إيقاف الحسابات المحددة")
    def suspend_selected(self, request, qs):
        for user in qs.exclude(pk=request.user.pk).filter(suspended_at__isnull=True):
            user.suspend()
        messages.success(request, "انوقفت الحسابات")

    @admin.action(description="إعادة تفعيل المحددين")
    def unsuspend_selected(self, request, qs):
        for user in qs.filter(suspended_at__isnull=False):
            user.unsuspend()
        messages.success(request, "رجعت الحسابات فعّالة")

    @admin.display(description="الموبايل")
    def phone_display(self, user):
        return phone.display(user.phone)

    @admin.display(description="الدور")
    def roles(self, user):
        tags = []
        if user.is_admin:
            tags.append(badge("مدير", "danger"))
        if getattr(user, "has_driver", 0):
            tags.append(badge("سائق", "warning"))
        return format_html_join(" ", "{}", ((t,) for t in tags)) if tags else badge("راكب", "gray")

    @admin.display(description="الحالة")
    def status(self, user):
        if user.is_suspended():
            return format_html('<span title="{}">{}</span>', user.suspension_reason or "", badge("موقوف", "danger"))
        return badge("فعّال", "success")

    @admin.display(description="رحلاته كراكب", ordering="n_rides")
    def rides_count(self, user):
        return user.n_rides

    @admin.display(description="التسجيل", ordering="created_at")
    def created(self, user):
        return since(user.created_at)

    @admin.display(description="سائق")
    def driver_link(self, user):
        d = Driver.objects.filter(user_id=user.id).first()
        if d is None:
            return "لا"
        return format_html('<a href="{}">{}</a>', reverse("admin:maps_driver_change", args=[d.id]),
                           Driver.STATUS_LABELS.get(d.status, d.status))


# ---------------------------------------------------------------- drivers
class DriverRidesInline(RiderRidesInline):
    fk_name = "driver"
    verbose_name_plural = "رحلاته كسائق (آخر 20)"


class DriverForm(forms.ModelForm):
    class Meta:
        model = Driver
        fields = ["vehicle_make", "vehicle_model", "vehicle_color", "plate_number", "company"]
        labels = {"company": "شركة التكسي"}
        help_texts = {"company": "فاضي = سائق مستقل."}


@register(Driver)
class DriverAdmin(ObjectButtons, admin.ModelAdmin):
    form = DriverForm
    buttons = ("approve", "suspend")
    list_display = ["driver_name", "car", "company_label", "status_badge", "online", "rating", "completed", "earnings", "created"]
    list_filter = ["status", "is_online"]
    search_fields = ["user__name", "plate_number", "vehicle_make"]
    ordering = ["-created_at"]
    actions = ["approve_selected"]
    inlines = [DriverRidesInline]
    fieldsets = [
        ("السيارة", {"fields": ["vehicle_make", "vehicle_model", "vehicle_color", "plate_number", "company"]}),
        ("السائق", {"fields": ["user_info", "status", "approved_at", "created_at", "is_online", "location_updated_at"]}),
    ]
    readonly_fields = ["user_info", "status", "approved_at", "created_at", "is_online", "location_updated_at"]

    def get_queryset(self, request):
        return super().get_queryset(request).select_related("user").annotate(
            n_done=Count("rides", filter=Q(rides__status=Ride.COMPLETED)),
            money=Sum("rides__fare", filter=Q(rides__status=Ride.COMPLETED)),
            stars=Avg("rides__rating"))

    def has_add_permission(self, request):
        return False  # drivers apply from the app

    def has_delete_permission(self, request, obj=None):
        return False

    def object_buttons(self, obj):
        out = []
        if obj.status != Driver.APPROVED:
            out.append(("approve", "اعتماد", "success", "اعتماد السائق؟ بيصير يقدر يستقبل طلبات.", False))
        if obj.status != Driver.SUSPENDED:
            out.append(("suspend", "إيقاف", "danger", "إيقاف السائق؟ الرحلة اللي معه (إذا ما بلشت) بترجع للانتظار.", False))
        return out

    def do_approve(self, request, driver):
        driver.approve()
        messages.success(request, f"تم اعتماد {driver.user.name}")

    def do_suspend(self, request, driver):
        driver.suspend()
        messages.success(request, "انوقف السائق")

    @admin.action(description="اعتماد المحددين")
    def approve_selected(self, request, qs):
        for d in qs:
            d.approve()
        messages.success(request, "تم الاعتماد")

    @admin.display(description="السائق", ordering="user__name")
    def driver_name(self, d):
        return format_html("{}<br><small>{}</small>", d.user.name, phone.display(d.user.phone))

    @admin.display(description="السيارة")
    def car(self, d):
        return format_html("{} {} · {}<br><small>{}</small>", d.vehicle_make, d.vehicle_model, d.vehicle_color, d.plate_number)

    @admin.display(description="الشركة")
    def company_label(self, d):
        return d.company or "مستقل"

    @admin.display(description="الحالة", ordering="status")
    def status_badge(self, d):
        color = {Driver.PENDING: "warning", Driver.APPROVED: "success", Driver.SUSPENDED: "danger"}.get(d.status, "gray")
        return badge(Driver.STATUS_LABELS.get(d.status, d.status), color)

    @admin.display(description="متصل", boolean=True)
    def online(self, d):
        return d.is_live()

    @admin.display(description="التقييم", ordering="stars")
    def rating(self, d):
        return f"★ {php_round(d.stars, 1):.1f}" if d.stars else "—"

    @admin.display(description="رحلات", ordering="n_done")
    def completed(self, d):
        return d.n_done

    @admin.display(description="الدخل", ordering="money")
    def earnings(self, d):
        return money(d.money)

    @admin.display(description="تاريخ الطلب", ordering="created_at")
    def created(self, d):
        return since(d.created_at)

    @admin.display(description="الحساب")
    def user_info(self, d):
        return format_html('<a href="{}">{}</a> · {}', reverse("admin:maps_user_change", args=[d.user_id]), d.user.name,
                           phone.display(d.user.phone))


# ------------------------------------------------------------------- rides
class ActiveFilter(admin.SimpleListFilter):
    title = "تصفية"
    parameter_name = "show"

    def lookups(self, request, model_admin):
        return [("active", "الجارية الآن فقط"), ("low", "تقييم ضعيف (نجمتين أو أقل)")]

    def queryset(self, request, qs):
        if self.value() == "active":
            return qs.filter(status__in=Ride.ACTIVE)
        if self.value() == "low":
            return qs.filter(rating__lte=2)
        return qs


class RideMessagesInline(admin.TabularInline):
    """The rider–driver chat, read-only: for complaints and safety checks."""
    model = RideMessage
    fields = ["sender", "body", "created_at", "read_at"]
    readonly_fields = fields
    extra = 0
    max_num = 0
    can_delete = False


@register(Ride)
class RideAdmin(ObjectButtons, admin.ModelAdmin):
    inlines = [RideMessagesInline]
    buttons = ("cancel",)
    list_display = ["id", "rider_name", "driver_name", "route", "fare_label", "distance", "stars", "status_badge", "created"]
    list_filter = ["status", ActiveFilter]
    date_hierarchy = "created_at"
    search_fields = ["pickup_label", "dropoff_label", "rider__name"]
    ordering = ["-created_at"]
    actions = ["cancel_selected"]
    list_select_related = ["rider", "driver__user"]
    fieldsets = [
        ("الرحلة", {"fields": ["status_badge", "fare_label", "distance_time", "pickup_label", "dropoff_label",
                               "cancelled_label", "payment"]}),
        ("الراكب والسائق", {"fields": ["rider_info", "driver_info"]}),
        ("الأوقات", {"fields": ["created_at", "accepted_at", "arrived_at", "started_at", "completed_at", "cancelled_at"]}),
        ("التقييم", {"fields": ["stars", "rating_comment"]}),
    ]
    readonly_fields = ["status_badge", "fare_label", "distance_time", "pickup_label", "dropoff_label", "cancelled_label",
                       "payment", "rider_info", "driver_info", "created_at", "accepted_at", "arrived_at", "started_at",
                       "completed_at", "cancelled_at", "stars", "rating_comment"]

    def has_add_permission(self, request):
        return False

    def has_delete_permission(self, request, obj=None):
        return False

    def has_change_permission(self, request, obj=None):
        return False  # read-only; staff can only cancel

    def object_buttons(self, obj):
        if obj.status in Ride.ACTIVE:
            return [("cancel", "إلغاء الرحلة", "danger", "إلغاء الرحلة من الإدارة؟ الراكب والسائق بيشوفوها ملغاة.", False)]
        return []

    def do_cancel(self, request, ride):
        ride.cancel_by_admin()
        messages.success(request, "انلغت الرحلة")

    @admin.action(description="إلغاء الرحلات المحددة (الجارية)")
    def cancel_selected(self, request, qs):
        for ride in qs.filter(status__in=Ride.ACTIVE):
            ride.cancel_by_admin()
        messages.success(request, "انلغت الرحلات")

    @admin.display(description="الراكب", ordering="rider__name")
    def rider_name(self, r):
        return r.rider.name

    @admin.display(description="السائق")
    def driver_name(self, r):
        return r.driver.user.name if r.driver_id else "—"

    @admin.display(description="من ← إلى")
    def route(self, r):
        return f"{r.pickup_label} ← {r.dropoff_label}"

    @admin.display(description="الأجرة", ordering="fare")
    def fare_label(self, r):
        return money(r.fare)

    @admin.display(description="المسافة", ordering="distance_m")
    def distance(self, r):
        return f"{r.distance_m / 1000:.1f} كم"

    @admin.display(description="المسافة والوقت")
    def distance_time(self, r):
        return f"{r.distance_m / 1000:.1f} كم · {round(r.duration_s / 60)} د"

    @admin.display(description="التقييم", ordering="rating")
    def stars(self, r):
        return "★" * r.rating if r.rating else "—"

    @admin.display(description="الحالة", ordering="status")
    def status_badge(self, r):
        color = {Ride.REQUESTED: "warning", Ride.ACCEPTED: "info", Ride.ARRIVED: "info", Ride.IN_PROGRESS: "primary",
                 Ride.COMPLETED: "success", Ride.CANCELLED: "gray"}.get(r.status, "gray")
        return badge(Ride.STATUS_LABELS.get(r.status, r.status), color)

    @admin.display(description="الوقت", ordering="created_at")
    def created(self, r):
        return r.created_at.strftime("%Y-%m-%d %H:%M") if r.created_at else "—"

    @admin.display(description="ألغاها")
    def cancelled_label(self, r):
        return Ride.CANCELLED_BY_LABELS.get(r.cancelled_by, r.cancelled_by) if r.cancelled_by else "—"

    @admin.display(description="الدفع")
    def payment(self, r):
        return r._payment_json()["label"]

    @admin.display(description="الراكب")
    def rider_info(self, r):
        return format_html('<a href="{}">{}</a> · {}', reverse("admin:maps_user_change", args=[r.rider_id]), r.rider.name,
                           phone.display(r.rider.phone))

    @admin.display(description="السائق")
    def driver_info(self, r):
        if not r.driver_id:
            return "ما في سائق"
        d = r.driver
        return format_html('<a href="{}">{}</a> · {} · {}', reverse("admin:maps_driver_change", args=[d.id]), d.user.name,
                           phone.display(d.user.phone), d.plate_number)


# ------------------------------------------------------------ transit lines
class LineStopInline(admin.TabularInline):
    model = TransitLineStop
    fields = ["position", "stop", "minutes_from_start"]
    autocomplete_fields = ["stop"]
    ordering = ["position"]
    extra = 1


DAY_CHOICES = [(str(k), v) for k, v in TransitDeparture.DAY_LABELS.items()]


class DepartureForm(forms.ModelForm):
    days = forms.MultipleChoiceField(label="الأيام", choices=DAY_CHOICES, required=False,
                                     widget=forms.CheckboxSelectMultiple, help_text="فاضي = كل يوم.")

    class Meta:
        model = TransitDeparture
        fields = ["departs_at", "price", "seats", "days"]

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        if self.instance.pk and self.instance.days:
            self.initial["days"] = [str(d) for d in self.instance.days]

    def clean_days(self):
        return [int(d) for d in self.cleaned_data.get("days") or []] or None


class DepartureInline(admin.TabularInline):
    model = TransitDeparture
    form = DepartureForm
    verbose_name_plural = "مواعيد الانطلاق (للخطوط بين المحافظات)"
    ordering = ["departs_at"]
    extra = 0


class LineForm(forms.ModelForm):
    class Meta:
        model = TransitLine
        fields = ["name", "code", "type", "operator", "fare", "color", "is_active"]
        widgets = {"color": forms.TextInput(attrs={"type": "color"})}
        labels = {"color": "لون الخط على الخريطة", "operator": "الشركة / المشغّل"}


class ApproximateFilter(admin.SimpleListFilter):
    title = "المصدر"
    parameter_name = "approximate"

    def lookups(self, request, model_admin):
        return [("1", "بحاجة تحقق (تقريبي)")]

    def queryset(self, request, qs):
        return qs.filter(source="تقريبي") if self.value() == "1" else qs


@register(TransitLine)
class TransitLineAdmin(admin.ModelAdmin):
    form = LineForm
    inlines = [LineStopInline, DepartureInline]
    list_display = ["swatch", "name", "code", "type_label", "source_label", "n_stops", "live", "fare_label", "is_active"]
    list_editable = ["is_active"]
    list_display_links = ["name"]
    list_filter = ["type", ApproximateFilter]
    search_fields = ["name", "code", "operator"]
    ordering = ["type", "name"]

    def get_queryset(self, request):
        return super().get_queryset(request).defer("shape").annotate(stops_n=Count("line_stops", distinct=True))

    @admin.display(description="")
    def swatch(self, line):
        return format_html('<span class="tq-swatch" style="background:{}"></span>', line.color)

    @admin.display(description="النوع", ordering="type")
    def type_label(self, line):
        return TransitLine.TYPE_LABELS.get(line.type, line.type)

    @admin.display(description="المصدر")
    def source_label(self, line):
        if line.source == "تقريبي":
            return badge("تقريبي", "warning")
        return line.source or "يدوي"

    @admin.display(description="مواقف", ordering="stops_n")
    def n_stops(self, line):
        return line.stops_n

    @admin.display(description="مركبات متصلة")
    def live(self, line):
        return TransitVehicle.objects.live().filter(line_id=line.id).count()

    @admin.display(description="الأجرة", ordering="fare")
    def fare_label(self, line):
        return money(line.fare)


class StopForm(forms.ModelForm):
    lat = forms.FloatField(label="خط العرض", min_value=32.2, max_value=37.4)
    lng = forms.FloatField(label="خط الطول", min_value=35.6, max_value=42.5)

    class Meta:
        model = TransitStop
        fields = ["name", "city", "lat", "lng"]


@register(TransitStop)
class TransitStopAdmin(admin.ModelAdmin):
    form = StopForm
    list_display = ["name", "city", "n_lines", "location"]
    list_filter = ["city"]
    search_fields = ["name", "city"]
    ordering = ["city", "name"]

    def get_changeform_initial_data(self, request):
        return {"city": "دمشق", **super().get_changeform_initial_data(request)}

    def get_queryset(self, request):
        return super().get_queryset(request).annotate(lines_n=Count("line_stops__line", distinct=True))

    @admin.display(description="خطوط", ordering="lines_n")
    def n_lines(self, stop):
        return stop.lines_n

    @admin.display(description="الموقع")
    def location(self, stop):
        return format_html('<a href="https://www.openstreetmap.org/?mlat={0}&mlon={1}#map=17/{0}/{1}" target="_blank" '
                           'dir="ltr">{0}, {1}</a>', stop.lat, stop.lng)


class VehicleForm(forms.ModelForm):
    class Meta:
        model = TransitVehicle
        fields = ["plate_number", "type", "line", "capacity", "is_active"]
        labels = {"capacity": "عدد الركاب"}


@register(TransitVehicle)
class TransitVehicleAdmin(ObjectButtons, admin.ModelAdmin):
    form = VehicleForm
    buttons = ("tracker",)
    list_display = ["plate_number", "line_name", "type_label", "live", "last_seen", "has_code"]
    list_filter = ["line", "type"]
    search_fields = ["plate_number", "line__name"]
    list_select_related = ["line"]
    ordering = ["plate_number"]

    def object_buttons(self, obj):
        return [("tracker", "رمز التتبع", "primary",
                 "إنشاء رمز تتبع جديد؟ الموبايل اللي عم يتتبع هالمركبة هلق بيوقف لحتى يدخل الرمز الجديد.", False)]

    def do_tracker(self, request, vehicle):
        code = vehicle.issue_tracker_code()
        messages.warning(request, f"رمز التتبع لـ {vehicle.plate_number}: {code} (انسخه هلق، ما رح يبين مرة تانية)")

    @admin.display(description="الخط", ordering="line__name")
    def line_name(self, v):
        return v.line.name if v.line_id else "بدون خط"

    @admin.display(description="النوع", ordering="type")
    def type_label(self, v):
        return TransitLine.TYPE_LABELS.get(v.type, v.type)

    @admin.display(description="متصلة", boolean=True)
    def live(self, v):
        return v.is_live()

    @admin.display(description="آخر موقع", ordering="location_updated_at")
    def last_seen(self, v):
        return since(v.location_updated_at) if v.location_updated_at else "ما بعتت لسا"

    @admin.display(description="عندها رمز", boolean=True)
    def has_code(self, v):
        return bool(v.tracker_token_hash)
