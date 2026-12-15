# chezstro-r4d.6
# Run `chezstro build` first: (adapter . standalone) puts the server in
# dist/_server. Then:
#   docker build -t my-app . && docker run --rm -p 8080:8080 my-app
FROM debian:trixie-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends chezscheme \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY --chown=nobody:nogroup dist/ ./dist/
USER nobody
ENV HOST=0.0.0.0 PORT=8080
EXPOSE 8080
CMD ["sh", "dist/_server/run"]
