# Datasource and dashboards are provisioned from files baked into the image (dashboards as code).
FROM grafana/grafana:12.4.17
COPY provisioning /etc/grafana/provisioning
COPY dashboards /var/lib/grafana/dashboards
ENV GF_METRICS_ENABLED=false \
    GF_PLUGINS_PREINSTALL_DISABLED=true \
    GF_AUTH_ANONYMOUS_ENABLED=false \
    GF_USERS_ALLOW_SIGN_UP=false \
    GF_ANALYTICS_REPORTING_ENABLED=false \
    GF_ANALYTICS_CHECK_FOR_UPDATES=false \
    GF_DASHBOARDS_DEFAULT_HOME_DASHBOARD_PATH=/var/lib/grafana/dashboards/netpulse-overview.json
