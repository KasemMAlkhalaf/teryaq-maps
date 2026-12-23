# Teryaq Maps API (Django). Build context: this folder.
# Web: gunicorn on :80 inside the Docker network (the outer Caddy does HTTPS).
# Worker: the same image with `python manage.py transit_simulate` (the demo buses).
FROM python:3.14-slim

ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 PIP_NO_CACHE_DIR=1 \
    APP_ENV=demo APP_DEBUG=false

WORKDIR /app
COPY requirements.txt .
RUN pip install -r requirements.txt

COPY . .
RUN rm -rf .venv && chmod +x docker-entrypoint.sh

# www-data (uid 33), like the Laravel image. Nothing is written to disk: the cache,
# sessions (signed cookies) and data all live in Postgres.
USER www-data
EXPOSE 80
ENTRYPOINT ["/app/docker-entrypoint.sh"]
CMD ["gunicorn", "config.wsgi", "--bind", "0.0.0.0:80", "--workers", "3", "--threads", "2", \
     "--timeout", "30", "--max-requests", "2000", "--max-requests-jitter", "200", \
     "--access-logfile", "-", "--forwarded-allow-ips", "*"]
