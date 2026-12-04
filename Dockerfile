# syntax=docker/dockerfile:1

# ---- deps: install node_modules from the lockfile ----
FROM node:22-alpine AS deps
WORKDIR /app
# HUSKY=0 stops the "prepare" script from trying to install git hooks
ENV HUSKY=0
COPY package.json package-lock.json ./
RUN npm ci

# ---- build: compile the Next.js app ----
FROM node:22-alpine AS build
WORKDIR /app
# NEXT_PUBLIC_* values are inlined into the JS bundle at build time,
# so they must be passed as build args (Coolify: mark them "Build Variable")
ARG NEXT_PUBLIC_WEB3FORMS_PUBLIC_ACCESS_KEY
ARG NEXT_PUBLIC_UMAMI_WEBSITE_ID
ENV NEXT_PUBLIC_WEB3FORMS_PUBLIC_ACCESS_KEY=$NEXT_PUBLIC_WEB3FORMS_PUBLIC_ACCESS_KEY \
    NEXT_PUBLIC_UMAMI_WEBSITE_ID=$NEXT_PUBLIC_UMAMI_WEBSITE_ID \
    NEXT_TELEMETRY_DISABLED=1
COPY --from=deps /app/node_modules ./node_modules
COPY . .
RUN npm run build

# ---- runner: minimal runtime image, no npm ----
FROM node:22-alpine AS runner
# HOSTNAME="::" listens on IPv4 + IPv6: Alpine resolves "localhost" to ::1,
# so binding 0.0.0.0 made Coolify's health check (wget localhost) fail
WORKDIR /app
ENV NODE_ENV=production \
    NEXT_TELEMETRY_DISABLED=1 \
    PORT=3000 \
    HOSTNAME="::"

# npm/npx/corepack/yarn aren't needed at runtime; removing them drops their
# bundled deps (e.g. tar) that vulnerability scanners flag
RUN rm -rf /usr/local/lib/node_modules /usr/local/bin/npm /usr/local/bin/npx \
           /usr/local/bin/corepack /usr/local/bin/yarn /usr/local/bin/yarnpkg /opt/yarn-*

COPY --from=build --chown=node:node /app/public ./public
COPY --from=build --chown=node:node /app/.next/standalone ./
COPY --from=build --chown=node:node /app/.next/static ./.next/static

USER node
EXPOSE 3000
CMD ["node", "server.js"]
