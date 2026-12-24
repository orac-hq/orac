defmodule OracWeb.OldPage do
  @moduledoc """
  Loads an open page again when it is one of an older Orac.

  A page can stay open over an update, and Safari can bring back one that it kept. Such a page has an old script and an old
  look, so the new tiles would stand there in one heap. On the Home Screen of a phone it has no button to load it again.

  In a release, the names of the script and of the style sheet have a checksum in them. The browser says these names when
  the page connects. When Orac has other ones by then, the page goes to its own address once more, before it gets anything
  new.
  """
  import Phoenix.LiveView, only: [attach_hook: 4, redirect: 2, static_changed?: 1]

  def on_mount(:default, _params, _session, socket) do
    if static_changed?(socket),
      do: {:cont, attach_hook(socket, :old_page, :handle_params, &load_again/3)},
      else: {:cont, socket}
  end

  defp load_again(_params, uri, socket), do: {:halt, redirect(socket, external: uri)}
end
