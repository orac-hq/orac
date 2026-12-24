import Config

# `mix release` writes this list. It has the name with a checksum of each file for the browser.
#
# Nothing here asks for HTTPS, as a web site would. The page is for a home network, and no home has a certificate for
# its own computer.
for door <- [OracWeb.Endpoint, OracWeb.Sidebar] do
  config :orac, door, cache_static_manifest: "priv/static/cache_manifest.json"
end

# The log says what Orac does, without the details for a person who works on it.
config :logger, level: :info
