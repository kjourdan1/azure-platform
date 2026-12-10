# nginx-unprivileged 1.31.7 (branche mainline : le correctif 1.30.7 de la branche stable n'est pas
# encore publié), épinglé par digest. UID 101, port 8080. Repasser sur la stable quand 1.30.7 sort.
FROM nginxinc/nginx-unprivileged:1.31.7-alpine@sha256:b5047b9b76845eac124358373c6852377c52e4b05834a47647e955dd91cb8f1e
# Correctifs Alpine publiés après la construction de l'image de base : sans eux, le scan
# Trivy de la CI bloque la publication.
USER root
RUN apk upgrade --no-cache
USER 101
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY static/ /usr/share/nginx/html/
EXPOSE 8080
