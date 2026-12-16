# Single entry point of the task: routes one port to FastAPI and Grafana.
FROM public.ecr.aws/nginx/nginx-unprivileged:1.30-alpine
COPY default.conf /etc/nginx/conf.d/default.conf
EXPOSE 8080
HEALTHCHECK --interval=15s --timeout=3s --start-period=10s --retries=3 \
  CMD ["wget", "-q", "-O", "/dev/null", "http://127.0.0.1:8080/ingest/healthz"]
