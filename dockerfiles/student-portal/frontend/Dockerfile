# ── Stage 1: Build ────────────────────────────────────────────────────────────
# Build context: src/student-portal/frontend/
FROM node:20-alpine AS builder

WORKDIR /app

# Copy dependency manifests first to leverage layer cache
COPY package.json package-lock.json ./
RUN npm ci --prefer-offline

# Copy source and build
COPY . .
RUN npm run build

# ── Stage 2: Runtime ──────────────────────────────────────────────────────────
FROM nginx:1.27-alpine AS runtime

# Remove default nginx config and content
RUN rm /etc/nginx/conf.d/default.conf && rm -rf /usr/share/nginx/html/*

# Copy compiled React build from builder stage
COPY --from=builder /app/build /usr/share/nginx/html

# Copy custom nginx config (handles SPA routing + API proxy)
COPY nginx.conf /etc/nginx/conf.d/default.conf

# Non-root: nginx runs as nginx user (UID 101) by default in the alpine image.
# Ensure the user can write to required dirs.
RUN chown -R nginx:nginx /usr/share/nginx/html \
 && chown -R nginx:nginx /var/cache/nginx       \
 && chown -R nginx:nginx /var/log/nginx         \
 && touch /var/run/nginx.pid                    \
 && chown nginx:nginx /var/run/nginx.pid

USER nginx

EXPOSE 80

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD wget -qO- http://localhost/ || exit 1

CMD ["nginx", "-g", "daemon off;"]
