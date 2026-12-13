FROM node:24-alpine AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund
COPY src ./src
COPY public ./public
COPY webpack.config.cjs ./
ARG API_BASE_URL=""
ENV API_BASE_URL=$API_BASE_URL
RUN npm run build

FROM nginx:stable-alpine
ENV BOOKSTORE_BACKEND_ORIGIN=http://host.docker.internal:8080
COPY deploy/default.conf.template /etc/nginx/templates/default.conf.template
COPY --from=build /app/dist /usr/share/nginx/html
EXPOSE 80
