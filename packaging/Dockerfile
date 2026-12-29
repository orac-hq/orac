# The image of Orac, for Docker and for the app of Home Assistant OS. `bin/devbin image` makes it.
#
# Each image from others has its checksum here, because a tag can move. Take the checksum of the whole index: the one that
# `docker images` shows can stand for one processor alone. The Elixir and the Erlang are the ones of .tool-versions, and
# `bin/devbin image` checks that.

FROM docker.io/hexpm/elixir:1.20.5-erlang-29.2.1-debian-trixie-20261218-slim@sha256:c371debfc69922b7effc240b8bf86b8a012c8b8c7edc2279ab3b426f3d867d25 AS build
ENV MIX_ENV=prod
WORKDIR /orac
RUN apt-get update && apt-get install --yes --no-install-recommends ca-certificates libsctp1 tzdata-legacy
# Debian has each old name of a time zone as a link to the new one. A COPY keeps a link only with the folder around it.
RUN dpkg --listfiles tzdata-legacy | grep '^/usr/share/zoneinfo/' | grep --invert-match '^/usr/share/zoneinfo/right' \
  | tar --create --no-recursion --files-from=- | tar --extract --one-top-level=/old-zones

# The packages change less often than Orac, so a second build has them already.
COPY mix.exs mix.lock ./
COPY config config
RUN mix local.hex --force && mix deps.get --only prod --check-locked && mix deps.compile && mix assets.setup

COPY . .
# `bin/devbin image` says which commit these files are from, and the release keeps it.
ARG ORAC_COMMIT
RUN mix release --quiet

FROM docker.io/library/debian:trixie-20261218-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979
# With the certificates, Orac knows that the one who answers is Claude. Without the library, Erlang warns at each start.
COPY --from=build /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/
COPY --from=build /usr/lib/*-linux-gnu/libsctp.so.1 /usr/lib/
COPY --from=build /usr/share/doc/ca-certificates/copyright /usr/share/doc/ca-certificates/
COPY --from=build /usr/share/doc/libsctp1/copyright /usr/share/doc/libsctp1/
# In some houses, Home Assistant has an old name for the time zone, eg Asia/Calcutta. With a name that is not here, the clock
# shows UTC.
COPY --from=build /old-zones /
COPY --from=build /usr/share/doc/tzdata-legacy/copyright /usr/share/doc/tzdata-legacy/
COPY --from=build /orac/_build/prod/rel/orac /opt/orac
COPY packaging/answers /opt/orac/

# What Orac keeps for itself. With a real Home Assistant, the files of the house are in /data/config. The app for Home
# Assistant OS has another place for them (packaging/app/app.yaml). With nothing set, the image shows the made-up house.
ENV ORAC_DATA=/data
EXPOSE 4650
# With this, Home Assistant says "started" only when Orac answers, and it starts Orac again when it does not.
HEALTHCHECK --start-period=1m --start-interval=1s --interval=1m --timeout=5s CMD ["/opt/orac/answers"]
CMD ["/opt/orac/bin/orac", "start"]
