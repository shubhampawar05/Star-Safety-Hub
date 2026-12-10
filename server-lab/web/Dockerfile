# Stage 1: build the React app into static files (dist/)
FROM node:22-alpine AS build
WORKDIR /app
COPY package.json ./
RUN npm install
COPY . .
RUN npm run build

# Stage 2: a small Nginx image that only contains the built files + config
FROM nginx:1.27-alpine
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /app/dist /usr/share/nginx/html
# Prints the URLs to open when the container starts (see `docker compose logs web`).
COPY --chmod=755 announce.sh /docker-entrypoint.d/99-announce.sh
