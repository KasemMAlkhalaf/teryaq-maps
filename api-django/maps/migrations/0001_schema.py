"""The whole schema as the Laravel migrations left it, then the (unmanaged) models' state.

On the live database, which already has it: `manage.py migrate maps 0001 --fake` (see boot).
"""
from pathlib import Path

import django.db.models.deletion
import maps.models
from django.db import migrations, models

SQL = (Path(__file__).resolve().parent.parent / "sql" / "schema.sql").read_text(encoding="utf-8")


class Migration(migrations.Migration):
    initial = True
    dependencies = []
    operations = [
        migrations.RunSQL(SQL, reverse_sql=migrations.RunSQL.noop),
        migrations.CreateModel(
            name='User',
            fields=[
                ('created_at', models.DateTimeField(blank=True, null=True)),
                ('updated_at', models.DateTimeField(blank=True, null=True)),
                ('id', models.BigAutoField(primary_key=True, serialize=False)),
                ('name', models.CharField(max_length=255, verbose_name='الاسم')),
                ('phone', models.CharField(max_length=20, unique=True, verbose_name='رقم الموبايل')),
                ('phone_verified_at', models.DateTimeField(blank=True, null=True)),
                ('password', models.CharField(max_length=255, verbose_name='كلمة المرور')),
                ('remember_token', models.CharField(blank=True, max_length=100, null=True)),
                ('is_admin', models.BooleanField(default=False, verbose_name='مدير بلوحة التحكم')),
                ('suspended_at', models.DateTimeField(blank=True, null=True, verbose_name='موقوف منذ')),
                ('suspension_reason', models.CharField(blank=True, max_length=255, null=True, verbose_name='سبب الإيقاف')),
            ],
            options={
                'verbose_name': 'مستخدم',
                'verbose_name_plural': 'المستخدمون',
                'db_table': 'users',
                'managed': False,
            },
        ),
        migrations.CreateModel(
            name='Driver',
            fields=[
                ('created_at', models.DateTimeField(blank=True, null=True)),
                ('updated_at', models.DateTimeField(blank=True, null=True)),
                ('id', models.BigAutoField(primary_key=True, serialize=False)),
                ('company', models.CharField(blank=True, max_length=100, null=True, verbose_name='الشركة')),
                ('vehicle_make', models.CharField(max_length=50, verbose_name='نوع السيارة')),
                ('vehicle_model', models.CharField(max_length=50, verbose_name='الموديل')),
                ('vehicle_color', models.CharField(max_length=30, verbose_name='اللون')),
                ('plate_number', models.CharField(max_length=30, unique=True, verbose_name='رقم اللوحة')),
                ('status', models.CharField(choices=[('pending', 'بانتظار الموافقة'), ('approved', 'معتمد'), ('suspended', 'موقوف')], default='pending', max_length=20, verbose_name='الحالة')),
                ('approved_at', models.DateTimeField(blank=True, null=True, verbose_name='تاريخ الموافقة')),
                ('is_online', models.BooleanField(default=False, verbose_name='متصل')),
                ('lat', maps.models.LatLng(blank=True, null=True)),
                ('lng', maps.models.LatLng(blank=True, null=True)),
                ('location_updated_at', models.DateTimeField(blank=True, null=True, verbose_name='آخر موقع')),
            ],
            options={
                'verbose_name': 'سائق',
                'verbose_name_plural': 'السائقون',
                'db_table': 'drivers',
                'managed': False,
            },
        ),
        migrations.CreateModel(
            name='LaravelCache',
            fields=[
                ('key', models.CharField(max_length=255, primary_key=True, serialize=False)),
                ('value', models.TextField()),
                ('expiration', models.BigIntegerField()),
            ],
            options={
                'db_table': 'cache',
                'managed': False,
            },
        ),
        migrations.CreateModel(
            name='PersonalAccessToken',
            fields=[
                ('created_at', models.DateTimeField(blank=True, null=True)),
                ('updated_at', models.DateTimeField(blank=True, null=True)),
                ('id', models.BigAutoField(primary_key=True, serialize=False)),
                ('tokenable_type', models.CharField(max_length=255)),
                ('tokenable_id', models.BigIntegerField()),
                ('name', models.TextField()),
                ('token', models.CharField(max_length=64, unique=True)),
                ('abilities', models.TextField(null=True)),
                ('last_used_at', models.DateTimeField(null=True)),
                ('expires_at', models.DateTimeField(null=True)),
            ],
            options={
                'db_table': 'personal_access_tokens',
                'managed': False,
            },
        ),
        migrations.CreateModel(
            name='Ride',
            fields=[
                ('created_at', models.DateTimeField(blank=True, null=True)),
                ('updated_at', models.DateTimeField(blank=True, null=True)),
                ('id', models.BigAutoField(primary_key=True, serialize=False)),
                ('status', models.CharField(choices=[('requested', 'بانتظار سائق'), ('accepted', 'السائق بالطريق'), ('arrived', 'السائق وصل'), ('in_progress', 'بالرحلة'), ('completed', 'مكتملة'), ('cancelled', 'ملغاة')], default='requested', max_length=20, verbose_name='الحالة')),
                ('pickup_lat', maps.models.LatLng()),
                ('pickup_lng', maps.models.LatLng()),
                ('pickup_label', models.CharField(max_length=200, verbose_name='من')),
                ('dropoff_lat', maps.models.LatLng()),
                ('dropoff_lng', maps.models.LatLng()),
                ('dropoff_label', models.CharField(max_length=200, verbose_name='إلى')),
                ('distance_m', models.IntegerField(verbose_name='المسافة (م)')),
                ('duration_s', models.IntegerField(verbose_name='المدة (ث)')),
                ('fare', models.IntegerField(verbose_name='الأجرة')),
                ('accepted_at', models.DateTimeField(blank=True, null=True, verbose_name='قبول')),
                ('arrived_at', models.DateTimeField(blank=True, null=True, verbose_name='وصول السائق')),
                ('started_at', models.DateTimeField(blank=True, null=True, verbose_name='بداية الرحلة')),
                ('completed_at', models.DateTimeField(blank=True, null=True, verbose_name='نهاية الرحلة')),
                ('cancelled_at', models.DateTimeField(blank=True, null=True, verbose_name='الإلغاء')),
                ('cancelled_by', models.CharField(blank=True, choices=[('rider', 'الراكب'), ('timeout', 'ما قبلها حدا'), ('admin', 'الإدارة')], max_length=20, null=True, verbose_name='ألغاها')),
                ('rating', models.SmallIntegerField(blank=True, null=True, verbose_name='التقييم')),
                ('rating_comment', models.CharField(blank=True, max_length=500, null=True, verbose_name='تعليق التقييم')),
                ('payment_method', models.CharField(default='cash', max_length=20, verbose_name='طريقة الدفع')),
                ('payment_status', models.CharField(blank=True, max_length=20, null=True, verbose_name='حالة الدفع')),
                ('payment_reference', models.CharField(blank=True, max_length=40, null=True, verbose_name='مرجع الدفع')),
            ],
            options={
                'verbose_name': 'رحلة',
                'verbose_name_plural': 'الرحلات',
                'db_table': 'rides',
                'managed': False,
            },
        ),
        migrations.CreateModel(
            name='Setting',
            fields=[
                ('created_at', models.DateTimeField(blank=True, null=True)),
                ('updated_at', models.DateTimeField(blank=True, null=True)),
                ('key', models.CharField(max_length=255, primary_key=True, serialize=False)),
                ('value', maps.models.Json()),
            ],
            options={
                'db_table': 'settings',
                'managed': False,
            },
        ),
        migrations.CreateModel(
            name='TransitDeparture',
            fields=[
                ('created_at', models.DateTimeField(blank=True, null=True)),
                ('updated_at', models.DateTimeField(blank=True, null=True)),
                ('id', models.BigAutoField(primary_key=True, serialize=False)),
                ('departs_at', models.TimeField(verbose_name='وقت الانطلاق')),
                ('days', maps.models.Json(blank=True, null=True, verbose_name='الأيام')),
                ('price', models.IntegerField(blank=True, null=True, verbose_name='السعر')),
                ('seats', models.SmallIntegerField(blank=True, null=True, verbose_name='المقاعد')),
            ],
            options={
                'verbose_name': 'رحلة مجدولة',
                'verbose_name_plural': 'مواعيد الانطلاق',
                'db_table': 'transit_departures',
                'managed': False,
            },
        ),
        migrations.CreateModel(
            name='TransitLine',
            fields=[
                ('created_at', models.DateTimeField(blank=True, null=True)),
                ('updated_at', models.DateTimeField(blank=True, null=True)),
                ('id', models.BigAutoField(primary_key=True, serialize=False)),
                ('name', models.CharField(max_length=150, verbose_name='اسم الخط')),
                ('code', models.CharField(blank=True, max_length=20, null=True, verbose_name='الرقم')),
                ('type', models.CharField(choices=[('microbus', 'سرفيس'), ('city_bus', 'باص داخلي'), ('intercity', 'بين المحافظات')], max_length=20, verbose_name='النوع')),
                ('operator', models.CharField(blank=True, max_length=100, null=True, verbose_name='المشغّل')),
                ('color', models.CharField(default='#0B7A6E', max_length=9, verbose_name='اللون')),
                ('fare', models.IntegerField(verbose_name='الأجرة')),
                ('is_active', models.BooleanField(default=True, verbose_name='فعّال')),
                ('shape', maps.models.Json(blank=True, null=True, verbose_name='مسار الشوارع')),
                ('source', models.CharField(blank=True, max_length=100, null=True, verbose_name='المصدر')),
            ],
            options={
                'verbose_name': 'خط نقل',
                'verbose_name_plural': 'خطوط النقل',
                'db_table': 'transit_lines',
                'managed': False,
            },
        ),
        migrations.CreateModel(
            name='TransitLineStop',
            fields=[
                ('created_at', models.DateTimeField(blank=True, null=True)),
                ('updated_at', models.DateTimeField(blank=True, null=True)),
                ('id', models.BigAutoField(primary_key=True, serialize=False)),
                ('position', models.SmallIntegerField(verbose_name='الترتيب')),
                ('minutes_from_start', models.SmallIntegerField(verbose_name='الدقائق من أول الخط')),
            ],
            options={
                'verbose_name': 'موقف على الخط',
                'verbose_name_plural': 'المواقف بالترتيب',
                'db_table': 'transit_line_stops',
                'managed': False,
            },
        ),
        migrations.CreateModel(
            name='TransitStop',
            fields=[
                ('created_at', models.DateTimeField(blank=True, null=True)),
                ('updated_at', models.DateTimeField(blank=True, null=True)),
                ('id', models.BigAutoField(primary_key=True, serialize=False)),
                ('name', models.CharField(max_length=120, verbose_name='الاسم')),
                ('city', models.CharField(max_length=60, verbose_name='المدينة')),
                ('lat', maps.models.LatLng(verbose_name='خط العرض')),
                ('lng', maps.models.LatLng(verbose_name='خط الطول')),
            ],
            options={
                'verbose_name': 'موقف',
                'verbose_name_plural': 'المواقف',
                'db_table': 'transit_stops',
                'managed': False,
            },
        ),
        migrations.CreateModel(
            name='TransitVehicle',
            fields=[
                ('created_at', models.DateTimeField(blank=True, null=True)),
                ('updated_at', models.DateTimeField(blank=True, null=True)),
                ('id', models.BigAutoField(primary_key=True, serialize=False)),
                ('plate_number', models.CharField(max_length=30, unique=True, verbose_name='رقم اللوحة')),
                ('type', models.CharField(choices=[('microbus', 'سرفيس'), ('city_bus', 'باص داخلي'), ('intercity', 'بين المحافظات')], max_length=20, verbose_name='النوع')),
                ('capacity', models.SmallIntegerField(default=14, verbose_name='السعة')),
                ('tracker_token_hash', models.CharField(blank=True, max_length=64, null=True, unique=True)),
                ('lat', maps.models.LatLng(blank=True, null=True)),
                ('lng', maps.models.LatLng(blank=True, null=True)),
                ('speed_kmh', models.FloatField(blank=True, null=True, verbose_name='السرعة')),
                ('location_updated_at', models.DateTimeField(blank=True, null=True, verbose_name='آخر موقع')),
                ('is_active', models.BooleanField(default=True, verbose_name='فعّالة')),
            ],
            options={
                'verbose_name': 'مركبة',
                'verbose_name_plural': 'المركبات',
                'db_table': 'transit_vehicles',
                'managed': False,
            },
        ),
    ]
