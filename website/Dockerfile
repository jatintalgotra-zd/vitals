# The site is plain files: Node builds them, and only nginx and the files are in the final image.
#   docker build -t vitals-website website
#   docker run --rm -p 3000:3000 vitals-website     then open http://localhost:3000
FROM node:24-alpine AS build
WORKDIR /site
ENV NEXT_TELEMETRY_DISABLED=1
COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund
COPY . .
RUN npm run build

# Runs without root, on port 3000, the one hosts expect of a Next.js project.
FROM nginxinc/nginx-unprivileged:alpine-slim
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /site/out /usr/share/nginx/html
EXPOSE 3000
