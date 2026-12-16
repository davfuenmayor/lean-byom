FROM python:3.13-slim AS build
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates curl git build-essential unzip jq zstd
ARG KIMINA_REV=fb2393de3461db35eda4c714e3fd21187e92ec90
RUN git init /opt/kimina && cd /opt/kimina \
    && git fetch --depth 1 https://github.com/project-numina/kimina-lean-server.git "$KIMINA_REV" \
    && git checkout --detach FETCH_HEAD

# Kimina's setup uses matching REPL and Mathlib tags and rewrites Lake paths for offline use.
ENV LEAN_SERVER_LEAN_VERSION=v4.26.0
ARG MATHLIB=full
COPY server/kimina-setup.patch server/MathlibSlim.lean examples/Slim.lean /tmp/
RUN git -C /opt/kimina apply /tmp/kimina-setup.patch \
    && bash /opt/kimina/setup.sh \
    && find /mathlib4 -type d \( -name .git -o -name ir \) -prune -exec rm -r {} +

RUN cd /mathlib4 && . /root/.elan/env \
    && lake env lean --root=/tmp -o .lake/build/lib/lean/MathlibSlim.olean /tmp/MathlibSlim.lean \
    && lake env lean /tmp/Slim.lean

WORKDIR /opt/kimina
COPY --from=ghcr.io/astral-sh/uv:0.9.26 /uv /usr/local/bin/uv
# Prisma's build-time downloader cannot parse prerelease Node versions.
COPY --from=node:22-bookworm-slim /usr/local/ /usr/local/
RUN uv sync --frozen --extra server --no-dev && uv run --no-sync prisma generate
COPY server/kimina-split.patch /tmp/kimina-split.patch
RUN git apply /tmp/kimina-split.patch && rm -r .git
RUN .venv/bin/python - <<'PYTHON'
from server.split import split_snippet
header = "import Mathlib.Data.Nat.Prime.Basic"
snippet = split_snippet(header + "\n\n#check Nat.Prime")
assert snippet.header == header and snippet.header_line_count == 2
assert snippet.body == "#check Nat.Prime"
PYTHON

FROM python:3.13-slim
RUN apt-get update && apt-get install -y --no-install-recommends git libgmp10 \
    && rm -rf /var/lib/apt/lists/*
COPY --from=build /root/.elan /root/.elan
COPY --from=build /mathlib4 /mathlib4
COPY --from=build /repl/.lake/build/bin/repl /usr/local/bin/repl
COPY --from=build /opt/kimina /opt/kimina
COPY server/KIMINA-LICENSE /usr/share/licenses/kimina-lean-server/LICENSE
WORKDIR /opt/kimina
ENV PATH=/opt/kimina/.venv/bin:/root/.elan/bin:$PATH \
    LEAN_SERVER_ENVIRONMENT=prod \
    LEAN_SERVER_REPL_PATH=/usr/local/bin/repl \
    LEAN_SERVER_PROJECT_DIR=/mathlib4 \
    LEAN_SERVER_LOG_LEVEL=WARNING \
    LEAN_SERVER_MAX_REPLS=1
EXPOSE 8000
CMD ["python", "-m", "server"]
