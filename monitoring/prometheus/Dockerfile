# Config is baked into the image: ECS Fargate has no bind mounts from the repo.
FROM prom/prometheus:v3.13.7
COPY prometheus.yml /etc/prometheus/prometheus.yml
CMD ["--config.file=/etc/prometheus/prometheus.yml", \
     "--storage.tsdb.path=/prometheus", \
     "--storage.tsdb.retention.time=7d", \
     "--web.listen-address=:9090"]
