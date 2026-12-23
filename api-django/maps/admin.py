"""Loaded by admin autodiscovery: registers the staff panel (maps.staff) on admin.site."""
from django.contrib import admin
from django.contrib.auth.models import Group

from .staff import MODEL_ADMINS

for model, model_admin in MODEL_ADMINS:
    if not admin.site.is_registered(model):
        admin.site.register(model, model_admin)

if admin.site.is_registered(Group):
    admin.site.unregister(Group)
