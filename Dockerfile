FROM nginx:1.30.9-alpine3.24

# Pull the latest Alpine 3.24 security fixes for base-image packages (busybox, OpenSSL,
# libxml2). The base tag is pinned; this line keeps the OS packages patched without
# floating the nginx version.
RUN apk upgrade --no-cache

COPY --chown=nginx:nginx app/index.html /usr/share/nginx/html/index.html
COPY nginx.conf /etc/nginx/nginx.conf

USER nginx
EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
  CMD wget -q -O /dev/null http://127.0.0.1:8080/ || exit 1

CMD ["nginx", "-g", "daemon off;"]
