# Draws the page of the design system: the colours, the type, the parts, and the pages of Orac as they are today.
#
# The app draws all of it, with its own style sheet. It runs while this draws, on the made-up house, with a stand-in for Home
# Assistant and with no port. Run it at the top of this repo:
#
#     mix assets.build
#     mix run --no-start design/system/source/gen.exs
#
# It writes `design/system/preview.html`.

Code.require_file("page.exs", __DIR__)

alias Orac.DesignSystem.{House, Page}

:ok = House.start()
path = Path.expand("../preview.html", __DIR__)
File.write!(path, Page.html())
IO.puts("wrote: #{Path.relative_to_cwd(path)}")
