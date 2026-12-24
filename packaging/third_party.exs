defmodule ThirdParty do
  @moduledoc """
  The work of others in a release: the names, the versions and the licences, with their texts.

  It reads the packages from the release itself, so a new package gets into the list by itself. A package with a licence
  that is not in `@licences`, or without a text of it, stops the build. Then a person has to decide.
  """

  # Each of these lets a program under the MIT licence have the work in it, and asks for the text at most.
  @licences ["Apache-2.0", "BSD-2-Clause", "BSD-3-Clause", "ISC", "MIT"]

  # A package with no text of its licence in it. Its repo has the text, and it is this one.
  @left_out [mint_web_socket: "apache-2.0"]

  @texts Path.join(__DIR__, "licences")
  @fonts Path.expand("../priv/static/fonts", __DIR__)

  @doc "The page THIRD-PARTY.md for this release."
  @spec text(Mix.Release.t()) :: String.t()
  def text(%Mix.Release{} = release) do
    parts = packages(release) ++ others() ++ wrapper()

    """
    # The work of others in Orac

    This page lists the work of others in this release of Orac. Orac itself is under the MIT licence. Each project in the table keeps its own licence, and the text of it is below the table.

    | Name | Version | Licence |
    | ---- | ------- | ------- |
    #{Enum.map_join(parts, "\n", fn {name, version, licence, _files} -> "| #{name} | #{version} | #{licence} |" end)}
    #{parts |> texts() |> Enum.map_join(fn {text, names} -> "\n## #{Enum.join(names, ", ")}\n\n```text\n#{text}\n```\n" end)}
    """
  end

  defp packages(release) do
    sources = Mix.Project.deps_paths()

    for {app, _about} <- Enum.sort(release.applications), source = sources[app] do
      {:ok, about} = :file.consult(Path.join(source, "hex_metadata.config"))
      %{"version" => version, "licenses" => licences} = Map.new(about)
      files = Path.wildcard(Path.join(source, "{LICENSE,LICENCE,COPYING,NOTICE}*"))
      files = files ++ for {^app, text} <- @left_out, do: own(text)

      if licences == [] or licences -- @licences != [],
        do:
          Mix.raise(
            "#{app} is under #{inspect(licences)}. packaging/third_party.exs does not know that licence."
          )

      if files == [], do: Mix.raise("#{app} has no text of its licence.")
      {to_string(app), version, Enum.join(licences, " and "), files}
    end
  end

  # The work that is in no package of its own.
  defp others do
    erlang = "in Erlang/OTP"

    [
      {"Elixir", System.version(), "Apache-2.0", [own("apache-2.0")]},
      {"Erlang/OTP", otp(), "Apache-2.0", [own("apache-2.0")]},
      {"AsmJit", erlang, "Zlib", [own("asmjit")]},
      {"PCRE2", erlang, "BSD-3-Clause", [own("pcre2")]},
      {"Ryu", erlang, "BSL-1.0", [own("ryu")]},
      {"Unicode data", erlang, "Unicode-3.0", [own("unicode")]},
      {"zlib", erlang, "Zlib", [own("zlib")]},
      {"Zstandard", erlang, "BSD-3-Clause", [own("zstd")]},
      {"OpenSSL", openssl(), "Apache-2.0", [own("apache-2.0")]},
      {"morphdom", "in phoenix_live_view", "MIT", [own("morphdom")]},
      {"Tailwind CSS", Application.fetch_env!(:tailwind, :version), "MIT", [own("tailwindcss")]},
      {"Inter", "", "OFL-1.1", [Path.join(@fonts, "Inter-OFL.txt")]},
      {"Space Grotesk", "", "OFL-1.1", [Path.join(@fonts, "SpaceGrotesk-OFL.txt")]}
    ]
  end

  defp own(name), do: Path.join(@texts, name <> ".txt")

  defp otp do
    [:code.root_dir(), "releases", System.otp_release(), "OTP_VERSION"]
    |> Path.join()
    |> File.read!()
    |> String.trim()
  end

  defp openssl do
    [{_name, _number, "OpenSSL " <> version}] = :crypto.info_lib()
    version |> String.split() |> hd()
  end

  # The one file has a small program in Rust around the release. `bin/devbin build` says which Rust. The image has none.
  defp wrapper do
    for version <- List.wrap(System.get_env("ORAC_RUST")),
        do: {"Rust, its standard library", version, "MIT", [own("rust")]}
  end

  # Many projects have the same text, eg the one of Apache. It stands here once, with all their names.
  defp texts(parts) do
    texts =
      for {name, _version, _licence, files} <- parts,
          file <- files,
          do: {String.trim_trailing(File.read!(file)), name}

    texts
    |> Enum.group_by(fn {text, _name} -> String.split(text) end)
    |> Enum.map(fn {_words, [{text, _name} | _] = same} ->
      {text, same |> Enum.map(&elem(&1, 1)) |> Enum.uniq()}
    end)
    |> Enum.sort_by(fn {_text, names} -> String.downcase(hd(names)) end)
  end
end
