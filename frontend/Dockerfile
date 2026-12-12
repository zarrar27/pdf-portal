FROM nginx:stable-alpine
ENV API_UPSTREAM=api:8000
COPY nginx.conf.template /etc/nginx/templates/default.conf.template
COPY index.html styles.css app.js /usr/share/nginx/html/
COPY config.docker.js /usr/share/nginx/html/config.js
EXPOSE 80
