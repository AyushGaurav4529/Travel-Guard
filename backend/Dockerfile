FROM python:3.13-slim
WORKDIR /srv
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY app ./app
RUN useradd --system tg && mkdir -p /data /backups && chown tg /data /backups
USER tg
ENV TG_DB_PATH=/data/travelguard.db
EXPOSE 8000
# One worker: the rate limiter keeps its counters in memory.
CMD ["uvicorn", "--factory", "app.main:create_app", "--host", "0.0.0.0", "--port", "8000", "--proxy-headers"]
