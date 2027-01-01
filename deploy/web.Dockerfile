# Serves the prebuilt Flutter H5 bundle (frontend/build/web) behind Nginx.
# Build the bundle with the same-origin API path before building this image:
#   cd frontend && flutter build web --release --no-web-resources-cdn --dart-define=API_BASE_URL=/api/v1
FROM nginx:1.27-alpine

RUN rm -f /etc/nginx/conf.d/default.conf

COPY deploy/nginx.conf /etc/nginx/conf.d/default.conf
COPY frontend/build/web /usr/share/nginx/html

EXPOSE 80

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD wget -q -O /dev/null http://127.0.0.1/health || exit 1
